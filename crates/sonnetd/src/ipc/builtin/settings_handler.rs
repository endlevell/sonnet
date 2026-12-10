use crate::{
    Error, Result,
    config::{HyprlandSettings, SettingsStore},
    core::{DomainEvent, EventBus},
    ipc::{Handler, arity, handler::Reply},
};
use serde_json::Value;
use std::rc::Rc;

/// Exposes the preference schema, live values, and edits to renderers.
pub struct SettingsHandler {
    store: Rc<SettingsStore>,
    hyprland: Rc<HyprlandSettings>,
    bus: Rc<EventBus>,
}

impl SettingsHandler {
    pub fn new(
        store: Rc<SettingsStore>,
        bus: Rc<EventBus>,
        hyprland: Rc<HyprlandSettings>,
    ) -> Self {
        Self {
            store,
            bus,
            hyprland,
        }
    }
}

impl Handler for SettingsHandler {
    fn deferred<'a>(&'a self, name: &'a str, args: &'a [Value]) -> Option<Reply<'a>> {
        match name {
            "keybinds" => Some(Box::pin(async {
                arity(args, 0)?;
                self.hyprland.keybinds().await
            })),
            "keybind-edit" => Some(Box::pin(async {
                arity(args, 1)?;
                self.hyprland.edit_keybind(&args[0]).await
            })),
            _ => None,
        }
    }
    fn call(&self, name: &str, args: &[Value]) -> Result<Value> {
        match name {
            "hyprland" => {
                arity(args, 0)?;
                Ok(self.hyprland.status())
            }
            "toggle" => {
                arity(args, 0)?;
                self.bus.publish(DomainEvent::SettingsToggle);
                Ok(Value::Null)
            }
            "get" => {
                arity(args, 0)?;
                Ok(self.store.snapshot())
            }
            "schema" => {
                arity(args, 0)?;
                Ok(self.store.schema())
            }
            "set" => {
                arity(args, 1)?;
                self.store.set(&args[0], true)?;
                Ok(Value::Null)
            }
            "reset" => {
                arity(args, 0)?;
                self.store.reset("");
                Ok(Value::Null)
            }
            _ => Err(Error::UnknownFunction(name.into())),
        }
    }

    fn functions(&self) -> Vec<String> {
        [
            "get",
            "schema",
            "set",
            "reset",
            "toggle",
            "hyprland",
            "keybinds",
            "keybind-edit",
        ]
        .map(String::from)
        .into()
    }
}
