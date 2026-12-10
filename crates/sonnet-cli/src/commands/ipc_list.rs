use super::Command;
use crate::{Result, client::Client};
use serde_json::Value;
/// Lists both built-in and dynamically registered Lua targets.
pub struct IpcList;
impl Command for IpcList {
    fn run(&self, client: &mut Client) -> Result<Value> {
        client.call("daemon", "list", vec![])
    }
}
