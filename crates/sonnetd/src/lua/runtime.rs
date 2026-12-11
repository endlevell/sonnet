use super::{Budget, Sandbox, Tasks, api::*, from_lua, to_lua};
use crate::{
    Result,
    config::SettingsStore,
    core::{DomainEvent, EventBus, IslandService, ThemeService},
    ipc::Router,
};
use mlua::{Function, Lua, MultiValue};
use serde_json::Value;
use std::{
    cell::RefCell,
    collections::BTreeMap,
    rc::{Rc, Weak},
};
/// Owns one sandbox and every script-owned callback/task in it.
pub struct LuaRuntime {
    lua: Lua,
    budget: Budget,
    listeners: Rc<RefCell<BTreeMap<String, Vec<Function>>>>,
    tasks: Rc<Tasks>,
    island: Rc<IslandService>,
    theme: Rc<ThemeService>,
    bus: Rc<EventBus>,
    router: Weak<Router>,
    settings: Rc<SettingsStore>,
}
impl LuaRuntime {
    pub fn new(
        island: Rc<IslandService>,
        theme: Rc<ThemeService>,
        bus: Rc<EventBus>,
        router: Weak<Router>,
        settings: Rc<SettingsStore>,
    ) -> Result<Self> {
        let lua = Sandbox::create()?;
        let budget = Budget::new(&lua)?;
        let tasks = Rc::new(Tasks::default());
        let root = lua.create_table()?;
        let listeners = Rc::new(RefCell::new(BTreeMap::<String, Vec<Function>>::new()));
        let callbacks = listeners.clone();
        root.set(
            "on",
            lua.create_function(move |_, (event, function): (String, Function)| {
                let mut callbacks = callbacks.borrow_mut();
                if event.is_empty()
                    || event.len() > 128
                    || callbacks.values().map(Vec::len).sum::<usize>() >= 128
                {
                    return Err(mlua::Error::runtime(
                        "invalid event name or listener limit exceeded",
                    ));
                }
                callbacks.entry(event).or_default().push(function);
                Ok(())
            })?,
        )?;
        root.set("null", mlua::Value::NULL)?;
        IslandApi::new(island.clone()).register(&lua, &root)?;
        ThemeApi::new(theme.clone()).register(&lua, &root)?;
        IpcApi::new(router.clone(), budget.clone()).register(&lua, &root)?;
        ExecApi::new(tasks.clone(), bus.clone(), settings.clone()).register(&lua, &root)?;
        TimerApi::new(tasks.clone(), budget.clone(), bus.clone()).register(&lua, &root)?;
        LogApi::register(&lua, &root)?;
        NotifyApi::new(bus.clone()).register(&lua, &root)?;
        lua.globals().set("sonnet", root)?;
        Ok(Self {
            lua,
            budget,
            listeners,
            tasks,
            island,
            theme,
            bus,
            router,
            settings,
        })
    }
    pub fn run(&self, source: &str, name: &str, args: &Value) -> Result<Value> {
        let function = self.lua.load(source).set_name(name).into_function()?;
        let mut values = MultiValue::new();
        values.push_back(to_lua(&self.lua, args)?);
        Ok(from_lua(self.budget.call(&function, values)?, 0)?)
    }
    pub fn dispatch(&self, event: &DomainEvent) {
        let wire = event.wire();
        let functions = self
            .listeners
            .borrow()
            .get(&wire.event)
            .cloned()
            .unwrap_or_default();
        for function in functions {
            let result = to_lua(&self.lua, &wire.data).and_then(|value| {
                self.budget
                    .call(&function, MultiValue::from_vec(vec![value]))
            });
            if let Err(e) = result {
                eprintln!("sonnetd: Lua event callback: {e}");
                if wire.event != "lua.error" {
                    self.bus.publish(DomainEvent::LuaError(e.to_string()));
                }
            }
        }
    }
    pub fn reset(&mut self) -> Result<()> {
        let next = Self::new(
            self.island.clone(),
            self.theme.clone(),
            self.bus.clone(),
            self.router.clone(),
            self.settings.clone(),
        )?;
        self.tasks.cancel_all();
        if let Some(router) = self.router.upgrade() {
            router.clear_lua();
        }
        *self = next;
        Ok(())
    }
}
impl Drop for LuaRuntime {
    fn drop(&mut self) {
        self.tasks.cancel_all();
    }
}
