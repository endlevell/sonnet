use mlua::{Lua, Table};
/// Registers explicit log levels without filesystem or process access.
pub struct LogApi;
impl LogApi {
    pub fn register(lua: &Lua, root: &Table) -> mlua::Result<()> {
        let table = lua.create_table()?;
        for level in ["info", "warn", "error"] {
            table.set(
                level,
                lua.create_function(move |_, message: String| {
                    eprintln!("sonnet lua [{level}]: {message}");
                    Ok(())
                })?,
            )?;
        }
        root.set("log", table)
    }
}
