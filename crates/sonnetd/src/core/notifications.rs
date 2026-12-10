use super::{ControlNotification, DomainEvent, EventBus};
use crate::config::SettingsStore;
use serde::Serialize;
use std::{cell::RefCell, collections::VecDeque, rc::Rc, time::Duration};
use tokio::{sync::Notify, time::Instant};

const DEFAULT_TIMEOUT_MS: u64 = 5_000;
const MAX_RECENT: usize = 24;
pub(crate) const EXPIRED: u32 = 1;
pub(crate) const DISMISSED: u32 = 2;
pub(crate) const CLOSED: u32 = 3;
const EVICTED: u32 = 4;

/// The bounded plain-text payload rendered by the island.
#[derive(Clone, Debug, PartialEq, Eq, Serialize)]
pub struct NotificationBanner {
    pub id: u32,
    pub title: String,
    pub body: String,
}

struct Entry {
    banner: NotificationBanner,
    app: String,
    deadline: Option<Instant>,
    transient: bool,
    expired: bool,
}

#[derive(Default)]
struct State {
    next_id: u32,
    focus: bool,
    recent: VecDeque<Entry>,
    banner: Option<(u32, Instant)>,
    closed: Vec<(u32, u32)>,
}

/// Owns recent notifications, banner deadlines, and Focus state on the daemon reactor.
pub(crate) struct Notifications {
    state: RefCell<State>,
    bus: Rc<EventBus>,
    pub wake: Notify,
    settings: Rc<SettingsStore>,
}

impl Notifications {
    pub fn new(bus: Rc<EventBus>, settings: Rc<SettingsStore>) -> Self {
        Self {
            state: RefCell::default(),
            bus,
            wake: Notify::new(),
            settings,
        }
    }

    pub fn handle_event(&self, event: &DomainEvent) {
        let DomainEvent::Notification(value) = event else {
            return;
        };
        let title = value
            .get("title")
            .or_else(|| value.get("summary"))
            .and_then(|text| text.as_str());
        let body = value.get("body").and_then(|text| text.as_str());
        if title.is_some() || body.is_some() {
            self.push(
                "Sonnet",
                title.unwrap_or(""),
                body.unwrap_or(""),
                0,
                -1,
                false,
            );
        }
    }

    pub fn push(
        &self,
        app: &str,
        title: &str,
        body: &str,
        replace: u32,
        timeout_ms: i32,
        transient: bool,
    ) -> u32 {
        let now = Instant::now();
        let default_timeout = self
            .settings
            .number("notification.timeout", DEFAULT_TIMEOUT_MS);
        let timeout = match timeout_ms {
            0 => None,
            n if n > 0 => Some(Duration::from_millis(n as u64)),
            _ => Some(Duration::from_millis(default_timeout)),
        };
        let mut state = self.state.borrow_mut();
        let previous = state
            .recent
            .iter()
            .position(|item| !item.expired && item.banner.id == replace);
        let id = if let Some(index) = previous {
            state.recent.remove(index);
            replace
        } else {
            loop {
                state.next_id = state.next_id.wrapping_add(1).max(1);
                if state
                    .recent
                    .iter()
                    .all(|entry| entry.banner.id != state.next_id)
                {
                    break state.next_id;
                }
            }
        };
        let app = plain_text(app, 64);
        let mut title = plain_text(title, 128);
        if title.is_empty() {
            title = if app.is_empty() {
                "Notification".into()
            } else {
                app.clone()
            };
        }
        state.recent.push_front(Entry {
            banner: NotificationBanner {
                id,
                title,
                body: plain_text(body, 512),
            },
            app,
            deadline: timeout.map(|wait| now + wait),
            transient,
            expired: false,
        });
        if state.recent.len() > MAX_RECENT
            && let Some(item) = state.recent.pop_back()
            && !item.expired
        {
            state.closed.push((item.banner.id, EVICTED));
        }
        if !state.focus {
            let display = Duration::from_millis(default_timeout);
            state.banner = Some((id, now + timeout.map_or(display, |wait| wait.min(display))));
        }
        drop(state);
        self.changed();
        id
    }

