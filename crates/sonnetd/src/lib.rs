//! Event-driven Sonnet daemon, designed for a current-thread Tokio LocalSet.
pub mod config;
pub mod core;
mod daemon;
mod error;
pub mod ipc;
pub mod lua;
pub mod watch;
pub use daemon::Daemon;
pub use error::{Error, Result};
pub mod services;
