use super::{ControlNotification, DomainEvent, EventBus};
use crate::config::SettingsStore;
use serde::Serialize;
use std::{
    cell::RefCell,
    collections::{HashMap, VecDeque},
    rc::Rc,
    time::{Duration, SystemTime},
};
use tokio::{sync::Notify, time::Instant};

const DEFAULT_TIMEOUT_MS: u64 = 5_000;
const MAX_RECENT: usize = 50;
const MAX_ACTIONS: usize = 8;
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

/// Details supplied by the original desktop notification request.
#[derive(Default)]
pub(crate) struct NotificationRequest {
    pub app: String,
    pub desktop_entry: String,
    pub summary: String,
    pub body: String,
    pub replacement: u32,
    pub timeout: i32,
    pub transient: bool,
    pub resident: bool,
    pub actions: Vec<String>,
}

/// An app-supplied action key and its plain-text button label.
#[derive(Debug, PartialEq, Eq, Serialize)]
struct Action {
    key: String,
    label: String,
}

/// An app's recent notifications in newest-first order.
#[derive(Serialize)]
pub(crate) struct NotificationGroup<'a> {
    key: &'a str,
    desktop_entry: bool,
    app: &'a str,
    items: Vec<HistoryItem<'a>>,
}

#[derive(Serialize)]
struct HistoryItem<'a> {
    id: u32,
    summary: &'a str,
    body: &'a str,
    received_at: u64,
    actions: &'a [Action],
}

/// Signals queued in protocol order for the D-Bus adapter.
#[derive(Debug, PartialEq, Eq)]
pub(crate) enum NotificationSignal {
    ActionInvoked(u32, String),
    Closed(u32, u32),
}

struct Entry {
    banner: NotificationBanner,
    app: String,
    desktop_entry: String,
    received_at: u64,
    deadline: Option<Instant>,
    transient: bool,
    resident: bool,
    active: bool,
    actions: Vec<Action>,
}

