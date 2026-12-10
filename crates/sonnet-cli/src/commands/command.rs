use crate::{Result, client::Client};
use serde_json::Value;
/// Dispatch boundary for local commands and thin remote requests.
pub trait Command {
    fn run(&self, client: &mut Client) -> Result<Value>;
}
