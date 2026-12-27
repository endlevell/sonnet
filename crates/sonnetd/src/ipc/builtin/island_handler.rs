use crate::{
    Error, Result,
    core::{IslandService, IslandState},
    ipc::{Handler, arity},
};
use serde_json::Value;
use std::rc::Rc;
/// Exposes validated island transitions through IPC.
pub struct IslandHandler {
    service: Rc<IslandService>,
}
impl IslandHandler {
    pub fn new(service: Rc<IslandService>) -> Self {
        Self { service }
    }
}
impl Handler for IslandHandler {
    fn call(&self, name: &str, args: &[Value]) -> Result<Value> {
        if name == "glance" {
            arity(args, 0)?;
            return Ok(self.service.glance());
        }
        if name == "widget-stats" {
            arity(args, 0)?;
            return Ok(crate::services::widget_stats::snapshot());
        }
        match name {
            "get" => arity(args, 0)?,
            "wallpaper-success" => {
                arity(args, 0)?;
                self.service.wallpaper_picked();
                return Ok(Value::Null);
            }
            "toggle" => {
                arity(args, 0)?;
                self.service.toggle();
            }
            "widgets" | "tray" => {
                arity(args, 0)?;
                let pane = if name == "tray" {
                    IslandState::Tray
                } else {
                    IslandState::Widgets
                };
                self.service.set(if self.service.get() == pane {
                    IslandState::Collapsed
                } else {
                    pane
                });
            }
            "set" => {
                arity(args, 1)?;
                let s = args[0]
                    .as_str()
                    .ok_or_else(|| Error::InvalidArgs("state must be a string".into()))?;
                self.service.set(s.parse()?);
            }
            _ => return Err(Error::UnknownFunction(name.into())),
        }
        Ok(Value::String(self.service.get().as_str().into()))
    }
    fn functions(&self) -> Vec<String> {
        [
            "get",
            "set",
            "glance",
            "toggle",
            "wallpaper-success",
            "widgets",
            "tray",
            "widget-stats",
        ]
        .map(String::from)
        .into()
    }
}
