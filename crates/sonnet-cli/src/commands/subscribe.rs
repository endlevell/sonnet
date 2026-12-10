use crate::{Result, client::Client, output::Printer};
use serde_json::json;
use std::io;

/// Streams the initial daemon snapshot followed by matching events.
pub struct Subscribe(Vec<String>);

impl Subscribe {
    pub fn new(mut events: Vec<String>) -> Result<Self> {
        if events
            .iter()
            .any(|name| name.is_empty() || name.len() > 128)
            || events.len() > 64
        {
            return Err(io::Error::new(
                io::ErrorKind::InvalidInput,
                "subscribe accepts up to 64 event names of 1–128 bytes",
            )
            .into());
        }
        if events.is_empty() {
            events.push("*".into());
        }
        Ok(Self(events))
    }

    pub fn run(&self, client: &mut Client, printer: &Printer) -> Result<()> {
        let (mut stream, snapshot) = client.subscribe(&self.0)?;
        let output: Result<()> = (|| {
            printer.print(&json!({"snapshot": snapshot}))?;
            loop {
                printer.print(&serde_json::to_value(stream.next_event()?)?)?;
            }
        })();
        match output {
            Err(error)
                if error
                    .downcast_ref::<io::Error>()
                    .is_some_and(|e| e.kind() == io::ErrorKind::BrokenPipe)
                    || error
                        .downcast_ref::<serde_json::Error>()
                        .is_some_and(|e| e.io_error_kind() == Some(io::ErrorKind::BrokenPipe)) =>
            {
                Ok(())
            }
            result => result,
        }
    }
}
