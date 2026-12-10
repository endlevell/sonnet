use super::Command;
use crate::{Result, client::Client};
use serde_json::Value;
/// Reloads the fixed daemon startup script.
pub struct Reload;
impl Command for Reload {
    fn run(&self, client: &mut Client) -> Result<Value> {
        client.call("daemon", "reload", vec![])
    }
}
