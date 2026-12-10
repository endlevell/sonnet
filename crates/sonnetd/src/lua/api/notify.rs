use crate::{
    core::{DomainEvent, EventBus},
    lua::from_lua,
};
use mlua::{Lua, Table, Value};
use std::rc::Rc;
/// Emits the Lua event consumed by the notification service and scripts.
pub struct NotifyApi {
    bus: Rc<EventBus>,
}
impl NotifyApi {
    pub fn new(bus: Rc<EventBus>) -> Self {
        Self { bus }
    }
    pub fn register(self, lua: &Lua, root: &Table) -> mlua::Result<()> {
        root.set(
            "notify",
            lua.create_function(move |_, table: Table| {
                let value = from_lua(Value::Table(table), 0)?;
                if !value.is_object() {
                    return Err(mlua::Error::runtime("notify requires an object"));
                }
                self.bus.publish(DomainEvent::Notification(value));
                Ok(())
            })?,
        )
    }
}
