use crate::{
    Error, Result,
    core::LauncherService,
    ipc::{Handler, arity},
};
use serde_json::Value;
use std::rc::Rc;

/// Validates launcher intents at the socket/Lua boundary.
pub struct LauncherHandler {
    service: Rc<LauncherService>,
}
impl LauncherHandler {
    pub fn new(service: Rc<LauncherService>) -> Self {
        Self { service }
    }
}
impl Handler for LauncherHandler {
    fn call(&self, name: &str, args: &[Value]) -> Result<Value> {
        match name {
            "get" => {
                arity(args, 0)?;
            }
            "toggle" => {
                arity(args, 0)?;
                self.service.toggle();
            }
            "search" => {
                arity(args, 1)?;
                self.service.search(
                    args[0]
                        .as_str()
                        .ok_or_else(|| Error::InvalidArgs("query must be a string".into()))?,
                )?;
            }
            "move" => {
                arity(args, 1)?;
                self.service.step(
                    args[0]
                        .as_i64()
                        .ok_or_else(|| Error::InvalidArgs("direction must be -1 or 1".into()))?,
                )?;
            }
            "launch" => {
                if args.len() > 1 {
                    return Err(Error::InvalidArgs(
                        "launch expects zero arguments or one application ID".into(),
                    ));
                }
                let id = args
                    .first()
                    .map(|v| {
                        v.as_str().ok_or_else(|| {
                            Error::InvalidArgs("application ID must be a string".into())
                        })
                    })
                    .transpose()?;
                self.service.launch(id)?;
            }
            _ => return Err(Error::UnknownFunction(name.into())),
        }
        Ok(serde_json::to_value(self.service.get())?)
    }
    fn functions(&self) -> Vec<String> {
        ["get", "toggle", "search", "move", "launch"]
            .map(String::from)
            .into()
    }
}