    pub fn banner(&self) -> Option<NotificationBanner> {
        let state = self.state.borrow();
        let (id, _) = state.banner?;
        state
            .recent
            .iter()
            .find(|item| item.banner.id == id)
            .map(|item| item.banner.clone())
    }

    pub fn control_preview(&self) -> (bool, Vec<ControlNotification>) {
        let state = self.state.borrow();
        let previews = state
            .recent
            .iter()
            .take(2)
            .map(|item| ControlNotification {
                id: item.banner.id,
                app: item.app.clone(),
                summary: item.banner.title.clone(),
                body: item.banner.body.clone(),
            })
            .collect();
        (state.focus, previews)
    }

    pub fn set_focus(&self, enabled: bool) {
        let mut state = self.state.borrow_mut();
        if state.focus != enabled {
            state.focus = enabled;
            if enabled {
                state.banner = None;
            }
            drop(state);
            self.changed();
        }
    }

    pub fn close(&self, id: u32, reason: u32) -> bool {
        self.remove(id, reason, false)
    }

    pub(crate) fn dismiss_recent(&self, id: u32) -> bool {
        self.remove(id, DISMISSED, true)
    }

    fn remove(&self, id: u32, reason: u32, include_expired: bool) -> bool {
        let mut state = self.state.borrow_mut();
        let Some(index) = state
            .recent
            .iter()
            .position(|item| (include_expired || !item.expired) && item.banner.id == id)
        else {
            return false;
        };
        let notify_client = !state.recent[index].expired;
        state.recent.remove(index);
        if state.banner.is_some_and(|(shown, _)| shown == id) {
            state.banner = None;
        }
        if notify_client {
            state.closed.push((id, reason));
        }
        drop(state);
        self.changed();
        true
    }

    pub fn expire(&self) {
        let now = Instant::now();
        let mut state = self.state.borrow_mut();
        let mut changed = false;
        let mut index = 0;
        while let Some(entry) = state.recent.get_mut(index) {
            if entry.deadline.is_some_and(|deadline| deadline <= now) {
                let id = entry.banner.id;
                if entry.transient {
                    state.recent.remove(index);
                } else {
                    // End the D-Bus notification while retaining its Control Center card.
                    entry.deadline = None;
                    entry.expired = true;
                    index += 1;
                }
                state.closed.push((id, EXPIRED));
                changed = true;
            } else {
                index += 1;
            }
        }
        if state.banner.is_some_and(|(_, deadline)| deadline <= now) {
            state.banner = None;
            changed = true;
        }
        drop(state);
        if changed {
            self.changed();
        }
    }

    pub fn deadline(&self) -> Option<Instant> {
        let state = self.state.borrow();
        state
            .recent
            .iter()
            .filter_map(|item| item.deadline)
            .chain(state.banner.map(|(_, deadline)| deadline))
            .min()
    }

    pub fn take_closed(&self) -> Vec<(u32, u32)> {
        std::mem::take(&mut self.state.borrow_mut().closed)
    }

    fn changed(&self) {
        self.wake.notify_one();
        self.bus
            .publish(DomainEvent::NotificationChanged(self.banner()));
    }
}

fn plain_text(value: &str, limit: usize) -> String {
    value
        .chars()
        .filter(|c| !c.is_control() || matches!(c, '\n' | '\t'))
        .take(limit)
        .collect::<String>()
        .trim()
        .to_owned()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn expired_card_can_be_dismissed_without_a_second_close_signal() {
        let bus = Rc::new(EventBus::new());
        let service = Notifications::new(
            bus.clone(),
            Rc::new(SettingsStore::new(Default::default(), bus)),
        );
        let id = service.push("Test", "Quick alert", "", 0, 50, false);
        let now = Instant::now();
        {
            let mut state = service.state.borrow_mut();
            state.recent[0].deadline = Some(now);
            state.banner = Some((id, now));
        }
        service.expire();
        assert!(service.banner().is_none());
        assert_eq!(service.take_closed(), vec![(id, EXPIRED)]);
        assert_eq!(service.control_preview().1[0].id, id);
        assert!(!service.close(id, CLOSED));
        assert!(service.dismiss_recent(id));
        assert!(service.control_preview().1.is_empty());
        assert!(service.take_closed().is_empty());
    }
}
