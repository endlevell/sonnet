use crate::{
    Error, Result,
    core::MotionService,
    ipc::{Handler, arity},
};
use serde_json::Value;
use std::rc::Rc;

/// Exposes persisted motion settings to IPC clients.
pub struct MotionHandler {
    service: Rc<MotionService>,
}

impl MotionHandler {
    pub fn new(service: Rc<MotionService>) -> Self {
        Self { service }
    }
}

impl Handler for MotionHandler {
    fn call(&self, name: &str, args: &[Value]) -> Result<Value> {
        match name {
            "get" => {
                arity(args, 0)?;
                Ok(self.service.get())
            }
            "set" => {
                arity(args, 1)?;
                self.service.set(&args[0])
            }
            "reset" => {
                arity(args, 0)?;
                Ok(self.service.reset())
            }
            _ => Err(Error::UnknownFunction(name.into())),
        }
    }

    fn functions(&self) -> Vec<String> {
        ["get", "set", "reset"].map(String::from).into()
    }
}
