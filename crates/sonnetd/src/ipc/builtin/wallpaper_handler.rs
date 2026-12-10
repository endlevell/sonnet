use crate::{
    Error, Result,
    core::WallpaperService,
    ipc::{Handler, arity},
};
use serde_json::Value;
use std::rc::Rc;

/// Validates wallpaper intents; clients never provide a command or image path.
pub struct WallpaperHandler {
    service: Rc<WallpaperService>,
}
impl WallpaperHandler {
    pub fn new(service: Rc<WallpaperService>) -> Self {
        Self { service }
    }
}
impl Handler for WallpaperHandler {
    fn call(&self, name: &str, args: &[Value]) -> Result<Value> {
        match name {
            "current" => {
                arity(args, 0)?;
                return Ok(serde_json::to_value(self.service.current_url())?);
            }
            "get" => arity(args, 0)?,
            "toggle" => {
                arity(args, 0)?;
                self.service.toggle();
            }
            "move" => {
                arity(args, 1)?;
                self.service.step(
                    args[0]
                        .as_i64()
                        .ok_or_else(|| Error::InvalidArgs("direction must be -1 or 1".into()))?,
                )?;
            }
            "search" => {
                arity(args, 1)?;
                self.service.search(
                    args[0]
                        .as_str()
                        .ok_or_else(|| Error::InvalidArgs("query must be a string".into()))?,
                )?;
            }
            "select" => {
                arity(args, 1)?;
                let offset = args[0]
                    .as_i64()
                    .ok_or_else(|| Error::InvalidArgs("offset must be an integer".into()))?;
                self.service.select_offset(offset)?;
            }
            "apply" => {
                arity(args, 0)?;
                self.service.apply()?;
            }
            _ => return Err(Error::UnknownFunction(name.into())),
        }
        Ok(serde_json::to_value(self.service.get())?)
    }
    fn functions(&self) -> Vec<String> {
        [
            "get", "current", "toggle", "move", "search", "select", "apply",
        ]
        .map(String::from)
        .into()
    }
}
