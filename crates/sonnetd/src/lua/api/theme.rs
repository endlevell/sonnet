use crate::{core::ThemeService, lua::to_lua};
use mlua::{Lua, Table};
use std::rc::Rc;
/// Registers semantic palette reads without exposing filesystem details.
pub struct ThemeApi {
    service: Rc<ThemeService>,
}
impl ThemeApi {
    pub fn new(service: Rc<ThemeService>) -> Self {
        Self { service }
    }
    pub fn register(self, lua: &Lua, root: &Table) -> mlua::Result<()> {
        let table = lua.create_table()?;
        table.set(
            "get",
            lua.create_function(move |lua, ()| to_lua(lua, &self.service.get()))?,
        )?;
        root.set("theme", table)
    }
}
