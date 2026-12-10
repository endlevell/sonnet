use crate::{
    Error, Result,
    ipc::{Handler, Router},
    lua::{Budget, from_lua, to_lua},
};
use mlua::{Function, Lua, MultiValue, Table};
use serde_json::Value;
use std::rc::{Rc, Weak};
/// Registers Lua tables behind the same boundary used by built-in targets.
pub struct IpcApi {
    router: Weak<Router>,
    budget: Budget,
}
impl IpcApi {
    pub fn new(router: Weak<Router>, budget: Budget) -> Self {
        Self { router, budget }
    }
    pub fn register(self, lua: &Lua, root: &Table) -> mlua::Result<()> {
        let table = lua.create_table()?;
        table.set(
            "register",
            lua.create_function(move |lua, (name, methods): (String, Table)| {
                let functions = methods
                    .clone()
                    .pairs::<String, Function>()
                    .map(|r| r.map(|(name, _)| name))
                    .collect::<mlua::Result<Vec<_>>>()?;
                if functions.is_empty() || functions.len() > 64 {
                    return Err(mlua::Error::runtime("IPC tables need 1–64 functions"));
                }
                let handler = LuaHandler {
                    lua: lua.clone(),
                    methods,
                    functions,
                    budget: self.budget.clone(),
                };
                self.router
                    .upgrade()
                    .ok_or_else(|| mlua::Error::runtime("router stopped"))?
                    .register(&name, Rc::new(handler))
                    .map_err(mlua::Error::external)
            })?,
        )?;
        root.set("ipc", table)
    }
}
struct LuaHandler {
    lua: Lua,
    methods: Table,
    functions: Vec<String>,
    budget: Budget,
}
impl Handler for LuaHandler {
    fn call(&self, name: &str, args: &[Value]) -> Result<Value> {
        if !self.functions.iter().any(|s| s == name) {
            return Err(Error::UnknownFunction(name.into()));
        }
        let function: Function = self.methods.get(name)?;
        let mut values = MultiValue::with_capacity(args.len());
        for arg in args {
            values.push_back(to_lua(&self.lua, arg)?);
        }
        Ok(from_lua(self.budget.call(&function, values)?, 0)?)
    }
    fn functions(&self) -> Vec<String> {
        self.functions.clone()
    }
    fn origin(&self) -> &'static str {
        "lua"
    }
}
