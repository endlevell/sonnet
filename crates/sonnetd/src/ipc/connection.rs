use super::{ClientStats, Router};
use crate::{
    Error, Result,
    core::{DomainEvent, EventBus},
    services::spectrum::Spectrum,
};
use serde_json::Value;
use sonnet_proto::{Event, MAX_FRAME, Request, Response, VERSION};
use std::{rc::Rc, time::Duration};
use tokio::{
    io::{AsyncBufReadExt, AsyncRead, AsyncReadExt, AsyncWrite, AsyncWriteExt, BufReader},
    sync::broadcast,
};
/// One bounded client with independent subscription filters and accounting.
pub struct Connection<R, W> {
    read: R,
    write: W,
    router: Rc<Router>,
    bus: Rc<EventBus>,
    stats: Rc<ClientStats>,
}
impl<R: AsyncRead + Unpin, W: AsyncWrite + Unpin> Connection<R, W> {
    pub fn new(
        read: R,
        write: W,
        router: Rc<Router>,
        bus: Rc<EventBus>,
        stats: Rc<ClientStats>,
    ) -> Self {
        Self {
            read,
            write,
            router,
            bus,
            stats,
        }
    }
    pub async fn run(self) -> Result<()> {
        let _lease = Lease::new(self.stats);
        let mut write = self.write;
        let mut reader = BufReader::new(self.read);
        let mut buffer = Vec::with_capacity(1024);
        let mut events = self.bus.subscribe();
        let mut filters: Vec<String> = Vec::new();
        loop {
            let mut bounded = (&mut reader).take((MAX_FRAME + 1 - buffer.len()) as u64);
            tokio::select! {
                read=bounded.read_until(b'\n',&mut buffer)=>{
                    if read?==0 {return Ok(());}
                    if buffer.len()>MAX_FRAME {return Err(Error::InvalidArgs("frame exceeds 64 KiB".into()));}
                    if buffer.last()!=Some(&b'\n') {continue;}
                    let response=match serde_json::from_slice::<Request>(&buffer) {
                        Err(e)=>Response::failure(0,"invalid_request",e.to_string()),
                        Ok(r) if r.version!=VERSION=>Response::failure(r.id,"unsupported_version",format!("expected version {VERSION}")),
                        Ok(r) if r.target == "visualizer" && r.function == "stream" && r.args.is_empty() => {
                            return Self::stream_visualizer(&mut reader, &mut write, r.id).await;
                        }
                        Ok(r)=>{
                            let result = if r.target == "daemon" && r.function == "subscribe" {
                                Self::subscribe(&r.args).and_then(|(new_filters, qml)| {
                                    filters = new_filters;
                                    _lease.qml(qml);
                                    events = self.bus.subscribe();
                                    self.router.call("daemon", "subscribe", &[])
                                })
                            } else if r.target == "picker" && matches!(r.function.as_str(), "ready" | "choose" | "cancel") && !_lease.qml.get() {
                                Err(Error::InvalidArgs("Picker decisions require the graphical shell connection".into()))
                            } else if r.target == "capture" && r.function == "save-area" && !_lease.qml.get() {
                                Err(Error::InvalidArgs("Direct area capture requires the graphical shell connection".into()))
                            } else {
                                let picker_wait = r.target == "picker" && r.function == "open";
                                let request = self.router.call_client(&r.target, &r.function, &r.args);
                                tokio::pin!(request);
                                // Keep requests ordered while continuing to deliver pushes.
                                loop {
                                    tokio::select! {
                                        biased;
                                        result = &mut request => break result,
                                        input = reader.fill_buf(), if picker_wait => {
                                            if input?.is_empty() { return Ok(()); }
                                            break Err(Error::InvalidArgs("The picker connection must wait for the choice".into()));
                                        }
                                        event = events.recv(), if !filters.is_empty() => {
                                            Self::push(&mut write, &filters, event).await?;
                                        }
                                    }
                                }
                            };
                            match result {
                                Ok(value) => Response::success(r.id, value),
                                Err(error) => Response::failure(r.id, error.code(), error.to_string()),
                            }
                        }
                    };
                    Self::write_response(&mut write, &response).await?;
                    buffer.clear();
                }
                event = events.recv(), if !filters.is_empty() => {
                    Self::push(&mut write, &filters, event).await?;
                }
            }
        }
    }

