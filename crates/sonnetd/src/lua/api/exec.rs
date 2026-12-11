use crate::{
    config::SettingsStore,
    core::{DomainEvent, EventBus},
    lua::Tasks,
};
use mlua::{Lua, Table};
use std::{path::Path, process::Stdio, rc::Rc};
/// Spawns argv directly; child completion is event-driven and reload kills owned children.
pub struct ExecApi {
    tasks: Rc<Tasks>,
    bus: Rc<EventBus>,
    settings: Rc<SettingsStore>,
}
impl ExecApi {
    pub fn new(tasks: Rc<Tasks>, bus: Rc<EventBus>, settings: Rc<SettingsStore>) -> Self {
        Self {
            tasks,
            bus,
            settings,
        }
    }
    pub fn register(self, lua: &Lua, root: &Table) -> mlua::Result<()> {
        root.set(
            "exec",
            lua.create_function(move |_, (command, args): (String, Option<Vec<String>>)| {
                if !allowed(
                    &command,
                    self.settings.flag("lua.execRequireAllowlist", false),
                    &self.settings.strings("lua.execAllowlist"),
                ) {
                    eprintln!("sonnetd: Lua exec denied command={command}");
                    return Err(mlua::Error::runtime(
                        "executable is not present in lua.execAllowlist",
                    ));
                }
                let command_for_log = command.clone();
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
                eprintln!("sonnetd: Lua exec started command={command_for_log} pid={pid}");
                let bus = self.bus.clone();
                self.tasks.spawn(async move {
                    match child.wait().await {
                        Ok(status) => {
                            eprintln!(
                                "sonnetd: Lua exec exited command={command_for_log} pid={pid} code={:?}",
                                status.code()
                            );
                            bus.publish(DomainEvent::ExecExited {
                                pid,
                                code: status.code(),
                            })
                        }
                        Err(e) => {
                            eprintln!(
                                "sonnetd: Lua exec wait failed command={command_for_log} pid={pid}: {e}"
                            );
                            bus.publish(DomainEvent::LuaError(e.to_string()))
                        }
                    }
                })?;
                Ok(pid)
            })?,
        )
    }
}

fn allowed(command: &str, require_allowlist: bool, allowlist: &[String]) -> bool {
    if !require_allowlist {
        return true;
    }
    let basename = (!command.contains('/'))
        .then(|| {
            Path::new(command)
                .file_name()
                .and_then(|name| name.to_str())
        })
        .flatten();
    allowlist
        .iter()
        .any(|entry| entry == command || basename.is_some_and(|name| entry == name))
}

#[cfg(test)]
mod tests {
    use super::allowed;

    #[test]
    fn allowlist_matches_exact_path_or_executable_name() {
        let allowlist = vec!["notify-send".to_owned(), "/usr/bin/printf".to_owned()];
        assert!(allowed("notify-send", true, &allowlist));
        assert!(!allowed("/usr/bin/notify-send", true, &allowlist));
        assert!(allowed("/usr/bin/printf", true, &allowlist));
        assert!(!allowed("./notify-send", true, &allowlist));
        assert!(!allowed("/bin/sh", true, &allowlist));
        assert!(allowed("/bin/sh", false, &allowlist));
    }
}
