use crate::{
    core::{DomainEvent, EventBus},
    lua::{Budget, Tasks},
};
use mlua::{Function, Lua, MultiValue, Table};
use std::{rc::Rc, time::Duration};
/// Registers explicitly requested one-shot and repeating callbacks.
pub struct TimerApi {
    tasks: Rc<Tasks>,
    budget: Budget,
    bus: Rc<EventBus>,
}
impl TimerApi {
    pub fn new(tasks: Rc<Tasks>, budget: Budget, bus: Rc<EventBus>) -> Self {
        Self { tasks, budget, bus }
    }
    pub fn register(self, lua: &Lua, root: &Table) -> mlua::Result<()> {
        for (name, repeat) in [("timer", false), ("interval", true)] {
            let tasks = self.tasks.clone();
            let budget = self.budget.clone();
            let bus = self.bus.clone();
            root.set(
                name,
                lua.create_function(move |_, (ms, callback): (u64, Function)| {
                    if !(1..=86_400_000).contains(&ms) {
                        return Err(mlua::Error::runtime("timer delay must be 1–86400000 ms"));
                    }
                    let budget = budget.clone();
                    let bus = bus.clone();
                    tasks.spawn(async move {
                        loop {
                            tokio::time::sleep(Duration::from_millis(ms)).await;
                            if let Err(e) = budget.call(&callback, MultiValue::new()) {
                                bus.publish(DomainEvent::LuaError(e.to_string()));
                                break;
                            }
                            if !repeat {
                                break;
                            }
                        }
                    })
                })?,
            )?;
        }
        Ok(())
    }
}
