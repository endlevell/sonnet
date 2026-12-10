use super::LuaRuntime;
use crate::{Error, Result, core::DomainEvent};
use serde_json::Value;
use std::{cell::RefCell, fs::File, io::Read, path::PathBuf};
/// Runs client-provided source and reloads only the fixed startup script.
pub struct ScriptRunner {
    runtime: RefCell<LuaRuntime>,
    init: PathBuf,
}
impl ScriptRunner {
    pub fn new(runtime: LuaRuntime, init: PathBuf) -> Self {
        Self {
            runtime: RefCell::new(runtime),
            init,
        }
    }
    pub fn run(&self, source: &str, name: &str, args: &Value) -> Result<Value> {
        if source.len() > 48 * 1024 || name.len() > 1024 {
            return Err(Error::InvalidArgs(
                "script source must be <=48 KiB and name <=1024 bytes".into(),
            ));
        }
        self.runtime.borrow().run(source, name, args)
    }
    pub fn reload(&self) -> Result<Value> {
        let mut source = String::new();
        File::open(&self.init)?
            .take(48 * 1024 + 1)
            .read_to_string(&mut source)?;
        if source.len() > 48 * 1024 {
            return Err(Error::InvalidArgs("init.lua exceeds 48 KiB".into()));
        }
        self.runtime.borrow_mut().reset()?;
        self.run(&source, "@init.lua", &Value::Array(Vec::new()))
    }
    pub fn dispatch(&self, event: &DomainEvent) {
        self.runtime.borrow().dispatch(event);
    }
}
