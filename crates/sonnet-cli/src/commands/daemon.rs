use super::Command;
use crate::{Result, client::Client};
use serde_json::Value;
/// Hosts the same daemon library as the standalone sonnetd binary.
pub struct Daemon;
impl Command for Daemon {
    fn run(&self, _: &mut Client) -> Result<Value> {
        let runtime = tokio::runtime::Builder::new_current_thread()
            .enable_all()
            .build()?;
        runtime.block_on(tokio::task::LocalSet::new().run_until(async {
            sonnetd::Daemon::new(sonnetd::config::Paths::new()?)?
                .run()
                .await
        }))?;
        Ok(Value::Null)
    }
}
