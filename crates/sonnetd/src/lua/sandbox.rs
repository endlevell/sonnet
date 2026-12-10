use mlua::{Lua, LuaOptions, StdLib, Value};
/// Builds an explicit whitelist instead of trying to blacklist process and filesystem APIs.
pub struct Sandbox;
impl Sandbox {
    pub fn create() -> mlua::Result<Lua> {
        let lua = Lua::new_with(
            StdLib::TABLE | StdLib::STRING | StdLib::MATH | StdLib::UTF8,
            LuaOptions::default(),
        )?;
        lua.set_memory_limit(8 * 1024 * 1024)?;
        let allowed = [
            "_G",
            "_VERSION",
            "assert",
            "error",
            "ipairs",
            "next",
            "pairs",
            "select",
            "tonumber",
            "tostring",
            "type",
            "rawequal",
            "rawget",
            "rawlen",
            "rawset",
            "setmetatable",
            "getmetatable",
            "table",
            "string",
            "math",
            "utf8",
        ];
        let globals = lua.globals();
        let keys = globals
            .clone()
            .pairs::<String, Value>()
            .map(|r| r.map(|(k, _)| k))
            .collect::<mlua::Result<Vec<_>>>()?;
        for key in keys {
            if !allowed.contains(&key.as_str()) {
                globals.set(key, Value::Nil)?;
            }
        }
        // Protected calls and coroutines could swallow instruction-limit errors indefinitely.
        Ok(lua)
    }
}
