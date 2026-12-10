use super::{AppCatalog, DomainEvent, EventBus, IslandService, IslandState};
use crate::{Error, Result, services::desktop_command};
use serde::Serialize;
use serde_json::{Value, json};
use std::{
    cell::{Cell, RefCell},
    collections::HashSet,
    rc::Rc,
};
use tokio::sync::{Notify, oneshot};

#[derive(Serialize)]
struct Source {
    target: String,
    title: String,
    detail: String,
    icon: String,
    address: String,
}

#[derive(Serialize)]
struct PickerSnapshot {
    id: u64,
    preview: bool,
    remember: bool,
    windows: Vec<Source>,
    displays: Vec<Source>,
}

struct Pending {
    snapshot: PickerSnapshot,
    token: String,
    reply: Option<oneshot::Sender<Value>>,
    ready: bool,
}

/// Owns the current screencast prompt and validates each reply against that prompt.
pub(crate) struct Picker {
    bus: Rc<EventBus>,
    island: Rc<IslandService>,
    next: Cell<u64>,
    replacement: Notify,
    pending: RefCell<Option<Pending>>,
}

impl Picker {
    pub(crate) fn new(bus: Rc<EventBus>, island: Rc<IslandService>) -> Self {
        Self {
            bus,
            island,
            next: Cell::new(0),
            replacement: Notify::new(),
            pending: RefCell::new(None),
        }
    }

    pub(crate) fn reserve(&self) -> u64 {
        let id = self.next.get() + 1;
        self.next.set(id);
        self.finish_current(Value::Null);
        self.replacement.notify_waiters();
        id
    }

    pub(crate) async fn replaced(&self, id: u64) {
        while self.next.get() == id {
            self.replacement.notified().await;
        }
    }

    pub(crate) async fn open(
        &self,
        id: u64,
        token: String,
        input: &str,
        remember: bool,
    ) -> Result<Value> {
        let mut windows = parse_windows(input)?;
        let data = desktop_command("hyprctl", &["-j", "--batch", "monitors ; clients"])
            .await
            .ok_or_else(|| {
                Error::Config("Hyprland screen and window inventory is unavailable".into())
            })?;
        let mut jsons = serde_json::Deserializer::from_str(&data).into_iter::<Vec<Value>>();
        let monitors = jsons.next().transpose()?.unwrap_or_default();
        let clients = jsons.next().transpose()?.unwrap_or_default();
        let displays = monitors
            .iter()
            .filter_map(display)
            .take(32)
            .collect::<Vec<_>>();
        if id != self.next.get() {
            return Ok(Value::Null);
        }
        if displays.is_empty() && windows.is_empty() {
            return Err(Error::Config(
                "No screen-sharing sources are available".into(),
            ));
        }
        if !windows.is_empty() {
            let mut catalog = AppCatalog::new();
            catalog.refresh();
            for source in &mut windows {
                if let Some(app) = catalog.for_window_class(&source.detail) {
                    source.detail = clean(&app.name, 80);
                    source.icon = clean(&app.icon, 160);
                }
            }
            windows.sort_by_key(|source| {
                clients
                    .iter()
                    .find(|client| {
                        !source.address.is_empty() && client["address"] == source.address
                    })
                    .and_then(|client| client["focusHistoryID"].as_u64())
                    .unwrap_or(u64::MAX)
            });
        }

        let (sender, receiver) = oneshot::channel();
        let snapshot = PickerSnapshot {
            id,
            preview: false,
            remember,
            windows,
            displays,
        };
        self.show(Pending {
            snapshot,
            token,
            reply: Some(sender),
            ready: false,
        })?;
        let _lease = PromptLease { picker: self, id };
        receiver
            .await
            .map_err(|_| Error::Config("The screen-sharing picker closed".into()))
    }

    pub(crate) fn preview(&self) -> Result<()> {
        let id = self.reserve();
        let mut windows = parse_windows(concat!(
            "1[HC>]firefox[HT>]Project notes — Mozilla Firefox[HE>]0[HA>]",
            "2[HC>]foot[HT>]Terminal — sonnet[HE>]0[HA>]",
            "3[HC>]obs[HT>]OBS Studio[HE>]0[HA>]",
            "4[HC>]org.gnome.Nautilus[HT>]Documents[HE>]0[HA>]",
        ))?;
        for (item, (name, icon)) in windows.iter_mut().zip([
            ("Firefox", "firefox"),
            ("Foot", "utilities-terminal"),
            ("OBS Studio", "com.obsproject.Studio"),
            ("Files", "system-file-manager"),
        ]) {
            item.detail = name.into();
            item.icon = icon.into();
        }
        let displays = [
            json!({"name":"eDP-1","description":"Built-in display","width":1920,"height":1080,"refreshRate":60}),
            json!({"name":"DP-1","description":"External display","width":2560,"height":1440,"refreshRate":144}),
        ].iter().filter_map(display).collect();
        self.show(Pending {
            snapshot: PickerSnapshot {
                id,
                preview: true,
                remember: false,
                windows,
                displays,
            },
            token: String::new(),
            reply: None,
            ready: false,
        })
    }

    fn show(&self, request: Pending) -> Result<()> {
        let value = serde_json::to_value(&request.snapshot)?;
        if serde_json::to_vec(&value)?.len() + 128 >= sonnet_proto::MAX_FRAME {
            return Err(Error::Config(
                "Screen-sharing inventory exceeds the Sonnet IPC limit".into(),
            ));
        }
        *self.pending.borrow_mut() = Some(request);
        self.bus.publish(DomainEvent::PickerChanged(value));
        self.island.set(IslandState::Picker);
        Ok(())
    }

