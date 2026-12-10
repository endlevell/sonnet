use crate::{
    Error, Result,
    core::ThemeService,
    ipc::{Handler, arity},
};
use serde_json::Value;
use std::rc::Rc;
/// Keeps theme loading and validation in its domain service.
pub struct ThemeHandler {
    service: Rc<ThemeService>,
}
impl ThemeHandler {
    pub fn new(service: Rc<ThemeService>) -> Self {
        Self { service }
    }
}
impl Handler for ThemeHandler {
    fn call(&self, name: &str, args: &[Value]) -> Result<Value> {
        arity(args, 0)?;
        match name {
            "get" => {}
            "reload" => {
                self.service.reload()?;
            }
            _ => return Err(Error::UnknownFunction(name.into())),
        }
        Ok(self.service.get())
    }
    fn functions(&self) -> Vec<String> {
        vec!["get".into(), "reload".into()]
    }
}
