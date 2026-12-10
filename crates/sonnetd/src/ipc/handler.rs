use crate::{Error, Result};
use serde_json::Value;
use std::{future::Future, pin::Pin};

pub(crate) type Reply<'a> = Pin<Box<dyn Future<Output = Result<Value>> + 'a>>;
/// Behavior boundary shared by built-in and Lua targets.
pub trait Handler {
    fn call(&self, fn_name: &str, args: &[Value]) -> Result<Value>;
    // Deferred actions keep request ordering while the connection continues to forward events.
    fn deferred<'a>(&'a self, _name: &'a str, _args: &'a [Value]) -> Option<Reply<'a>> {
        None
    }

    fn functions(&self) -> Vec<String>;
    fn origin(&self) -> &'static str {
        "builtin"
    }
}
pub(crate) fn arity(args: &[Value], n: usize) -> Result<()> {
    if args.len() == n {
        Ok(())
    } else {
        Err(Error::InvalidArgs(format!(
            "expected {n} arguments, got {}",
            args.len()
        )))
    }
}
