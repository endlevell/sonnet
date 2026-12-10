use crate::Result;
use serde_json::{Value, json};
use sonnet_proto::{Event, MAX_FRAME, Outcome, Request, Response, VERSION};
use std::{
    io::{self, BufRead, BufReader, Read, Write},
    os::unix::net::UnixStream,
    path::PathBuf,
    time::{Duration, Instant},
};
// A capability request can run two bounded five-second probes.
const REPLY_TIMEOUT: Duration = Duration::from_secs(12);

/// A lazy thin client with bounded replies and friendly transport errors.
pub struct Client {
    socket: Option<PathBuf>,
    next: u64,
}
impl Client {
    pub fn new(socket: Option<PathBuf>) -> Self {
        Self { socket, next: 0 }
    }
    pub fn call(&mut self, target: &str, function: &str, args: Vec<Value>) -> Result<Value> {
        self.call_timeout(target, function, args, REPLY_TIMEOUT)
    }

    pub fn call_timeout(
        &mut self,
        target: &str,
        function: &str,
        args: Vec<Value>,
        timeout: Duration,
    ) -> Result<Value> {
        self.request(target, function, args, timeout)
            .map(|(_, value)| value)
    }

    pub fn subscribe(&mut self, events: &[String]) -> Result<(Subscription, Value)> {
        let (reader, snapshot) = self.request(
            "daemon",
            "subscribe",
            vec![json!({"events": events})],
            REPLY_TIMEOUT,
        )?;
        reader.get_ref().set_read_timeout(None)?;
        Ok((
            Subscription {
                reader,
                buffer: Vec::new(),
            },
            snapshot,
        ))
    }

    fn request(
        &mut self,
        target: &str,
        function: &str,
        args: Vec<Value>,
        timeout: Duration,
    ) -> Result<(BufReader<UnixStream>, Value)> {
        let path = self.socket.as_ref().ok_or(
            "XDG_RUNTIME_DIR must be an absolute path; run Sonnet in your desktop session",
        )?;
        let mut stream = UnixStream::connect(path).map_err(|e| {
            format!(
                "cannot connect to {}: {e}; start `sonnet daemon`",
                path.display()
            )
        })?;
        stream.set_read_timeout(Some(timeout))?;
        stream.set_write_timeout(Some(timeout.min(Duration::from_secs(5))))?;
        self.send(&mut stream, target, function, args)?;
        let mut reader = BufReader::new(stream);
        let mut buffer = Vec::new();
        let frame = read_frame(&mut reader, &mut buffer)?.ok_or("daemon closed before replying")?;
        let value = self.response(frame)?;
        Ok((reader, value))
    }

    fn send(
        &mut self,
        stream: &mut UnixStream,
        target: &str,
        function: &str,
        args: Vec<Value>,
    ) -> Result<()> {
        self.next = self.next.checked_add(1).ok_or("request ids exhausted")?;
        let request = Request::new(self.next, target, function, args);
        let mut bytes = serde_json::to_vec(&request)?;
        bytes.push(b'\n');
        if bytes.len() > MAX_FRAME {
            return Err("request exceeds 64 KiB".into());
        }
        stream
            .write_all(&bytes)
            .map_err(|error| transport("send request", error))?;
        Ok(())
    }

    fn response(&self, frame: &[u8]) -> Result<Value> {
        let response: Response = serde_json::from_slice(frame)?;
        if response.version != VERSION || response.id != self.next {
            return Err("daemon returned a mismatched response id or protocol version".into());
        }
        match response.outcome {
            Outcome::Success { result } => Ok(result),
            Outcome::Failure { error } => Err(format!("{}: {}", error.code, error.message).into()),
        }
    }

    pub fn pick(&mut self, token: &str, args: Vec<Value>) -> Result<Option<String>> {
        let timeout = Duration::from_secs(1);
        let deadline = Instant::now() + timeout;
        let (mut reader, _) = self.request(
            "daemon",
            "subscribe",
            vec![json!({"events":["picker.ready"]})],
            timeout,
        )?;
        self.send(reader.get_mut(), "picker", "open", args)?;
        let mut ready = false;
        let mut buffer = Vec::new();
        loop {
            let remaining = deadline.saturating_duration_since(Instant::now());
            if !ready && remaining.is_zero() {
                return Err("the shell did not open the picker in time".into());
            }
            reader
                .get_ref()
                .set_read_timeout((!ready).then_some(remaining))?;
            let frame = read_frame(&mut reader, &mut buffer)?
                .ok_or("daemon closed before a picker choice")?;
            if let Ok(event) = serde_json::from_slice::<Event>(frame) {
                if event.version == VERSION
                    && event.event == "picker.ready"
                    && event.data.as_str() == Some(token)
                {
                    ready = true;
                }
                continue;
            }
            return match self.response(frame)? {
                Value::Null => Ok(None),
                Value::String(line)
                    if ready
                        && line.starts_with("[SELECTION]")
                        && !line.chars().any(char::is_control) =>
                {
                    Ok(Some(line))
                }
                _ => Err("invalid picker response".into()),
            };
        }
    }
}

/// An acknowledged subscription with no idle read deadline.
pub struct Subscription {
    reader: BufReader<UnixStream>,
    buffer: Vec<u8>,
}

impl Subscription {
    pub fn next_event(&mut self) -> Result<Event> {
        let frame = read_frame(&mut self.reader, &mut self.buffer)?
            .ok_or("daemon disconnected from the subscription")?;
        let event: Event = serde_json::from_slice(frame)?;
        if event.version != VERSION {
            return Err("daemon sent an unsupported event protocol version".into());
        }
        Ok(event)
    }
}

fn read_frame<'a>(reader: &mut impl BufRead, buffer: &'a mut Vec<u8>) -> Result<Option<&'a [u8]>> {
    buffer.clear();
    let len = reader
        .take((MAX_FRAME + 1) as u64)
        .read_until(b'\n', buffer)
        .map_err(|error| transport("read from daemon", error))?;
    if len == 0 {
        return Ok(None);
    }
    if len > MAX_FRAME || buffer.last() != Some(&b'\n') {
        return Err("daemon returned an incomplete or oversized frame".into());
    }
    Ok(Some(buffer))
}

fn transport(action: &str, error: io::Error) -> String {
    match error.kind() {
        io::ErrorKind::WouldBlock | io::ErrorKind::TimedOut => format!("{action}: timed out"),
        _ => format!("{action}: {error}"),
    }
}
