//! Shared wire objects; no transport or domain logic lives here.
use serde::{Deserialize, Serialize};
use serde_json::Value;

/// Protocol version understood by this build.
pub const VERSION: u32 = 1;
/// Maximum wire frame size, including its newline.
pub const MAX_FRAME: usize = 65_536;

/// A correlated method call; arguments are always positional.
#[derive(Debug, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Request {
    pub version: u32,
    pub id: u64,
    pub target: String,
    #[serde(rename = "fn")]
    pub function: String,
    #[serde(default)]
    pub args: Vec<Value>,
}
impl Request {
    pub fn new(
        id: u64,
        target: impl Into<String>,
        function: impl Into<String>,
        args: Vec<Value>,
    ) -> Self {
        Self {
            version: VERSION,
            id,
            target: target.into(),
            function: function.into(),
            args,
        }
    }
}

/// A stable machine-readable failure with a human-readable explanation.
#[derive(Debug, Serialize, Deserialize)]
pub struct WireError {
    pub code: String,
    pub message: String,
}

/// Exactly one success value or failure, preserving successful null values.
#[derive(Debug, Serialize, Deserialize)]
#[serde(untagged)]
pub enum Outcome {
    Success { result: Value },
    Failure { error: WireError },
}

/// A response correlated to one request.
#[derive(Debug, Serialize, Deserialize)]
pub struct Response {
    pub version: u32,
    pub id: u64,
    #[serde(flatten)]
    pub outcome: Outcome,
}
impl Response {
    pub fn success(id: u64, result: Value) -> Self {
        Self {
            version: VERSION,
            id,
            outcome: Outcome::Success { result },
        }
    }
    pub fn failure(id: u64, code: impl Into<String>, message: impl Into<String>) -> Self {
        Self {
            version: VERSION,
            id,
            outcome: Outcome::Failure {
                error: WireError {
                    code: code.into(),
                    message: message.into(),
                },
            },
        }
    }
}

/// A server-pushed change, sent only to subscribed clients.
#[derive(Debug, Serialize, Deserialize)]
pub struct Event {
    pub version: u32,
    pub event: String,
    pub data: Value,
}
impl Event {
    pub fn new(event: impl Into<String>, data: Value) -> Self {
        Self {
            version: VERSION,
            event: event.into(),
            data,
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn null_success_and_failure_are_distinct() {
        let encoded = serde_json::to_string(&Response::success(7, Value::Null)).unwrap();
        let decoded: Response = serde_json::from_str(&encoded).unwrap();
        assert!(matches!(
            decoded.outcome,
            Outcome::Success {
                result: Value::Null
            }
        ));
        let encoded = serde_json::to_string(&Response::failure(7, "bad", "bad input")).unwrap();
        assert!(matches!(
            serde_json::from_str::<Response>(&encoded).unwrap().outcome,
            Outcome::Failure { .. }
        ));
    }
    #[test]
    fn request_roundtrip_and_strict_fields() {
        let r = Request::new(42, "island", "get", vec![]);
        assert_eq!(
            serde_json::from_str::<Request>(&serde_json::to_string(&r).unwrap())
                .unwrap()
                .id,
            42
        );
        assert!(
            serde_json::from_str::<Request>(
                r#"{"version":1,"id":1,"target":"x","fn":"y","extra":1}"#
            )
            .is_err()
        );
    }
}
