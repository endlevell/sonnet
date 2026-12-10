use crate::Result;
use serde_json::Value;
use std::io::{self, Write};
/// Formats command results for humans or strict JSON consumers.
pub struct Printer {
    json: bool,
}
impl Printer {
    pub fn new(json: bool) -> Self {
        Self { json }
    }
    pub fn print(&self, value: &Value) -> Result<()> {
        let mut out = io::stdout().lock();
        if self.json {
            serde_json::to_writer(&mut out, value)?;
            writeln!(out)?;
        } else {
            match value {
                Value::Null => {}
                Value::String(s) => {
                    write!(out, "{s}")?;
                    if !s.ends_with('\n') {
                        writeln!(out)?;
                    }
                }
                _ => {
                    serde_json::to_writer_pretty(&mut out, value)?;
                    writeln!(out)?;
                }
            }
        }
        out.flush()?;
        Ok(())
    }
}
