use super::{DomainEvent, EventBus, IslandService, IslandState};
use crate::{Error, Result};
use serde::Serialize;
use std::{
    cell::{Cell, RefCell},
    process::Stdio,
    rc::Rc,
    str::FromStr,
    time::Duration,
};
use tokio::{process::Command, task::JoinHandle};

/// The only session actions the island can request.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize)]
#[serde(rename_all = "lowercase")]
pub enum PowerAction {
    Lock,
    Logout,
    Reboot,
    Shutdown,
}

impl FromStr for PowerAction {
    type Err = Error;

    fn from_str(value: &str) -> Result<Self> {
        match value {
            "lock" => Ok(Self::Lock),
            "logout" => Ok(Self::Logout),
            "reboot" => Ok(Self::Reboot),
            "shutdown" => Ok(Self::Shutdown),
            _ => Err(Error::InvalidArgs("unknown power action".into())),
        }
    }
}

impl PowerAction {
    fn command(self) -> Option<Command> {
        let command = match self {
            Self::Lock => return None,
            Self::Logout => {
                let mut command = Command::new("hyprctl");
                command.args(["dispatch", "hl.dsp.exit()"]);
                command
            }
            Self::Reboot | Self::Shutdown => {
                let mut command = Command::new("loginctl");
                command.args([
                    "--no-ask-password",
                    if self == Self::Reboot {
                        "reboot"
                    } else {
                        "poweroff"
                    },
                ]);
                command
            }
        };
        Some(command)
    }

    fn failure(self) -> &'static str {
        match self {
            Self::Lock => "Couldn’t lock the session",
            Self::Logout => "Couldn’t log out of Hyprland",
            Self::Reboot => "Couldn’t reboot the computer",
            Self::Shutdown => "Couldn’t shut down the computer",
        }
    }
}

/// The action awaiting confirmation and the outcome of the latest request.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Serialize)]
pub struct PowerSnapshot {
    pub prompt: Option<PowerAction>,
    pub busy: bool,
    pub error: Option<&'static str>,
}

/// Owns confirmation and runs one native session action at a time.
pub struct PowerMenu {
    island: Rc<IslandService>,
    bus: Rc<EventBus>,
    state: Cell<(u64, PowerSnapshot)>,
    task: RefCell<Option<JoinHandle<()>>>,
}

impl PowerMenu {
    pub fn new(island: Rc<IslandService>, bus: Rc<EventBus>) -> Self {
        Self {
            island,
            bus,
            state: Cell::default(),
            task: RefCell::default(),
        }
    }

    pub fn get(&self) -> PowerSnapshot {
        let (revision, snapshot) = self.state.get();
        if revision == self.island.revision() {
            snapshot
        } else {
            PowerSnapshot {
                busy: snapshot.busy,
                ..PowerSnapshot::default()
            }
        }
    }

    pub fn toggle(&self) {
        self.island
            .set(if self.island.get() == IslandState::PowerMenu {
                IslandState::Collapsed
            } else {
                IslandState::PowerMenu
            });
    }

    pub fn select(&self, action: PowerAction) -> Result<()> {
        self.require_open()?;
        if self.get().busy {
            return Err(Error::InvalidArgs(
                "a power action is already running".into(),
            ));
        }
        self.publish(PowerSnapshot {
            prompt: Some(action),
            ..PowerSnapshot::default()
        });
        Ok(())
    }

    pub fn confirm(self: &Rc<Self>, action: PowerAction) -> Result<()> {
        self.require_open()?;
        let snapshot = self.get();
        if snapshot.busy || snapshot.prompt != Some(action) {
            return Err(Error::InvalidArgs("no matching power confirmation".into()));
        }
        if let Some(command) = action.command() {
            self.execute(action, command);
        } else {
            // The renderer takes the lock from the menu's current geometry.
            self.bus.publish(DomainEvent::LockRequested);
            self.island.set(IslandState::Collapsed);
            self.publish(PowerSnapshot::default());
        }
        Ok(())
    }

    pub fn cancel(&self) -> Result<()> {
        self.require_open()?;
        let snapshot = self.get();
        if snapshot.prompt.is_some() && !snapshot.busy {
            self.publish(PowerSnapshot::default());
        } else {
            self.island.set(IslandState::Collapsed);
        }
        Ok(())
    }

    fn require_open(&self) -> Result<()> {
        if self.island.get() == IslandState::PowerMenu {
            Ok(())
        } else {
            Err(Error::InvalidArgs("power menu is closed".into()))
        }
    }

    fn execute(self: &Rc<Self>, action: PowerAction, mut command: Command) {
        let revision = self.island.revision();
        self.publish(PowerSnapshot {
            busy: true,
            prompt: Some(action),
            error: None,
        });
        command
            .stdin(Stdio::null())
            .stdout(Stdio::null())
            .kill_on_drop(true);
        let service = Rc::downgrade(self);
        *self.task.borrow_mut() = Some(tokio::task::spawn_local(async move {
            let result = tokio::time::timeout(Duration::from_secs(10), command.status()).await;
            let error = match result {
                Ok(Ok(status)) if status.success() => None,
                failure => {
                    eprintln!("sonnetd: {action:?}: {failure:?}");
                    Some(action.failure())
                }
            };
            if let Some(service) = service.upgrade() {
                if service.island.revision() != revision {
                    service.publish(PowerSnapshot::default());
                } else if error.is_some() {
                    service.publish(PowerSnapshot {
                        error,
                        ..PowerSnapshot::default()
                    });
                } else {
                    service.island.set(IslandState::Collapsed);
                    service.publish(PowerSnapshot::default());
                }
            }
        }));
    }

    fn publish(&self, snapshot: PowerSnapshot) {
        let next = (self.island.revision(), snapshot);
        if self.state.replace(next) != next {
            self.bus.publish(DomainEvent::PowerChanged(snapshot));
        }
    }
}

impl Drop for PowerMenu {
    fn drop(&mut self) {
        if let Some(task) = self.task.get_mut().take() {
            task.abort();
        }
    }
}
