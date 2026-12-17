use crate::services::radio::RadioSnapshot;
use serde::Serialize;

/// Confirmed desktop values. A missing value indicates an unavailable provider.
#[derive(Clone, Debug, Default, PartialEq, Eq, Serialize)]
pub struct ControlSnapshot {
    pub wifi: Option<bool>,
    pub network: Option<String>,
    pub network_transport: Option<NetworkTransport>,
    pub bluetooth: Option<bool>,
    pub focus: Option<bool>,
    pub night_light: Option<bool>,
    pub gamemode: Option<bool>,
    pub brightness: Option<u8>,
    pub volume: Option<u8>,
    pub muted: bool,
    pub power_profile: Option<String>,
    pub power_profiles: Vec<String>,
    pub notifications: Option<Vec<ControlNotification>>,
    pub busy: bool,
    pub error: Option<&'static str>,
    pub(crate) radio: Option<RadioSnapshot>,
}

/// Physical transport used by the active network connection.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize)]
#[serde(rename_all = "lowercase")]
pub enum NetworkTransport {
    Ethernet,
    Wifi,
}

/// A bounded, plain-text preview of an active desktop notification.
#[derive(Clone, Debug, PartialEq, Eq, Serialize)]
pub struct ControlNotification {
    pub id: u32,
    pub app: String,
    pub summary: String,
    pub body: String,
}

/// Allowed mutations for the desktop providers.
pub(crate) enum ControlAction {
    Wifi(bool),
    Bluetooth(bool),
    NightLight(bool),
    GameMode(bool),
    Brightness(u8),
    Volume(u8),
    Mute(bool),
    PowerProfile(String),
}

impl ControlAction {
    pub(crate) fn description(&self) -> &'static str {
        match self {
            Self::Wifi(_) => "Wi-Fi could not be changed",
            Self::Bluetooth(_) => "Bluetooth could not be changed",
            Self::NightLight(_) => "Night Light could not be changed",
            Self::GameMode(_) => "GameMode could not be changed",
            Self::Brightness(_) => "Brightness could not be changed",
            Self::Volume(_) | Self::Mute(_) => "Sound could not be changed",
            Self::PowerProfile(_) => "Power profile could not be changed",
        }
    }
}
