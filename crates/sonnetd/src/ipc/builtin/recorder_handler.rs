use crate::{
    Error, Result,
    core::{Recorder, RecorderCommand},
    ipc::{ClientStats, Handler, arity, handler::Reply},
};
use serde_json::Value;
use std::rc::Rc;

/// Routes recorder commands and keeps privileged process ownership in QuickShell.
pub(crate) struct RecorderHandler {
    recorder: Rc<Recorder>,
    clients: Rc<ClientStats>,
}

impl RecorderHandler {
    pub fn new(recorder: Rc<Recorder>, clients: Rc<ClientStats>) -> Self {
        Self { recorder, clients }
    }
}

impl Handler for RecorderHandler {
    fn call(&self, name: &str, args: &[Value]) -> Result<Value> {
        match name {
            "clock" => {
                arity(args, 0)?;
                return self.recorder.monotonic();
            }
            "track-kms" => {
                arity(args, 2)?;
                let pid = i32::try_from(owner(&args[1])?)
                    .map_err(|_| Error::InvalidArgs("Expected the capture PID".into()))?;
                self.recorder.track_kms(owner(&args[0])?, pid);
                return Ok(Value::Null);
            }
            _ => {}
        }
        let command = match name {
            "toggle" => RecorderCommand::Toggle,
            "show" => RecorderCommand::Show,
            "hide" => RecorderCommand::Hide,
            "start" => RecorderCommand::Start,
            "stop" => RecorderCommand::Stop,
            "pause" => RecorderCommand::Pause,
            "resume" => RecorderCommand::Resume,
            "settings" => RecorderCommand::Settings,
            "preview" => RecorderCommand::Preview,
            _ => return Err(Error::UnknownFunction(name.into())),
        };
        arity(args, 0)?;
        self.clients.require_qml()?;
        Ok(self.recorder.command(command))
    }

    fn deferred<'a>(&'a self, name: &'a str, args: &'a [Value]) -> Option<Reply<'a>> {
        match name {
            "finish" => Some(Box::pin(async {
                arity(args, 3)?;
                let success = args[1]
                    .as_bool()
                    .ok_or_else(|| Error::InvalidArgs("Expected a recording result".into()))?;
                let detail = args[2]
                    .as_str()
                    .ok_or_else(|| Error::InvalidArgs("Expected error details".into()))?;
                self.recorder
                    .finish(owner(&args[0])?, success, detail)
                    .await
            })),
            "capabilities" => Some(Box::pin(async {
                arity(args, 0)?;
                self.recorder.capabilities().await
            })),
            "recover" => Some(Box::pin(async {
                arity(args, 1)?;
                self.recorder.recover(owner(&args[0])?).await
            })),
            "prepare" => Some(Box::pin(async {
                arity(args, 3)?;
                let screen = args[1]
                    .as_str()
                    .ok_or_else(|| Error::InvalidArgs("Expected a display name".into()))?;
                self.recorder
                    .prepare(owner(&args[0])?, screen, args[2].as_str())
                    .await
            })),
            _ => None,
        }
    }

    fn functions(&self) -> Vec<String> {
        [
            "toggle",
            "show",
            "hide",
            "start",
            "stop",
            "pause",
            "resume",
            "settings",
            "preview",
            "capabilities",
        ]
        .map(String::from)
        .into()
    }
}

fn owner(value: &Value) -> Result<u32> {
    value
        .as_u64()
        .and_then(|pid| u32::try_from(pid).ok())
        .filter(|&pid| pid > 1)
        .ok_or_else(|| Error::InvalidArgs("Expected the recorder owner PID".into()))
}
