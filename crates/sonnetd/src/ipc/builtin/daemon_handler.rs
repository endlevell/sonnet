use crate::{
    Error, Result,
    core::{IslandService, MotionService, ThemeService},
    ipc::{ClientStats, Handler, Router, arity},
    lua::ScriptRunner,
};
use serde_json::{Value, json};
use std::rc::{Rc, Weak};
/// Exposes lifecycle, introspection, and subscription snapshots.
pub struct DaemonHandler {
    router: Weak<Router>,
    stats: Rc<ClientStats>,
    island: Rc<IslandService>,
    theme: Rc<ThemeService>,
    motion: Rc<MotionService>,
    scripts: Rc<ScriptRunner>,
}
impl DaemonHandler {
    pub fn new(
        router: Weak<Router>,
        stats: Rc<ClientStats>,
        island: Rc<IslandService>,
        theme: Rc<ThemeService>,
        motion: Rc<MotionService>,
        scripts: Rc<ScriptRunner>,
    ) -> Self {
        Self {
            router,
            stats,
            island,
            theme,
            motion,
            scripts,
        }
    }
}
impl Handler for DaemonHandler {
    fn call(&self, name: &str, args: &[Value]) -> Result<Value> {
        if name != "run" {
            arity(args, 0)?;
        }
        match name {
            "status" => Ok(
                json!({"version":env!("CARGO_PKG_VERSION"),"protocol":sonnet_proto::VERSION,"clients":self.stats.clients(),"qml_clients":self.stats.qml_clients()}),
            ),
            "list" => Ok(self
                .router
                .upgrade()
                .ok_or_else(|| Error::Config("router stopped".into()))?
                .list()),
            "subscribe" => Ok(
                json!({"island":self.island.get(),"theme":self.theme.get(),"glance":self.island.glance(),"motion":self.motion.get(),"settings":self.motion.settings()}),
            ),
            "reload" => self.scripts.reload(),
            "run" => {
                arity(args, 3)?;
                let source = args[0]
                    .as_str()
                    .ok_or_else(|| Error::InvalidArgs("source must be a string".into()))?;
                let name = args[1]
                    .as_str()
                    .ok_or_else(|| Error::InvalidArgs("name must be a string".into()))?;
                if !args[2].is_array() {
                    return Err(Error::InvalidArgs("script args must be an array".into()));
                }
                self.scripts.run(source, name, &args[2])
            }
            _ => Err(Error::UnknownFunction(name.into())),
        }
    }
    fn functions(&self) -> Vec<String> {
        ["status", "list", "subscribe", "run", "reload"]
            .map(String::from)
            .into()
    }
}
