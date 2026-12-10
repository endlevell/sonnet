use crate::core::{CLOSED, Notifications};
use std::{collections::HashMap, future::pending, rc::Rc, time::Duration};
use tokio::{
    sync::{mpsc, oneshot},
    time::{sleep_until, timeout},
};
use zbus::{Connection, connection::Builder, fdo, zvariant::OwnedValue};

const NAME: &str = "org.freedesktop.Notifications";
const PATH: &str = "/org/freedesktop/Notifications";

struct NotificationBus {
    requests: mpsc::Sender<Request>,
}

enum Request {
    Notify {
        app: String,
        summary: String,
        body: String,
        replacement: u32,
        timeout: i32,
        transient: bool,
        reply: oneshot::Sender<u32>,
    },
    Close {
        id: u32,
        reply: oneshot::Sender<bool>,
    },
}

#[zbus::interface(name = "org.freedesktop.Notifications")]
impl NotificationBus {
    fn get_capabilities(&self) -> Vec<&'static str> {
        vec!["body"]
    }

    #[zbus(out_args("name", "vendor", "version", "spec_version"))]
    fn get_server_information(&self) -> (&'static str, &'static str, &'static str, &'static str) {
        ("Sonnet", "Sonnet", env!("CARGO_PKG_VERSION"), "1.2")
    }

    #[allow(clippy::too_many_arguments)]
    async fn notify(
        &self,
        app_name: String,
        replaces_id: u32,
        _app_icon: String,
        summary: String,
        body: String,
        _actions: Vec<String>,
        hints: HashMap<String, OwnedValue>,
        expire_timeout: i32,
    ) -> fdo::Result<u32> {
        let (reply, response) = oneshot::channel();
        self.requests
            .send(Request::Notify {
                app: app_name,
                summary,
                body,
                replacement: replaces_id,
                timeout: expire_timeout,
                transient: hints
                    .get("transient")
                    .and_then(|value| bool::try_from(value).ok())
                    .unwrap_or(false),
                reply,
            })
            .await
            .map_err(|_| unavailable())?;
        response.await.map_err(|_| unavailable())
    }

    async fn close_notification(&self, id: u32) -> fdo::Result<()> {
        let (reply, response) = oneshot::channel();
        self.requests
            .send(Request::Close { id, reply })
            .await
            .map_err(|_| unavailable())?;
        if response.await.map_err(|_| unavailable())? {
            Ok(())
        } else {
            Err(fdo::Error::InvalidArgs("Unknown notification ID".into()))
        }
    }

    #[zbus(signal)]
    async fn notification_closed(
        context: &zbus::object_server::SignalEmitter<'_>,
        id: u32,
        reason: u32,
    ) -> zbus::Result<()>;
}

fn unavailable() -> fdo::Error {
    fdo::Error::Failed("Sonnet notification service is shutting down".into())
}

async fn connect(requests: mpsc::Sender<Request>) -> zbus::Result<Connection> {
    let connection = Builder::session()?
        .serve_at(PATH, NotificationBus { requests })?
        .build()
        .await?;
    // Queue behind an existing provider. D-Bus transfers the well-known name when it exits.
    let flags = std::iter::empty::<fdo::RequestNameFlags>().collect();
    connection.request_name_with_flags(NAME, flags).await?;
    Ok(connection)
}

/// Bridges the standard D-Bus protocol to reactor-owned notifications and one expiry deadline.
pub(crate) async fn run_notification_bus(service: Rc<Notifications>) {
    let (sender, mut requests) = mpsc::channel(32);
    let bus = if std::env::var_os("DBUS_SESSION_BUS_ADDRESS").is_some() {
        match timeout(Duration::from_secs(2), connect(sender.clone())).await {
            Ok(Ok(bus)) => Some(bus),
            Ok(Err(error)) => {
                eprintln!("sonnetd: notification bus: {error}");
                None
            }
            Err(_) => {
                eprintln!("sonnetd: notification bus handshake timed out");
                None
            }
        }
    } else {
        None
    };
    // Keep the channel open for local notifications even without a session bus.
    let _sender = sender;
    loop {
        let deadline = service.deadline();
        tokio::select! {
            Some(request) = requests.recv() => match request {
                Request::Notify { app, summary, body, replacement, timeout, transient, reply } => {
                    let _ = reply.send(service.push(&app, &summary, &body, replacement, timeout, transient));
                }
                Request::Close { id, reply } => {
                    let _ = reply.send(service.close(id, CLOSED));
                }
            },
            _ = service.wake.notified() => {},
            _ = async {
                if let Some(deadline) = deadline { sleep_until(deadline).await }
                else { pending::<()>().await }
            } => service.expire(),
        }
        for (id, reason) in service.take_closed() {
            if let Some(bus) = &bus
                && let Err(error) = bus
                    .emit_signal(
                        None::<&str>,
                        PATH,
                        NAME,
                        "NotificationClosed",
                        &(id, reason),
                    )
                    .await
            {
                eprintln!("sonnetd: notification close signal: {error}");
            }
        }
    }
}
