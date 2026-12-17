use crate::{
    Error, Result,
    core::{DISMISSED, Notifications},
    ipc::{Handler, arity},
};
use serde_json::Value;
use std::rc::Rc;

/// Exposes banner and history snapshots and forwards explicit user actions.
pub(crate) struct NotificationHandler {
    service: Rc<Notifications>,
}

impl NotificationHandler {
    pub fn new(service: Rc<Notifications>) -> Self {
        Self { service }
    }
}

impl Handler for NotificationHandler {
    fn call(&self, name: &str, args: &[Value]) -> Result<Value> {
        match name {
            "get" => arity(args, 0)?,
            "dismiss" => {
                arity(args, 1)?;
                self.service.close(notification_id(&args[0])?, DISMISSED);
            }
            "history" => {
                arity(args, 0)?;
                return Ok(self.service.history()?);
            }
            "invoke" => {
                arity(args, 2)?;
                let key = args[1]
                    .as_str()
                    .ok_or_else(|| Error::InvalidArgs("expected an action key".into()))?;
                return Ok(Value::Bool(
                    self.service.invoke(notification_id(&args[0])?, key),
                ));
            }
            "clear" => {
                arity(args, 0)?;
                self.service.clear_history();
                return Ok(Value::Null);
            }
            _ => return Err(Error::UnknownFunction(name.into())),
        }
        Ok(serde_json::to_value(self.service.banner())?)
    }

    fn functions(&self) -> Vec<String> {
        ["get", "dismiss", "history", "invoke", "clear"]
            .map(String::from)
            .into()
    }
}

fn notification_id(value: &Value) -> Result<u32> {
    value
        .as_u64()
        .and_then(|id| u32::try_from(id).ok())
        .ok_or_else(|| Error::InvalidArgs("expected a notification ID".into()))
}
