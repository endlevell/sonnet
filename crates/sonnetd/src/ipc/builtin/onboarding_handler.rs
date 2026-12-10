use crate::{
    Error, Result,
    config::SettingsStore,
    core::{DomainEvent, EventBus},
    ipc::{Handler, arity},
};
use serde_json::{Value, json};
use std::rc::Rc;

/// Claims a fresh install and routes replay and dismissal to the shell.
pub(crate) struct OnboardingHandler {
    settings: Rc<SettingsStore>,
    bus: Rc<EventBus>,
}

impl OnboardingHandler {
    pub fn new(settings: Rc<SettingsStore>, bus: Rc<EventBus>) -> Self {
        Self { settings, bus }
    }
}

impl Handler for OnboardingHandler {
    fn call(&self, name: &str, args: &[Value]) -> Result<Value> {
        arity(args, 0)?;
        match name {
            "first-run" => return Ok(json!(self.settings.claim_onboarding()?)),
            "start" => self.bus.publish(DomainEvent::OnboardingRequested(true)),
            "skip" | "complete" => {
                self.settings
                    .set(&json!({"onboarding.completed": true}), false)?;
                if name == "skip" {
                    self.bus.publish(DomainEvent::OnboardingRequested(false));
                }
            }
            _ => return Err(Error::UnknownFunction(name.into())),
        }
        Ok(Value::Null)
    }

    fn functions(&self) -> Vec<String> {
        ["start", "skip", "first-run", "complete"]
            .map(String::from)
            .into()
    }
}
