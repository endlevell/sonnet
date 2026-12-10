use thiserror::Error;
/// Failures crossing daemon service boundaries.
#[derive(Debug, Error)]
pub enum Error {
    #[error("{0}")]
    InvalidArgs(String),
    #[error("unknown target: {0}")]
    UnknownTarget(String),
    #[error("unknown function: {0}")]
    UnknownFunction(String),
    #[error("{0}")]
    Config(String),
    #[error("{0}")]
    Lua(#[from] mlua::Error),
    #[error("{0}")]
    Io(#[from] std::io::Error),
    #[error("{0}")]
    Json(#[from] serde_json::Error),
}
impl Error {
    pub fn code(&self) -> &'static str {
        match self {
            Self::InvalidArgs(_) => "invalid_args",
            Self::UnknownTarget(_) => "unknown_target",
            Self::UnknownFunction(_) => "unknown_function",
            Self::Lua(_) => "lua_error",
            _ => "internal",
        }
    }
}
/// Common result for daemon-owned operations.
pub type Result<T> = std::result::Result<T, Error>;
