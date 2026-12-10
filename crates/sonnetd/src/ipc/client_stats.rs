use crate::{Error, Result};
use std::cell::Cell;
/// Single-reactor connection accounting, including renderer handshakes.
#[derive(Default)]
pub struct ClientStats {
    clients: Cell<usize>,
    qml_clients: Cell<usize>,
    no_renderer: tokio::sync::Notify,
}
impl ClientStats {
    pub fn clients(&self) -> usize {
        self.clients.get()
    }
    pub fn qml_clients(&self) -> usize {
        self.qml_clients.get()
    }
    pub(crate) fn require_qml(&self) -> Result<()> {
        if self.qml_clients() == 0 {
            return Err(Error::InvalidArgs(
                "Sonnet's graphical shell is not connected".into(),
            ));
        }
        Ok(())
    }

    pub(crate) fn open(&self) {
        self.clients.set(self.clients.get() + 1);
    }
    pub(crate) fn close(&self) {
        self.clients.set(self.clients.get() - 1);
    }
    pub(crate) fn attach_qml(&self) {
        self.qml_clients.set(self.qml_clients.get() + 1);
    }
    pub(crate) fn detach_qml(&self) {
        self.qml_clients.set(self.qml_clients.get() - 1);
        if self.qml_clients.get() == 0 {
            self.no_renderer.notify_waiters();
        }
    }

    pub(crate) async fn renderer_disconnected(&self) {
        while self.qml_clients.get() != 0 {
            self.no_renderer.notified().await;
        }
    }
}
