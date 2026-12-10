use super::Command;
use crate::{Result, client::Client};
use serde_json::Value;
/// Forwards a method and positional values without owning domain behavior.
pub struct Ipc {
    target: String,
    function: String,
    args: Vec<Value>,
}
impl Ipc {
    pub fn new(target: String, function: String, args: Vec<Value>) -> Self {
        Self {
            target,
            function,
            args,
        }
    }
}
impl Command for Ipc {
    fn run(&self, client: &mut Client) -> Result<Value> {
        client.call(&self.target, &self.function, self.args.clone())
    }
}
