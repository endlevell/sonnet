use super::{BatteryReading, ClockReading, DomainEvent, EventBus, GlanceState, WeatherReading};
use crate::{Error, Result};
use serde::{Deserialize, Serialize};
use std::{
    cell::{Cell, RefCell},
    rc::Rc,
    str::FromStr,
};

/// Valid island presentation states; the renderer only forwards intent.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum IslandState {
    Hidden,
    Collapsed,
    Launcher,
    Wallpaper,
    Screenshot,
    Clipboard,
    Desktop,
    Tray,
    Picker,
    Overview,
    Widgets,
    #[serde(rename = "control-center")]
    ControlCenter,
    #[serde(rename = "power-menu")]
    PowerMenu,
}
impl IslandState {
    /// States accepted by IPC and the command-line interface.
    pub const ALL: [Self; 13] = [
        Self::Hidden,
        Self::Collapsed,
        Self::Launcher,
        Self::Wallpaper,
        Self::Screenshot,
        Self::Clipboard,
        Self::Desktop,
        Self::Tray,
        Self::Picker,
        Self::Overview,
        Self::Widgets,
        Self::ControlCenter,
        Self::PowerMenu,
    ];

    pub fn as_str(self) -> &'static str {
        match self {
            Self::Hidden => "hidden",
            Self::Collapsed => "collapsed",
            Self::Launcher => "launcher",
            Self::Clipboard => "clipboard",
            Self::Desktop => "desktop",
            Self::Tray => "tray",
            Self::Picker => "picker",
            Self::Overview => "overview",
            Self::Widgets => "widgets",
            Self::Screenshot => "screenshot",
            Self::Wallpaper => "wallpaper",
            Self::ControlCenter => "control-center",
            Self::PowerMenu => "power-menu",
        }
    }
}
impl FromStr for IslandState {
    type Err = Error;
    fn from_str(s: &str) -> Result<Self> {
        // Preserve scripts that opened the former details pane.
        if s == "expanded" {
            return Ok(Self::ControlCenter);
        }
        Self::ALL
            .into_iter()
            .find(|state| state.as_str() == s)
            .ok_or_else(|| {
                Error::InvalidArgs(format!(
                    "unknown island state {s:?}; choose {}",
                    Self::ALL.map(Self::as_str).join(", ")
                ))
            })
    }
}
/// Owns state transitions and suppresses redundant broadcasts.
pub struct IslandService {
    state: Cell<(IslandState, u64)>,
    bus: Rc<EventBus>,
    glance: RefCell<GlanceState>,
}
impl IslandService {
    pub fn new(bus: Rc<EventBus>) -> Self {
        Self {
            state: Cell::new((IslandState::Collapsed, 0)),
            bus,
            glance: RefCell::new(GlanceState::default()),
        }
    }
    pub fn glance(&self) -> serde_json::Value {
        serde_json::json!(&*self.glance.borrow())
    }
    pub(crate) fn update_clock(&self, reading: ClockReading) {
        let mut glance = self.glance.borrow_mut();
        if glance.clock == reading {
            return;
        }
        glance.clock = reading;
        self.bus.publish(DomainEvent::GlanceChanged(glance.clone()));
    }
    pub(crate) fn update_battery(&self, reading: BatteryReading) {
        let mut glance = self.glance.borrow_mut();
        if glance.battery == reading {
            return;
        }
        glance.battery = reading;
        self.bus.publish(DomainEvent::GlanceChanged(glance.clone()));
    }
    pub(crate) fn update_weather(&self, reading: WeatherReading) {
        let mut glance = self.glance.borrow_mut();
        if glance.weather == reading {
            return;
        }
        glance.weather = reading;
        self.bus.publish(DomainEvent::GlanceChanged(glance.clone()));
    }
    /// Acknowledge the pick independently of the wallpaper helper's result.
    pub fn wallpaper_picked(&self) {
        self.bus.publish(DomainEvent::WallpaperPicked);
    }
    pub fn toggle(&self) {
        self.set(if self.get() == IslandState::Collapsed {
            IslandState::ControlCenter
        } else {
            IslandState::Collapsed
        });
    }
    pub fn get(&self) -> IslandState {
        self.state.get().0
    }
    pub(crate) fn revision(&self) -> u64 {
        self.state.get().1
    }
    pub fn set(&self, state: IslandState) {
        let (current, revision) = self.state.get();
        if current != state {
            self.state.set((state, revision.wrapping_add(1)));
            self.bus.publish(DomainEvent::IslandChanged(state));
        }
    }
}
#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn only_changes_emit() {
        let bus = Rc::new(EventBus::new());
        let mut rx = bus.subscribe();
        let island = IslandService::new(bus);
        island.set(IslandState::Collapsed);
        assert!(rx.try_recv().is_err());
        island.set(IslandState::ControlCenter);
        assert!(rx.try_recv().is_ok());
        island.set(IslandState::ControlCenter);
        assert!(rx.try_recv().is_err());
    }
    #[test]
    fn toggle_is_owned_by_the_domain_and_glance_is_change_only() {
        let bus = Rc::new(EventBus::new());
        let island = IslandService::new(bus.clone());
        island.toggle();
        assert_eq!(island.get(), IslandState::ControlCenter);
        island.toggle();
        assert_eq!(island.get(), IslandState::Collapsed);
        let mut events = bus.subscribe();
        let reading = ClockReading {
            time: "14:08".into(),
            date: "Sun, 29 November".into(),
        };
        island.update_clock(reading.clone());
        let event = events.try_recv().unwrap().wire();
        assert_eq!(event.event, "island.glance");
        assert_eq!(event.data["clock"]["time"], "14:08");
        island.update_clock(reading);
        assert!(events.try_recv().is_err());
    }
}
