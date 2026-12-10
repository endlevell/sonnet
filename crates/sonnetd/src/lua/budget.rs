use mlua::{Function, HookTriggers, Lua, MultiValue, Value, VmState};
use std::{cell::Cell, rc::Rc};
/// Resets an instruction budget at each host entry into Lua.
#[derive(Clone)]
pub struct Budget {
    remaining: Rc<Cell<u32>>,
}
impl Budget {
    pub fn new(lua: &Lua) -> mlua::Result<Self> {
        let remaining = Rc::new(Cell::new(0u32));
        let counter = remaining.clone();
        lua.set_hook(
            HookTriggers::new().every_nth_instruction(1000),
            move |_, _| {
                let left = counter.get();
                if left < 1000 {
                    return Err(mlua::Error::runtime("Lua instruction budget exceeded"));
                }
                counter.set(left - 1000);
                Ok(VmState::Continue)
            },
        )?;
        Ok(Self { remaining })
    }
    pub fn call(&self, function: &Function, args: MultiValue) -> mlua::Result<Value> {
        self.remaining.set(1_000_000);
        function.call(args)
    }
}
