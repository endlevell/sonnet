use crate::{
    Error, Result,
    core::{CaptureService, CaptureSource},
    ipc::{Handler, arity},
};
use serde_json::Value;
use std::rc::Rc;

/// Opens the capture pane, lists selectable windows, and accepts a capture intent.
pub struct CaptureHandler {
    service: Rc<CaptureService>,
}

impl CaptureHandler {
    pub fn new(service: Rc<CaptureService>) -> Self {
        Self { service }
    }
}

impl Handler for CaptureHandler {
    fn call(&self, name: &str, args: &[Value]) -> Result<Value> {
        match name {
            "toggle" => {
                arity(args, 0)?;
                self.service.toggle();
            }
            "windows" => {
                arity(args, 1)?;
                self.service.windows(request_id(&args[0])?)?;
            }
            "save" | "save-area" => {
                arity(args, 2)?;
                let source: CaptureSource = serde_json::from_value(args[0].clone())
                    .map_err(|_| Error::InvalidArgs("Invalid screenshot source".into()))?;
                let request = request_id(&args[1])?;
                if name == "save-area" {
                    self.service.save_area(source, request)?;
                } else {
                    self.service.save(source, request)?;
                }
            }
            _ => return Err(Error::UnknownFunction(name.into())),
        }
        Ok(Value::Null)
    }

    fn functions(&self) -> Vec<String> {
        ["toggle", "windows", "save", "save-area"]
            .map(String::from)
            .into()
    }
}

fn request_id(value: &Value) -> Result<u32> {
    value
        .as_u64()
        .and_then(|id| u32::try_from(id).ok())
        .ok_or_else(|| Error::InvalidArgs("Invalid screenshot request ID".into()))
}