    async fn stream_visualizer(reader: &mut BufReader<R>, write: &mut W, id: u64) -> Result<()> {
        let Ok(mut spectrum) = Spectrum::open() else {
            return Self::write_response(
                write,
                &Response::failure(id, "unavailable", "Could not open the output audio monitor"),
            )
            .await;
        };
        Self::write_response(write, &Response::success(id, Value::Null)).await?;
        let mut previous = None;
        loop {
            let frame = tokio::select! {
                biased;
                input = reader.fill_buf() => { input?; return Ok(()); }
                levels = spectrum.next() => levels,
            };
            let Ok(levels) = frame else {
                let ended = Event::new("visualizer.unavailable", Value::Null);
                return Self::write_frame(write, serde_json::to_vec(&ended)?).await;
            };
            if previous != Some(levels) {
                previous = Some(levels);
                let event = Event::new("visualizer.levels", serde_json::to_value(levels)?);
                Self::write_frame(write, serde_json::to_vec(&event)?).await?;
            }
        }
    }

    async fn push(
        write: &mut W,
        filters: &[String],
        event: std::result::Result<Rc<DomainEvent>, broadcast::error::RecvError>,
    ) -> Result<()> {
        let event =
            event.map_err(|error| Error::Config(format!("subscriber must reconnect: {error}")))?;
        let wire = event.wire();
        if filters
            .iter()
            .any(|name| name == "*" || name == &wire.event)
        {
            Self::write_frame(write, serde_json::to_vec(&wire)?).await?;
        }
        Ok(())
    }

    async fn write_response(write: &mut W, response: &Response) -> Result<()> {
        let mut bytes = serde_json::to_vec(response)?;
        if bytes.len() >= MAX_FRAME {
            bytes = serde_json::to_vec(&Response::failure(
                response.id,
                "response_too_large",
                "daemon reply exceeds 64 KiB",
            ))?;
        }
        Self::write_frame(write, bytes).await
    }

    fn subscribe(args: &[Value]) -> Result<(Vec<String>, bool)> {
        if args.len() != 1 {
            return Err(Error::InvalidArgs(
                "subscribe expects [{events:[names],client?:qml}]".into(),
            ));
        }
        let options = args[0]
            .as_object()
            .ok_or_else(|| Error::InvalidArgs("subscribe options must be an object".into()))?;
        let names = options
            .get("events")
            .and_then(Value::as_array)
            .filter(|v| v.len() <= 64)
            .ok_or_else(|| {
                Error::InvalidArgs("events must be an array of at most 64 names".into())
            })?;
        let filters = names
            .iter()
            .map(|v| {
                v.as_str()
                    .filter(|s| !s.is_empty() && s.len() <= 128)
                    .map(str::to_owned)
                    .ok_or_else(|| {
                        Error::InvalidArgs("event names must be 1–128 characters".into())
                    })
            })
            .collect::<Result<Vec<_>>>()?;
        let qml = match options.get("client") {
            None => false,
            Some(Value::String(s)) => s == "qml",
            _ => return Err(Error::InvalidArgs("client must be a string".into())),
        };
        Ok((filters, qml))
    }
    async fn write_frame(write: &mut W, mut bytes: Vec<u8>) -> Result<()> {
        if bytes.len() >= MAX_FRAME {
            return Err(Error::InvalidArgs("event exceeds 64 KiB".into()));
        }
        bytes.push(b'\n');
        tokio::time::timeout(Duration::from_secs(5), write.write_all(&bytes))
            .await
            .map_err(|_| Error::Config("client write timed out".into()))??;
        Ok(())
    }
}
struct Lease {
    stats: Rc<ClientStats>,
    qml: std::cell::Cell<bool>,
}
impl Lease {
    fn new(stats: Rc<ClientStats>) -> Self {
        stats.open();
        Self {
            stats,
            qml: std::cell::Cell::new(false),
        }
    }
    fn qml(&self, new: bool) {
        let old = self.qml.replace(new);
        if new && !old {
            self.stats.attach_qml();
        } else if old && !new {
            self.stats.detach_qml();
        }
    }
}
impl Drop for Lease {
    fn drop(&mut self) {
        self.qml(false);
        self.stats.close();
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::{
        core::{IslandService, IslandState},
        ipc::{Handler, builtin::IslandHandler, handler::Reply},
    };
    use serde_json::json;
    use tokio::sync::Notify;

    #[derive(Default)]
    struct Pending {
        started: Notify,
        release: Notify,
    }

    impl Handler for Pending {
        fn call(&self, name: &str, _: &[Value]) -> Result<Value> {
            match name {
                "subscribe" => Ok(Value::Null),
                "large" => Ok(Value::String("a".repeat(MAX_FRAME))),
                _ => Err(Error::UnknownFunction(name.into())),
            }
        }

        fn deferred<'a>(&'a self, name: &'a str, _: &'a [Value]) -> Option<Reply<'a>> {
            (name == "pending").then(|| {
                Box::pin(async {
                    self.started.notify_one();
                    self.release.notified().await;
                    Ok(json!("done"))
                }) as Reply<'a>
            })
        }

