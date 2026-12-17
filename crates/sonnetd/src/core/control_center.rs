use super::{
    ControlAction, ControlSnapshot, DomainEvent, EventBus, IslandService, IslandState,
    Notifications,
};
use crate::{
    Error, Result,
    services::{
        DesktopControls,
        radio::{RadioAction, RadioKind, RadioSnapshot},
    },
};
use std::{
    cell::{Cell, RefCell},
    rc::Rc,
};
use tokio::task::JoinHandle;

/// Owns control-center snapshots and serializes desktop mutations.
pub struct ControlCenter {
    desktop: Rc<DesktopControls>,
    notifications: Rc<Notifications>,
    island: Rc<IslandService>,
    bus: Rc<EventBus>,
    snapshot: RefCell<ControlSnapshot>,
    task: RefCell<Option<JoinHandle<()>>>,
    radio_kind: Cell<Option<RadioKind>>,
}

enum Update {
    Standard(Option<ControlAction>),
    Radio(RadioAction),
}

impl ControlCenter {
    pub(crate) fn new(
        desktop: DesktopControls,
        notifications: Rc<Notifications>,
        island: Rc<IslandService>,
        bus: Rc<EventBus>,
    ) -> Self {
        Self {
            desktop: Rc::new(desktop),
            notifications,
            island,
            bus,
            snapshot: RefCell::default(),
            task: RefCell::default(),
            radio_kind: Cell::default(),
        }
    }

    pub fn get(&self) -> ControlSnapshot {
        self.with_notifications(self.snapshot.borrow().clone())
    }

    fn with_notifications(&self, mut snapshot: ControlSnapshot) -> ControlSnapshot {
        let (focus, previews) = self.notifications.control_preview();
        snapshot.focus = Some(focus);
        snapshot.notifications = Some(previews);
        snapshot
    }

    pub(crate) fn set_focus(&self, enabled: bool) -> Result<()> {
        self.require_open()?;
        self.notifications.set_focus(enabled);
        self.publish_notifications();
        Ok(())
    }

    pub(crate) fn dismiss(&self, id: u32) -> Result<()> {
        self.require_open()?;
        if !self.notifications.dismiss_recent(id) {
            return Err(Error::InvalidArgs(
                "notification is no longer in the list".into(),
            ));
        }
        self.publish_notifications();
        Ok(())
    }

    pub(crate) fn require_open(&self) -> Result<()> {
        if self.island.get() != IslandState::ControlCenter {
            return Err(Error::InvalidArgs("control center is closed".into()));
        }
        Ok(())
    }

    pub fn toggle(&self) {
        self.island.set(match self.island.get() {
            IslandState::ControlCenter => IslandState::Collapsed,
            _ => IslandState::ControlCenter,
        });
    }

    pub fn handle_event(self: &Rc<Self>, event: &DomainEvent) {
        if matches!(
            event,
            DomainEvent::IslandChanged(IslandState::ControlCenter)
        ) {
            let _ = self.update(None);
        } else if matches!(event, DomainEvent::IslandChanged(_)) {
            self.close_radio();
        } else if matches!(event, DomainEvent::NotificationChanged(_))
            && self.island.get() == IslandState::ControlCenter
        {
            self.publish_notifications();
        }
    }

    pub(crate) fn update(self: &Rc<Self>, action: Option<ControlAction>) -> Result<()> {
        self.start_update(Update::Standard(action))
    }

    pub(crate) fn radio(self: &Rc<Self>, action: RadioAction) -> Result<()> {
        if !matches!(action, RadioAction::Open(_))
            && !self
                .snapshot
                .borrow()
                .radio
                .as_ref()
                .is_some_and(|radio| radio.accepts(&action))
        {
            return Err(Error::InvalidArgs(
                "This network or device is no longer available".into(),
            ));
        }
        self.start_update(Update::Radio(action))
    }

    pub(crate) fn close_radio(&self) {
        self.radio_kind.set(None);
        let mut snapshot = self.get();
        if snapshot.radio.take().is_some() {
            snapshot.error = None;
            self.publish(snapshot);
        }
    }

    fn start_update(self: &Rc<Self>, change: Update) -> Result<()> {
        self.require_open()?;
        let mut next = self.get();
        if next.busy {
            return Err(Error::InvalidArgs(
                "control center is already updating".into(),
            ));
        }
        if let Update::Standard(Some(ControlAction::PowerProfile(profile))) = &change
            && !next.power_profiles.contains(profile)
        {
            return Err(Error::InvalidArgs(
                "This power profile is unavailable".into(),
            ));
        }
        next.busy = true;
        next.error = None;
        if let Update::Radio(RadioAction::Open(kind)) = &change {
            self.radio_kind.set(Some(*kind));
        }
        let kind = self.radio_kind.get();
        let previous = next.radio.clone();
        self.publish(next);

        let service = Rc::downgrade(self);
        let desktop = self.desktop.clone();
        *self.task.borrow_mut() = Some(tokio::task::spawn_local(async move {
            let radio_action = matches!(change, Update::Radio(_));
            let scan = matches!(
                change,
                Update::Radio(RadioAction::Scan | RadioAction::Open(RadioKind::Wifi))
                    | Update::Standard(Some(ControlAction::Wifi(true)))
            );
            let mut password_for = None;
            let mut error = match change {
                Update::Standard(Some(action)) if !desktop.apply(&action).await => {
                    Some(action.description())
                }
                Update::Radio(
                    action @ (RadioAction::Connect { .. } | RadioAction::Disconnect(_)),
                ) => {
                    if let Some(previous) = previous {
                        let (password, error) = previous.change(action).await;
                        password_for = password;
                        error
                    } else {
                        None
                    }
                }
                _ => None,
            };
            let mut next = desktop.read().await;
            if let Some(kind) = kind
                && service
                    .upgrade()
                    .is_some_and(|service| service.radio_kind.get() == Some(kind))
            {
                let enabled = match kind {
                    RadioKind::Wifi => next.wifi,
                    RadioKind::Bluetooth => next.bluetooth,
                };
                let (mut radio, read_error) =
                    RadioSnapshot::read(kind, enabled == Some(true), scan).await;
                radio.password_for = password_for;
                next.radio = Some(radio);
                error = error.or(read_error);
            }
            next.error = error;
            if let Some(service) = service.upgrade() {
                if service.radio_kind.get().is_none() {
                    next.radio = None;
                    if radio_action {
                        next.error = None;
                    }
                }
                service.publish(next);
            }
        }));
        Ok(())
    }

    fn publish_notifications(&self) {
        let snapshot = self.snapshot.borrow().clone();
        self.publish(snapshot);
    }

    fn publish(&self, snapshot: ControlSnapshot) {
        let snapshot = self.with_notifications(snapshot);
        if *self.snapshot.borrow() != snapshot {
            *self.snapshot.borrow_mut() = snapshot.clone();
            self.bus.publish(DomainEvent::ControlChanged(snapshot));
        }
    }
}

impl Drop for ControlCenter {
    fn drop(&mut self) {
        if let Some(task) = self.task.get_mut().take() {
            task.abort();
        }
    }
}
