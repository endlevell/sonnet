use crate::core::IslandService;
use mlua::{Lua, Table};
use std::rc::Rc;
/// Registers the island intent/state namespace.
pub struct IslandApi {
    service: Rc<IslandService>,
}
impl IslandApi {
    pub fn new(service: Rc<IslandService>) -> Self {
        Self { service }
    }
    pub fn register(self, lua: &Lua, root: &Table) -> mlua::Result<()> {
        let table = lua.create_table()?;
        let service = self.service.clone();
        table.set(
            "get",
            lua.create_function(move |_, ()| Ok(service.get().as_str()))?,
        )?;
        table.set(
            "set",
            lua.create_function(move |_, state: String| {
                self.service
                    .set(state.parse().map_err(mlua::Error::external)?);
                Ok(())
            })?,
        )?;
        root.set("island", table)
    }
}
