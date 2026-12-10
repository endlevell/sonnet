use super::Command;
use crate::{Result, client::Client};
use serde_json::Value;
use std::{fs::File, io::Read};
/// Reads bounded local source before sending it to the shared daemon runtime.
pub struct Run {
    path: String,
    args: Vec<String>,
}
impl Run {
    pub fn new(path: String, args: Vec<String>) -> Self {
        Self { path, args }
    }
}
impl Command for Run {
    fn run(&self, client: &mut Client) -> Result<Value> {
        let mut source = String::new();
        File::open(&self.path)
            .map_err(|e| format!("cannot read {}: {e}", self.path))?
            .take(48 * 1024 + 1)
            .read_to_string(&mut source)?;
        if source.len() > 48 * 1024 {
            return Err("script source exceeds 48 KiB".into());
        }
        client.call(
            "daemon",
            "run",
            vec![
                Value::String(source),
                Value::String(format!("@{}", self.path)),
                Value::Array(self.args.iter().cloned().map(Value::String).collect()),
            ],
        )
    }
}
