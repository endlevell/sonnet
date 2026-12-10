use crate::{
    Error, Result,
    core::{DomainEvent, EventBus},
    ipc::{ClientStats, Handler, arity},
};
use serde_json::{Value, json};
use std::rc::Rc;

/// Requests the graphical locker without exposing any authentication methods over IPC.
pub struct LockHandler {
    bus: Rc<EventBus>,
    clients: Rc<ClientStats>,
}

impl LockHandler {
    pub fn new(bus: Rc<EventBus>, clients: Rc<ClientStats>) -> Self {
        Self { bus, clients }
    }
}

impl Handler for LockHandler {
    fn call(&self, name: &str, args: &[Value]) -> Result<Value> {
        let event = match name {
            "start" => DomainEvent::LockRequested,
            "preview" => DomainEvent::LockPreviewRequested,
            "preview-test" => DomainEvent::LockPreviewTestRequested,
            _ => return Err(Error::UnknownFunction(name.into())),
        };
        arity(args, 0)?;
        self.clients.require_qml()?;
        self.bus.publish(event);
        Ok(json!({"requested": true}))
    }

    fn functions(&self) -> Vec<String> {
        ["start", "preview", "preview-test"]
            .map(String::from)
            .into()
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn lock_ipc_only_requests_presentation_with_a_connected_renderer() {
        let bus = Rc::new(EventBus::new());
        let clients = Rc::new(ClientStats::default());
        let handler = LockHandler::new(bus.clone(), clients.clone());
        let mut events = bus.subscribe();

        assert!(handler.call("start", &[]).is_err());
        assert!(events.try_recv().is_err());
        clients.attach_qml();
        assert!(handler.call("start", &[json!("unexpected")]).is_err());
        assert!(matches!(
            handler.call("unlock", &[]),
            Err(Error::UnknownFunction(_))
        ));
        assert!(events.try_recv().is_err());

        handler.call("preview", &[]).unwrap();
        assert!(matches!(
            *events.try_recv().unwrap(),
            DomainEvent::LockPreviewRequested
        ));
        handler.call("preview-test", &[]).unwrap();
        assert!(matches!(
            *events.try_recv().unwrap(),
            DomainEvent::LockPreviewTestRequested
        ));
        handler.call("start", &[]).unwrap();
        assert!(matches!(
            *events.try_recv().unwrap(),
            DomainEvent::LockRequested
        ));
    }
}
