use super::Handler;
use crate::{Error, Result};
use serde_json::{Value, json};
use std::{cell::RefCell, collections::BTreeMap, rc::Rc};
/// Owns target registration and dispatch without holding registry borrows during calls.
pub struct Router {
    handlers: RefCell<BTreeMap<String, Rc<dyn Handler>>>,
}
impl Router {
    pub fn new() -> Self {
        Self {
            handlers: RefCell::new(BTreeMap::new()),
        }
    }
    pub fn register(&self, name: &str, handler: Rc<dyn Handler>) -> Result<()> {
        if name.is_empty()
            || name.len() > 64
            || !name
                .bytes()
                .all(|c| c.is_ascii_alphanumeric() || b"_-.".contains(&c))
        {
            return Err(Error::InvalidArgs(
                "target must contain 1–64 ASCII letters, digits, _, -, or .".into(),
            ));
        }
        let mut handlers = self.handlers.borrow_mut();
        if handlers.len() >= 64 {
            return Err(Error::InvalidArgs(
                "at most 64 targets may be registered".into(),
            ));
        }
        if handlers.contains_key(name) {
            return Err(Error::InvalidArgs(format!(
                "target already registered: {name}"
            )));
        }
        handlers.insert(name.into(), handler);
        Ok(())
    }
    pub fn call(&self, target: &str, function: &str, args: &[Value]) -> Result<Value> {
        self.handler(target)?.call(function, args)
    }

    pub(crate) async fn call_client(
        &self,
        target: &str,
        function: &str,
        args: &[Value],
    ) -> Result<Value> {
        let handler = self.handler(target)?;
        if let Some(reply) = handler.deferred(function, args) {
            return reply.await;
        }
        handler.call(function, args)
    }

    fn handler(&self, target: &str) -> Result<Rc<dyn Handler>> {
        self.handlers
            .borrow()
            .get(target)
            .cloned()
            .ok_or_else(|| Error::UnknownTarget(target.into()))
    }
    pub fn list(&self) -> Value {
        Value::Array(self.handlers.borrow().iter().map(|(name,h)|json!({"target":name,"origin":h.origin(),"functions":h.functions()})).collect())
    }
    pub fn clear_lua(&self) {
        self.handlers
            .borrow_mut()
            .retain(|_, h| h.origin() != "lua");
    }
}
impl Default for Router {
    fn default() -> Self {
        Self::new()
    }
}
