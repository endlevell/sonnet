use super::Command;
use crate::{Result, client::Client};
use serde_json::Value;
/// Selects one of the daemon-owned theme operations.
pub struct Theme {
    reload: bool,
}
impl Theme {
    pub fn new(reload: bool) -> Self {
        Self { reload }
    }
}
impl Command for Theme {
    fn run(&self, client: &mut Client) -> Result<Value> {
        client.call("theme", if self.reload { "reload" } else { "get" }, vec![])
    }
}
