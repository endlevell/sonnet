use crate::{
    Error, Result,
    core::Notifications,
    ipc::{Handler, arity},
};
use serde_json::{Value, json};
use std::{
    cell::{Cell, RefCell},
    rc::Rc,
    time::Duration,
};
use tokio::{task::JoinHandle, time::Instant};

#[derive(Clone, Copy, Default)]
enum Mode {
    #[default]
    Focus,
    Break,
}

impl Mode {
    fn name(self) -> &'static str {
        match self {
            Self::Focus => "focus",
            Self::Break => "break",
        }
    }

    fn duration(self) -> Duration {
        Duration::from_secs(match self {
            Self::Focus => 25 * 60,
            Self::Break => 5 * 60,
        })
    }
}

#[derive(Clone, Copy, Default)]
enum Phase {
    #[default]
    Ready,
    Running(Instant),
    Paused(Duration),
    Finished,
}

/// Keeps a focus session alive across dashboard opens using one monotonic deadline.
pub(crate) struct FocusHandler {
    mode: Cell<Mode>,
    phase: Rc<Cell<Phase>>,
    task: RefCell<Option<JoinHandle<()>>>,
    notifications: Rc<Notifications>,
}

impl FocusHandler {
    pub(crate) fn new(notifications: Rc<Notifications>) -> Self {
        Self {
            mode: Cell::default(),
            phase: Rc::default(),
            task: RefCell::default(),
            notifications,
        }
    }

    fn stop_task(&self) {
        if let Some(task) = self.task.borrow_mut().take() {
            task.abort();
        }
    }

    fn start(&self) {
        let mode = self.mode.get();
        let duration = match self.phase.get() {
            Phase::Running(_) => return,
            Phase::Paused(left) => left,
            Phase::Ready | Phase::Finished => mode.duration(),
        };
        self.stop_task();
        let deadline = Instant::now() + duration;
        self.phase.set(Phase::Running(deadline));
        let notifications = self.notifications.clone();
        let phase = self.phase.clone();
        *self.task.borrow_mut() = Some(tokio::task::spawn_local(async move {
            tokio::time::sleep_until(deadline).await;
            phase.set(Phase::Finished);
            let title = match mode {
                Mode::Focus => "Focus session complete",
                Mode::Break => "Break complete",
            };
            notifications.push("Sonnet", title, "", 0, -1, false);
        }));
    }

    fn snapshot(&self) -> Value {
        let mode = self.mode.get();
        let total = mode.duration();
        let (status, left) = match self.phase.get() {
            Phase::Ready => ("ready", total),
            Phase::Running(deadline) => (
                "running",
                deadline.saturating_duration_since(Instant::now()),
            ),
            Phase::Paused(left) => ("paused", left),
            Phase::Finished => ("finished", Duration::ZERO),
        };
        json!({"mode":mode.name(),"status":status,"remainingMs":left.as_millis(),"totalMs":total.as_millis()})
    }
}

impl Drop for FocusHandler {
    fn drop(&mut self) {
        self.stop_task();
    }
}

impl Handler for FocusHandler {
    fn call(&self, name: &str, args: &[Value]) -> Result<Value> {
        match name {
            "get" => arity(args, 0)?,
            "start" => {
                arity(args, 0)?;
                self.start();
            }
            "pause" => {
                arity(args, 0)?;
                if let Phase::Running(deadline) = self.phase.get() {
                    let left = deadline.saturating_duration_since(Instant::now());
                    if !left.is_zero() {
                        self.stop_task();
                        self.phase.set(Phase::Paused(left));
                    }
                }
            }
            "reset" => {
                arity(args, 0)?;
                self.stop_task();
                self.phase.set(Phase::Ready);
            }
            "select" => {
                arity(args, 1)?;
                let mode = match args[0].as_str() {
                    Some("focus") => Mode::Focus,
                    Some("break") => Mode::Break,
                    _ => return Err(Error::InvalidArgs("Expected focus or break".into())),
                };
                if !matches!(self.phase.get(), Phase::Running(_)) {
                    self.stop_task();
                    self.mode.set(mode);
                    self.phase.set(Phase::Ready);
                }
            }
            _ => return Err(Error::UnknownFunction(name.into())),
        }
        Ok(self.snapshot())
    }

    fn functions(&self) -> Vec<String> {
        ["get", "start", "pause", "reset", "select"]
            .map(String::from)
            .into()
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::{config::SettingsStore, core::EventBus};

    #[tokio::test(flavor = "current_thread")]
    async fn resumed_deadline_posts_a_completion_notification() {
        tokio::task::LocalSet::new()
            .run_until(async {
                let bus = Rc::new(EventBus::new());
                let settings = Rc::new(SettingsStore::new(Default::default(), bus.clone()));
                let notifications = Rc::new(Notifications::new(bus, settings));
                let handler = FocusHandler::new(notifications.clone());
                handler.phase.set(Phase::Paused(Duration::from_millis(1)));
                handler.start();
                let task = handler.task.borrow_mut().take().unwrap();
                task.await.unwrap();
                assert_eq!(handler.snapshot()["status"], "finished");
                assert_eq!(
                    notifications.banner().unwrap().title,
                    "Focus session complete"
                );
            })
            .await;
    }
}
