use crate::{
    Error, Result,
    core::{PowerAction, PowerMenu},
    ipc::{ClientStats, Handler, arity},
};
use serde_json::Value;
use std::rc::Rc;

/// Exposes the power menu and its explicit confirmation step to local clients.
pub struct PowerHandler {
    menu: Rc<PowerMenu>,
    clients: Rc<ClientStats>,
}

impl PowerHandler {
    pub fn new(menu: Rc<PowerMenu>, clients: Rc<ClientStats>) -> Self {
        Self { menu, clients }
    }
}

impl Handler for PowerHandler {
    fn call(&self, name: &str, args: &[Value]) -> Result<Value> {
        match name {
            "get" => arity(args, 0)?,
            "toggle" => {
                arity(args, 0)?;
                self.menu.toggle();
            }
            "select" | "confirm" => {
                arity(args, 1)?;
                let action: PowerAction = args[0]
                    .as_str()
                    .ok_or_else(|| Error::InvalidArgs("power action must be a string".into()))?
                    .parse()?;
                if name == "select" {
                    self.menu.select(action)?;
                } else {
                    if action == PowerAction::Lock {
                        self.clients.require_qml()?;
                    }
                    self.menu.confirm(action)?;
                }
            }
            "cancel" => {
                arity(args, 0)?;
                self.menu.cancel()?;
            }
            _ => return Err(Error::UnknownFunction(name.into())),
        }
        Ok(serde_json::to_value(self.menu.get())?)
    }

    fn functions(&self) -> Vec<String> {
        ["get", "toggle", "select", "confirm", "cancel"]
            .map(String::from)
            .into()
    }
}
