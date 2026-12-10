use crate::{
    Error, Result,
    core::Picker,
    ipc::{ClientStats, Handler, arity, handler::Reply},
};
use serde_json::Value;
use std::rc::Rc;

/// Connects portal clients and the graphical renderer to a single picker prompt.
pub(crate) struct PickerHandler {
    picker: Rc<Picker>,
    stats: Rc<ClientStats>,
}

impl PickerHandler {
    pub(crate) fn new(picker: Rc<Picker>, stats: Rc<ClientStats>) -> Self {
        Self { picker, stats }
    }

    fn open<'a>(&'a self, args: &'a [Value]) -> Reply<'a> {
        Box::pin(async move {
            arity(args, 3)?;
            self.stats.require_qml()?;
            let token = args[0]
                .as_str()
                .filter(|id| !id.is_empty() && id.len() <= 64)
                .ok_or_else(invalid)?;
            let windows = args[1].as_str().ok_or_else(invalid)?;
            let remember = args[2].as_bool().ok_or_else(invalid)?;
            let id = self.picker.reserve();
            tokio::select! {
                biased;
                result = self.picker.open(id, token.into(), windows, remember) => result,
                () = self.picker.replaced(id) => Ok(Value::Null),
                () = self.stats.renderer_disconnected() => Err(Error::Config("Sonnet's graphical shell disconnected".into())),
            }
        })
    }
}

fn invalid() -> Error {
    Error::InvalidArgs("Invalid screen-sharing picker arguments".into())
}

impl Handler for PickerHandler {
    fn call(&self, name: &str, args: &[Value]) -> Result<Value> {
        if name == "preview" {
            arity(args, 0)?;
            self.stats.require_qml()?;
            self.picker.preview()?;
        } else {
            match name {
                "ready" | "cancel" => arity(args, 1)?,
                "choose" => arity(args, 3)?,
                _ => return Err(Error::UnknownFunction(name.into())),
            }
            let id = args[0].as_u64().ok_or_else(invalid)?;
            match name {
                "ready" => self.picker.ready(id)?,
                "cancel" => self.picker.cancel(id),
                _ => self.picker.choose(
                    id,
                    args[1].as_str().ok_or_else(invalid)?,
                    args[2].as_bool().ok_or_else(invalid)?,
                )?,
            }
        }
        Ok(Value::Null)
    }

    fn deferred<'a>(&'a self, name: &'a str, args: &'a [Value]) -> Option<Reply<'a>> {
        (name == "open").then(|| self.open(args))
    }

    fn functions(&self) -> Vec<String> {
        ["open", "ready", "choose", "cancel", "preview"]
            .map(str::to_owned)
            .into()
    }
}
