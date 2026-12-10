use std::{
    cell::{Cell, RefCell},
    collections::BTreeMap,
    future::Future,
    rc::Rc,
};
use tokio::task::JoinHandle;
/// Owns script-created tasks so reload cancels timers and reaps children.
#[derive(Default)]
pub struct Tasks {
    next: Cell<u64>,
    handles: RefCell<BTreeMap<u64, JoinHandle<()>>>,
}
impl Tasks {
    pub fn spawn(self: &Rc<Self>, future: impl Future<Output = ()> + 'static) -> mlua::Result<u64> {
        if self.handles.borrow().len() >= 128 {
            return Err(mlua::Error::runtime("at most 128 Lua tasks may be active"));
        }
        let id = self
            .next
            .get()
            .checked_add(1)
            .ok_or_else(|| mlua::Error::runtime("task ids exhausted"))?;
        self.next.set(id);
        let weak = Rc::downgrade(self);
        let handle = tokio::task::spawn_local(async move {
            future.await;
            if let Some(tasks) = weak.upgrade() {
                tasks.handles.borrow_mut().remove(&id);
            }
        });
        self.handles.borrow_mut().insert(id, handle);
        Ok(id)
    }
    pub fn cancel_all(&self) {
        for (_, task) in std::mem::take(&mut *self.handles.borrow_mut()) {
            task.abort();
        }
    }
}
impl Drop for Tasks {
    fn drop(&mut self) {
        self.cancel_all();
    }
}