    pub(crate) fn ready(&self, id: u64) -> Result<()> {
        let mut pending = self.pending.borrow_mut();
        let request = pending
            .as_mut()
            .filter(|p| p.snapshot.id == id)
            .ok_or_else(stale)?;
        if !request.ready {
            request.ready = true;
            if request.reply.is_some() {
                self.bus
                    .publish(DomainEvent::PickerReady(request.token.clone()));
            }
        }
        Ok(())
    }

    pub(crate) fn choose(&self, id: u64, target: &str, remember: bool) -> Result<()> {
        let pending = self.pending.borrow();
        let request = pending
            .as_ref()
            .filter(|p| p.snapshot.id == id && p.ready)
            .ok_or_else(stale)?;
        if !request
            .snapshot
            .windows
            .iter()
            .chain(&request.snapshot.displays)
            .any(|source| source.target == target)
        {
            return Err(Error::InvalidArgs(
                "Select an offered screen-sharing source".into(),
            ));
        }
        drop(pending);
        self.finish_current(json!(format!(
            "[SELECTION]{}/{target}",
            if remember { "r" } else { "" }
        )));
        Ok(())
    }

    pub(crate) fn cancel(&self, id: u64) {
        if self
            .pending
            .borrow()
            .as_ref()
            .is_some_and(|p| p.snapshot.id == id)
        {
            self.finish_current(Value::Null);
        }
    }

    pub(crate) fn mode_changed(&self) {
        if self.island.get() != IslandState::Picker {
            self.finish_current(Value::Null);
        }
    }

    fn finish_current(&self, value: Value) {
        let Some(pending) = self.pending.borrow_mut().take() else {
            return;
        };
        if self.island.get() == IslandState::Picker {
            self.island.set(IslandState::Collapsed);
        }
        self.bus.publish(DomainEvent::PickerChanged(Value::Null));
        if let Some(reply) = pending.reply {
            let _ = reply.send(value);
        }
    }
}

struct PromptLease<'a> {
    picker: &'a Picker,
    id: u64,
}

impl Drop for PromptLease<'_> {
    fn drop(&mut self) {
        self.picker.cancel(self.id);
    }
}

fn stale() -> Error {
    Error::InvalidArgs("The screen-sharing prompt is no longer active".into())
}

fn clean(input: &str, limit: usize) -> String {
    input
        .chars()
        .filter(|c| !c.is_control())
        .take(limit)
        .collect()
}

fn parse_windows(input: &str) -> Result<Vec<Source>> {
    let mut ids = HashSet::new();
    let mut sources = Vec::new();
    for record in input.split_terminator("[HA>]") {
        let Some((id, rest)) = record.split_once("[HC>]") else {
            return Err(stale());
        };
        let Some((class, rest)) = rest.split_once("[HT>]") else {
            return Err(stale());
        };
        let Some((title, address)) = rest.split_once("[HE>]") else {
            return Err(stale());
        };
        let Some(id) = id.parse::<u32>().ok().filter(|id| ids.insert(*id)) else {
            continue;
        };
        let address = address
            .parse::<u64>()
            .ok()
            .filter(|n| *n != 0)
            .map(|n| format!("0x{n:x}"))
            .unwrap_or_default();
        sources.push(Source {
            target: format!("window:{id}"),
            title: clean(title, 160),
            detail: clean(class, 80),
            icon: String::new(),
            address,
        });
    }
    Ok(sources)
}

fn display(monitor: &Value) -> Option<Source> {
    let name = monitor["name"]
        .as_str()
        .filter(|name| !name.is_empty() && !name.chars().any(char::is_control))?;
    let description = clean(monitor["description"].as_str().unwrap_or(""), 70);
    let resolution = match (
        monitor["width"].as_u64(),
        monitor["height"].as_u64(),
        monitor["refreshRate"].as_f64(),
    ) {
        (Some(width), Some(height), Some(refresh)) => {
            format!("{width} × {height} @ {refresh:.0} Hz")
        }
        _ => String::new(),
    };
    Some(Source {
        target: format!("screen:{name}"),
        title: name.into(),
        detail: [resolution, description]
            .into_iter()
            .filter(|part| !part.is_empty())
            .collect::<Vec<_>>()
            .join(" · "),
        icon: "video-display".into(),
        address: String::new(),
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn portal_handles_and_compositor_addresses_stay_separate() {
        let sources = parse_windows(concat!(
            "2147483648[HC>]org.mozilla.firefox[HT>]Two words[HE>]16[HA>]",
            "2147483648[HC>]ignored[HT>]Duplicate[HE>]0[HA>]",
            "7[HC>]terminal[HT>]A second\nwindow[HE>]0[HA>]",
        ))
        .unwrap();
        assert_eq!(sources.len(), 2);
        assert_eq!(sources[0].target, "window:2147483648");
        assert_eq!(sources[0].address, "0x10");
        assert_eq!(sources[0].detail, "org.mozilla.firefox");
        assert_eq!(sources[1].title, "A secondwindow");
        assert!(sources[1].address.is_empty());
        assert!(parse_windows("").unwrap().is_empty());
        assert!(parse_windows("incomplete").is_err());
    }
}