#[derive(Default)]
struct State {
    next_id: u32,
    focus: bool,
    recent: VecDeque<Entry>,
    banner: Option<(u32, Instant)>,
    signals: Vec<NotificationSignal>,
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
            self.push_local(title.unwrap_or(""), body.unwrap_or(""));
        }
    }

    pub fn push_local(&self, title: &str, body: &str) {
        self.push(NotificationRequest {
            app: "Sonnet".into(),
            summary: title.into(),
            body: body.into(),
            timeout: -1,
            ..Default::default()
        });
    }

    pub fn push(&self, request: NotificationRequest) -> u32 {
        let now = Instant::now();
        let actions = parse_actions(request.actions);
        let default_timeout = self
            .settings
            .number("notification.timeout", DEFAULT_TIMEOUT_MS);
        let timeout = match request.timeout {
            0 => None,
            n if n > 0 => Some(Duration::from_millis(n as u64)),
            // Give history users time to reach actions when the app leaves the timeout to us.
            _ if !request.transient && !actions.is_empty() => None,
            _ => Some(Duration::from_millis(default_timeout)),
        };
        let mut state = self.state.borrow_mut();
        let previous = state
            .recent
            .iter()
            .position(|item| item.active && item.banner.id == request.replacement);
        let id = if let Some(index) = previous {
            state.recent.remove(index);
            request.replacement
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
        let app = plain_text(&request.app, 64);
        let mut title = plain_text(&request.summary, 128);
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
                body: plain_text(&request.body, 512),
            },
            app,
            desktop_entry: plain_text(&request.desktop_entry, 128),
            received_at: SystemTime::UNIX_EPOCH
                .elapsed()
                .map_or(0, |age| age.as_secs()),
            deadline: timeout.map(|wait| now + wait),
            transient: request.transient,
            resident: request.resident,
            active: true,
            actions,
        });
        if state.recent.len() > MAX_RECENT
            && let Some(item) = state.recent.pop_back()
            && item.active
        {
            state
                .signals
                .push(NotificationSignal::Closed(item.banner.id, EVICTED));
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

    pub fn history(&self) -> serde_json::Result<serde_json::Value> {
        let state = self.state.borrow();
        let mut groups: Vec<NotificationGroup<'_>> = Vec::new();
        let mut indices = HashMap::new();
        for entry in state.recent.iter().filter(|entry| !entry.transient) {
            let key = if entry.desktop_entry.is_empty() {
                (false, entry.app.as_str())
            } else {
                (true, entry.desktop_entry.as_str())
            };
            let index = *indices.entry(key).or_insert_with(|| {
                let index = groups.len();
                groups.push(NotificationGroup {
                    key: key.1,
                    desktop_entry: key.0,
                    app: if entry.app.is_empty() {
                        if entry.desktop_entry.is_empty() {
                            "Other"
                        } else {
                            &entry.desktop_entry
                        }
                    } else {
                        &entry.app
                    },
                    items: Vec::new(),
                });
                index
            });
            groups[index].items.push(HistoryItem {
                id: entry.banner.id,
                summary: &entry.banner.title,
                body: &entry.banner.body,
                received_at: entry.received_at,
                actions: &entry.actions,
            });
        }
        serde_json::to_value(groups)
    }

    pub fn invoke(&self, id: u32, key: &str) -> bool {
        self.expire();
        let mut state = self.state.borrow_mut();
        let Some(index) = state.recent.iter().position(|entry| {
            entry.active
                && !entry.transient
                && entry.banner.id == id
                && entry.actions.iter().any(|action| action.key == key)
        }) else {
            return false;
        };
        state
            .signals
            .push(NotificationSignal::ActionInvoked(id, key.into()));
        if !state.recent[index].resident {
            archive(&mut state.recent[index]);
            state
                .signals
                .push(NotificationSignal::Closed(id, DISMISSED));
        }
        if state.banner.is_some_and(|(shown, _)| shown == id) {
            state.banner = None;
        }
        drop(state);
        self.changed();
        true
    }

    pub fn clear_history(&self) {
        let mut state = self.state.borrow_mut();
        let State {
            recent,
            signals,
            banner,
            ..
        } = &mut *state;
        let count = recent.len();
        recent.retain(|entry| {
            if entry.transient {
                return true;
            }
            let id = entry.banner.id;
            if entry.active {
                signals.push(NotificationSignal::Closed(id, DISMISSED));
            }
            if banner.is_some_and(|(shown, _)| shown == id) {
                *banner = None;
            }
            false
        });
        if count != recent.len() {
            drop(state);
            self.changed();
        }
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

    fn remove(&self, id: u32, reason: u32, include_archived: bool) -> bool {
        let mut state = self.state.borrow_mut();
        let Some(index) = state
            .recent
            .iter()
            .position(|item| (include_archived || item.active) && item.banner.id == id)
        else {
            return false;
        };
        let notify_client = state.recent[index].active;
        state.recent.remove(index);
        if state.banner.is_some_and(|(shown, _)| shown == id) {
            state.banner = None;
        }
        if notify_client {
            state.signals.push(NotificationSignal::Closed(id, reason));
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
                    archive(entry);
                    index += 1;
                }
                state.signals.push(NotificationSignal::Closed(id, EXPIRED));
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

    pub fn take_signals(&self) -> Vec<NotificationSignal> {
        std::mem::take(&mut self.state.borrow_mut().signals)
    }

    fn changed(&self) {
        self.wake.notify_one();
        self.bus
            .publish(DomainEvent::NotificationChanged(self.banner()));
    }
}

fn archive(entry: &mut Entry) {
    entry.deadline = None;
    entry.active = false;
    entry.actions.clear();
}

fn parse_actions(raw: Vec<String>) -> Vec<Action> {
    let mut actions: Vec<Action> = Vec::new();
    let mut pairs = raw.into_iter();
    while actions.len() < MAX_ACTIONS
        && let (Some(key), Some(label)) = (pairs.next(), pairs.next())
    {
        if key.is_empty() || key.len() > 256 || actions.iter().any(|action| action.key == key) {
            continue;
        }
        let mut label = plain_text(&label, 64);
        if label.is_empty() {
            if key != "default" {
                continue;
            }
            label = "Open".into();
        }
        actions.push(Action { key, label });
    }
    actions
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

    fn fixture() -> Notifications {
        let bus = Rc::new(EventBus::new());
        Notifications::new(
            bus.clone(),
            Rc::new(SettingsStore::new(Default::default(), bus)),
        )
    }

    #[test]
    fn expired_card_can_be_dismissed_without_a_second_close_signal() {
        let service = fixture();
        let id = service.push(NotificationRequest {
            app: "Test".into(),
            summary: "Quick alert".into(),
            timeout: 50,
            ..Default::default()
        });
        let now = Instant::now();
        {
            let mut state = service.state.borrow_mut();
            state.recent[0].deadline = Some(now);
            state.banner = Some((id, now));
        }
        service.expire();
        assert!(service.banner().is_none());
        assert_eq!(
            service.take_signals(),
            vec![NotificationSignal::Closed(id, EXPIRED)]
        );
        assert_eq!(service.control_preview().1[0].id, id);
        assert!(!service.close(id, CLOSED));
        assert!(service.dismiss_recent(id));
        assert!(service.control_preview().1.is_empty());
        assert!(service.take_signals().is_empty());
    }

    #[test]
    fn resident_actions_remain_available_until_clear() {
        let service = fixture();
        let id = service.push(NotificationRequest {
            app: "Calendar".into(),
            resident: true,
            actions: ["default", "", "default", "Duplicate", "incomplete"]
                .map(String::from)
                .into(),
            ..Default::default()
        });
        let history = service.history().unwrap();
        assert_eq!(
            history[0]["items"][0]["actions"],
            serde_json::json!([{ "key": "default", "label": "Open" }])
        );
        for _ in 0..2 {
            assert!(service.invoke(id, "default"));
            assert_eq!(
                service.take_signals(),
                vec![NotificationSignal::ActionInvoked(id, "default".into())]
            );
        }
        service.clear_history();
        assert!(!service.invoke(id, "default"));
        assert_eq!(service.history().unwrap(), serde_json::json!([]));
        assert_eq!(
            service.take_signals(),
            vec![NotificationSignal::Closed(id, DISMISSED)]
        );
    }
}
