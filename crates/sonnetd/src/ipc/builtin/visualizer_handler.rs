use crate::{
    Error, Result,
    config::SettingsStore,
    ipc::{Handler, arity},
};
use serde_json::{Value, json};
use std::rc::Rc;

/// Writes the same persistent preferences used by the desktop visualizer settings page.
pub struct VisualizerHandler(Rc<SettingsStore>);

impl VisualizerHandler {
    pub fn new(settings: Rc<SettingsStore>) -> Self {
        Self(settings)
    }
}

impl Handler for VisualizerHandler {
    fn call(&self, name: &str, args: &[Value]) -> Result<Value> {
        match name {
            "enable" | "disable" | "toggle" => {
                arity(args, 0)?;
                let enabled = match name {
                    "enable" => true,
                    "disable" => false,
                    _ => !self.0.flag("visualizer.enabled", false),
                };
                self.0.set(&json!({"visualizer.enabled": enabled}), false)?;
                Ok(json!(enabled))
            }
            "style" => {
                arity(args, 1)?;
                let style = args[0]
                    .as_str()
                    .ok_or_else(|| Error::InvalidArgs("Expected bars, radial, or wave".into()))?;
                self.0.set(&json!({"visualizer.style": style}), false)?;
                Ok(json!(style))
            }
            _ => Err(Error::UnknownFunction(name.into())),
        }
    }

    fn functions(&self) -> Vec<String> {
        ["toggle", "enable", "disable", "style"]
            .into_iter()
            .map(str::to_owned)
            .collect()
    }
}
