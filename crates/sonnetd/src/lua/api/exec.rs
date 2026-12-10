use crate::{
    core::{DomainEvent, EventBus},
    lua::Tasks,
};
use mlua::{Lua, Table};
use std::{process::Stdio, rc::Rc};
/// Spawns argv directly; child completion is event-driven and reload kills owned children.
pub struct ExecApi {
    tasks: Rc<Tasks>,
    bus: Rc<EventBus>,
}
impl ExecApi {
    pub fn new(tasks: Rc<Tasks>, bus: Rc<EventBus>) -> Self {
        Self { tasks, bus }
    }
    pub fn register(self, lua: &Lua, root: &Table) -> mlua::Result<()> {
        root.set(
            "exec",
            lua.create_function(move |_, (command, args): (String, Option<Vec<String>>)| {
                let mut child = tokio::process::Command::new(command)
                    .args(args.unwrap_or_default())
                    .stdin(Stdio::null())
                    .stdout(Stdio::null())
                    .stderr(Stdio::null())
                    .kill_on_drop(true)
                    .spawn()
                    .map_err(mlua::Error::external)?;
                let pid = child
                    .id()
                    .ok_or_else(|| mlua::Error::runtime("child has no process id"))?;
                let bus = self.bus.clone();
                self.tasks.spawn(async move {
                    match child.wait().await {
                        Ok(status) => bus.publish(DomainEvent::ExecExited {
                            pid,
                            code: status.code(),
                        }),
                        Err(e) => bus.publish(DomainEvent::LuaError(e.to_string())),
                    }
                })?;
                Ok(pid)
            })?,
        )
    }
}