        fn functions(&self) -> Vec<String> {
            ["subscribe", "pending", "large"].map(str::to_owned).into()
        }
    }

    async fn read<T: serde::de::DeserializeOwned>(
        reader: &mut BufReader<tokio::io::ReadHalf<tokio::io::DuplexStream>>,
    ) -> T {
        let mut frame = String::new();
        tokio::time::timeout(Duration::from_secs(1), reader.read_line(&mut frame))
            .await
            .unwrap()
            .unwrap();
        serde_json::from_str(&frame).unwrap()
    }

    #[tokio::test(flavor = "current_thread")]
    async fn pushes_continue_during_deferred_calls_and_large_responses_keep_connection() {
        tokio::task::LocalSet::new().run_until(async {
            let handler = Rc::new(Pending::default());
            let router = Rc::new(Router::new());
            let bus = Rc::new(EventBus::new());
            let island = Rc::new(IslandService::new(bus.clone()));
            router.register("daemon", handler.clone()).unwrap();
            router.register("island", Rc::new(IslandHandler::new(island.clone()))).unwrap();
            let (client, server) = tokio::io::duplex(131_072);
            let (rx, tx) = tokio::io::split(server);
            let connection = tokio::task::spawn_local(Connection::new(rx, tx, router, bus, Rc::default()).run());
            let (rx, mut tx) = tokio::io::split(client);
            let mut reader = BufReader::new(rx);

            for request in [
                Request::new(1, "daemon", "subscribe", vec![json!({"events":["island.changed"]})]),
                Request::new(2, "daemon", "pending", vec![]),
                Request::new(3, "daemon", "large", vec![]),
                Request::new(4, "island", "get", vec![]),
            ] {
                let mut bytes = serde_json::to_vec(&request).unwrap();
                bytes.push(b'\n');
                tx.write_all(&bytes).await.unwrap();
            }

            assert_eq!(read::<Response>(&mut reader).await.id, 1);
            handler.started.notified().await;
            island.set(IslandState::ControlCenter);
            assert_eq!(read::<sonnet_proto::Event>(&mut reader).await.data, "control-center");
            handler.release.notify_one();
            assert_eq!(read::<Response>(&mut reader).await.id, 2);
            let oversized = read::<Response>(&mut reader).await;
            assert_eq!(oversized.id, 3);
            assert!(matches!(oversized.outcome, sonnet_proto::Outcome::Failure { error } if error.code == "response_too_large"));
            assert_eq!(read::<Response>(&mut reader).await.id, 4);
            drop(reader);
            drop(tx);
            connection.await.unwrap().unwrap();
        }).await;
    }
}
