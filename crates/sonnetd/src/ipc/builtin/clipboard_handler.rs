use crate::{
    Error, Result,
    core::ClipboardService,
    ipc::{Handler, arity, handler::Reply},
};
use serde_json::Value;
use std::rc::Rc;

/// Routes clipboard actions without publishing clipboard content to the event bus.
pub struct ClipboardHandler(Rc<ClipboardService>);

impl ClipboardHandler {
    pub fn new(service: Rc<ClipboardService>) -> Self {
        Self(service)
    }
}

impl Handler for ClipboardHandler {
    fn call(&self, name: &str, args: &[Value]) -> Result<Value> {
        match name {
            "toggle" => {
                arity(args, 0)?;
                self.0.toggle()?;
            }
            "release-preview" => self.0.release_preview(item_id(args)?),
            _ => return Err(Error::UnknownFunction(name.into())),
        }
        Ok(Value::Null)
    }

    fn deferred<'a>(&'a self, name: &'a str, args: &'a [Value]) -> Option<Reply<'a>> {
        match name {
            "list" => Some(Box::pin(async move {
                arity(args, 1)?;
                let category = args[0]
                    .as_str()
                    .ok_or_else(|| Error::InvalidArgs("Expected a clipboard category".into()))?;
                self.0.list(category).await
            })),
            "preview" => Some(Box::pin(
                async move { self.0.preview(item_id(args)?).await },
            )),
            "copy" => Some(Box::pin(async move { self.0.copy(item_id(args)?).await })),
            _ => None,
        }
    }

    fn functions(&self) -> Vec<String> {
        ["toggle", "list", "preview", "release-preview", "copy"]
            .map(String::from)
            .into()
    }
}

fn item_id(args: &[Value]) -> Result<u64> {
    arity(args, 1)?;
    args[0]
        .as_str()
        .and_then(|id| id.parse().ok())
        .ok_or_else(|| Error::InvalidArgs("Expected a clipboard item ID string".into()))
}
