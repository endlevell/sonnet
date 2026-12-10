use super::Command;
use crate::{Result, client::Client};
use serde_json::Value;
/// Reports daemon version and active renderer connections.
pub struct Status;
impl Command for Status {
    fn run(&self, client: &mut Client) -> Result<Value> {
        client.call("daemon", "status", vec![])
    }
}
