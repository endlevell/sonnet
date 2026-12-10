use crate::{
    Error, Result,
    core::{DISMISSED, Notifications},
    ipc::{Handler, arity},
};
use serde_json::Value;
use std::rc::Rc;

/// Exposes the banner snapshot and accepts explicit dismissals from the island.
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
                let id = args[0]
                    .as_u64()
                    .and_then(|id| u32::try_from(id).ok())
                    .ok_or_else(|| Error::InvalidArgs("expected a notification ID".into()))?;
                self.service.close(id, DISMISSED);
            }
            _ => return Err(Error::UnknownFunction(name.into())),
        }
        Ok(serde_json::to_value(self.service.banner())?)
    }

    fn functions(&self) -> Vec<String> {
        ["get", "dismiss"].map(String::from).into()
    }
}
