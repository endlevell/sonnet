use super::Command;
use crate::{Result, client::Client};
use serde_json::Value;
use sonnetd::core::IslandState;
/// Forwards island state intent; the daemon validates transitions.
pub struct Island {
    state: IslandState,
}
impl Island {
    pub fn new(state: IslandState) -> Self {
        Self { state }
    }
}
impl Command for Island {
    fn run(&self, client: &mut Client) -> Result<Value> {
        client.call(
            "island",
            "set",
            vec![Value::String(self.state.as_str().into())],
        )
    }
}
