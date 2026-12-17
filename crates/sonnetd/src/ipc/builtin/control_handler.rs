use crate::{
    Error, Result,
    core::{ControlAction, ControlCenter},
    ipc::{Handler, arity, handler::Reply},
    services::{
        Backlight,
        desktop_controls::POWER_PROFILES,
        mixer,
        radio::{RadioAction, RadioKind, valid_radio_id},
    },
};
use serde_json::Value;
use std::rc::Rc;
use tokio::sync::Semaphore;

/// Translates validated control-center IPC requests into desktop intents.
pub struct ControlHandler {
    service: Rc<ControlCenter>,
    backlight: Rc<Backlight>,
    mixer_writes: Semaphore,
}

impl ControlHandler {
    pub(crate) fn new(service: Rc<ControlCenter>, backlight: Rc<Backlight>) -> Self {
        Self {
            service,
            backlight,
            mixer_writes: Semaphore::new(1),
        }
    }
}

impl Handler for ControlHandler {
    fn call(&self, name: &str, args: &[Value]) -> Result<Value> {
        match name {
            "get" => arity(args, 0)?,
            "toggle" => {
                arity(args, 0)?;
                self.service.toggle();
            }
            "refresh" => {
                arity(args, 0)?;
                self.service.update(None)?;
            }
            "set" => {
                arity(args, 2)?;
                if args[0].as_str() == Some("focus") {
                    self.service.set_focus(boolean(&args[1])?)?;
                } else {
                    self.service.update(Some(setting(&args[0], &args[1])?))?;
                }
            }
            "radio" => match args {
                [kind] if kind == "wifi" => {
                    self.service.radio(RadioAction::Open(RadioKind::Wifi))?
                }
                [kind] if kind == "bluetooth" => self
                    .service
                    .radio(RadioAction::Open(RadioKind::Bluetooth))?,
                [action] if action == "close" => self.service.close_radio(),
                [action] if action == "scan" => self.service.radio(RadioAction::Scan)?,
                [action, id] if action == "forget" => {
                    self.service.radio(RadioAction::Forget(radio_id(id)?))?
                }
                [action, id] if action == "disconnect" => {
                    self.service.radio(RadioAction::Disconnect(radio_id(id)?))?
                }
                [action, id] if action == "connect" => {
                    self.service.radio(RadioAction::Connect {
                        id: radio_id(id)?,
                        password: None,
                    })?
                }
                [action, id, password] if action == "connect" => {
                    let password = password
                        .as_str()
                        .filter(|text| {
                            !text.is_empty()
                                && text.len() <= 128
                                && !text.chars().any(char::is_control)
                        })
                        .ok_or_else(|| {
                            Error::InvalidArgs("The Wi-Fi password is invalid".into())
                        })?;
                    self.service.radio(RadioAction::Connect {
                        id: radio_id(id)?,
                        password: Some(password.into()),
                    })?;
                }
                _ => {
                    return Err(Error::InvalidArgs(
                        "Expected a Wi-Fi or Bluetooth action".into(),
                    ));
                }
            },
            "dismiss" => {
                arity(args, 1)?;
                let id = args[0]
                    .as_u64()
                    .and_then(|id| u32::try_from(id).ok())
                    .filter(|id| {
                        self.service
                            .get()
                            .notifications
                            .is_some_and(|alerts| alerts.iter().any(|alert| alert.id == *id))
                    })
                    .ok_or_else(|| {
                        Error::InvalidArgs("notification ID is not in the control center".into())
                    })?;
                self.service.dismiss(id)?;
            }
            _ => return Err(Error::UnknownFunction(name.into())),
        }
        Ok(serde_json::to_value(self.service.get())?)
    }

    fn functions(&self) -> Vec<String> {
        [
            "get",
            "toggle",
            "refresh",
            "set",
            "dismiss",
            "radio",
            "brightness-step",
            "mixer",
        ]
        .map(String::from)
        .into()
    }

    fn deferred<'a>(&'a self, name: &'a str, args: &'a [Value]) -> Option<Reply<'a>> {
        if name == "mixer" {
            return Some(Box::pin(async move {
                self.service.require_open()?;
                let _write = if matches!(args, [action] if action == "get") {
                    None
                } else {
                    Some(self.mixer_writes.try_acquire().map_err(|_| {
                        Error::InvalidArgs("The audio mixer is already updating".into())
                    })?)
                };
                mixer::request(args).await
            }));
        }
        (name == "brightness-step").then(|| {
            Box::pin(async move {
                arity(args, 1)?;
                let delta = args[0]
                    .as_i64()
                    .filter(|delta| *delta != 0 && (-100..=100).contains(delta))
                    .ok_or_else(|| {
                        Error::InvalidArgs(
                            "expected a nonzero brightness step from -100 to 100".into(),
                        )
                    })?;
                self.backlight
                    .step(delta as i8)
                    .await
                    .map(Value::from)
                    .ok_or_else(|| Error::Config("Brightness could not be changed".into()))
            }) as Reply<'a>
        })
    }
}

fn radio_id(value: &Value) -> Result<String> {
    value
        .as_str()
        .filter(|id| valid_radio_id(id))
        .map(String::from)
        .ok_or_else(|| Error::InvalidArgs("Expected a connection identifier".into()))
}

fn boolean(value: &Value) -> Result<bool> {
    value
        .as_bool()
        .ok_or_else(|| Error::InvalidArgs("expected a boolean".into()))
}

fn setting(key: &Value, value: &Value) -> Result<ControlAction> {
    let percent = || {
        value
            .as_u64()
            .filter(|&n| n <= 100)
            .map(|n| n as u8)
            .ok_or_else(|| Error::InvalidArgs("expected a whole percentage from 0 to 100".into()))
    };
    Ok(match key.as_str() {
        Some("wifi") => ControlAction::Wifi(boolean(value)?),
        Some("bluetooth") => ControlAction::Bluetooth(boolean(value)?),
        Some("night_light") => ControlAction::NightLight(boolean(value)?),
        Some("gamemode") => ControlAction::GameMode(boolean(value)?),
        Some("brightness") => ControlAction::Brightness(percent()?),
        Some("volume") => ControlAction::Volume(percent()?),
        Some("muted") => ControlAction::Mute(boolean(value)?),
        Some("power_profile") => value
            .as_str()
            .filter(|profile| POWER_PROFILES.contains(profile))
            .map(|profile| ControlAction::PowerProfile(profile.to_owned()))
            .ok_or_else(|| Error::InvalidArgs("expected a power profile name".into()))?,
        _ => return Err(Error::InvalidArgs("unknown control center setting".into())),
    })
}
