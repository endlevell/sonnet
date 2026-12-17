use serde::Serialize;
use std::{collections::HashSet, process::Stdio, time::Duration};
use tokio::{
    io::{AsyncReadExt, AsyncWriteExt},
    process::Command,
};

use super::desktop_controls::run;

const WIFI_FIELDS: &[&str] = &[
    "-t",
    "-e",
    "yes",
    "-f",
    "IN-USE,SSID,BSSID,SIGNAL,SECURITY,DEVICE",
    "device",
    "wifi",
    "list",
];

#[derive(Clone, Copy, PartialEq, Eq, Serialize, Debug)]
#[serde(rename_all = "lowercase")]
pub(crate) enum RadioKind {
    Wifi,
    Bluetooth,
}

pub(crate) enum RadioAction {
    Open(RadioKind),
    Scan,
    Connect {
        id: String,
        password: Option<String>,
    },
    Disconnect(String),
    Forget(String),
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize)]
pub(crate) struct RadioSnapshot {
    pub kind: RadioKind,
    pub items: Vec<RadioEntry>,
    pub password_for: Option<String>,
    #[serde(skip)]
    enabled: bool,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize)]
pub(crate) struct RadioEntry {
    id: String,
    name: String,
    connected: bool,
    secured: bool,
    paired: bool,
    saved: bool,
    strength: Option<u8>,
    #[serde(skip)]
    interface: String,
}

impl RadioSnapshot {
    pub(crate) fn accepts(&self, action: &RadioAction) -> bool {
        match action {
            RadioAction::Open(_) => true,
            RadioAction::Scan => self.enabled,
            RadioAction::Connect { id, password } => self.items.iter().any(|entry| {
                self.enabled
                    && entry.id == *id
                    && !entry.connected
                    && (password.is_none()
                        || (!entry.saved
                            && self.kind == RadioKind::Wifi
                            && self.password_for.as_deref() == Some(id)))
            }),
            RadioAction::Disconnect(id) => self
                .items
                .iter()
                .any(|entry| entry.id == *id && entry.connected),
            RadioAction::Forget(id) => self
                .items
                .iter()
                .any(|entry| entry.id == *id && (entry.saved || entry.paired)),
        }
    }

    pub(crate) async fn read(
        kind: RadioKind,
        enabled: Option<bool>,
        scan: bool,
    ) -> (Self, Option<&'static str>) {
        let (mut items, error) = match (kind, enabled) {
            (_, None) => (Vec::new(), None),
            (RadioKind::Wifi, Some(enabled)) => wifi_list(enabled, scan).await,
            (RadioKind::Bluetooth, Some(enabled)) => bluetooth_list(enabled, scan).await,
        };
        items.sort_by_key(|item| {
            (
                !item.connected,
                !(item.paired || item.saved),
                std::cmp::Reverse(item.strength),
            )
        });
        items.truncate(64);
        (
            Self {
                kind,
                items,
                password_for: None,
                enabled: enabled == Some(true),
            },
            error,
        )
    }

    pub(crate) async fn change(
        &self,
        action: RadioAction,
    ) -> (Option<String>, Option<&'static str>) {
        match action {
            RadioAction::Connect { id, password } => {
                let Some(item) = self.items.iter().find(|entry| entry.id == id) else {
                    return (
                        None,
                        Some("The selected device or network is no longer available"),
                    );
                };
                if self.kind == RadioKind::Wifi {
                    if item.saved {
                        let success = command(
                            "nmcli",
                            &["--wait", "20", "connection", "up", "uuid", &id],
                            22,
                            None,
                        )
                        .await
                        .is_some();
                        return (
                            None,
                            (!success).then_some("Couldn’t connect using this saved Wi-Fi profile"),
                        );
                    }
                    let mut args = vec!["--wait", "20"];
                    if password.is_some() {
                        args.push("--ask");
                    }
                    args.extend([
                        "device",
                        "wifi",
                        "connect",
                        &item.id,
                        "ifname",
                        &item.interface,
                    ]);
                    let success = command("nmcli", &args, 22, password.as_deref())
                        .await
                        .is_some();
                    if success {
                        (None, None)
                    } else if item.secured {
                        let error = password.is_some().then_some(
                            "Wi-Fi connection failed. Check the password and try again.",
                        );
                        (Some(id), error)
                    } else {
                        (None, Some("This Wi-Fi network could not be connected"))
                    }
                } else {
                    let paired = item.paired
                        || command(
                            "bluetoothctl",
                            &["--agent", "NoInputNoOutput", "--timeout", "15", "pair", &id],
                            17,
                            None,
                        )
                        .await
                        .is_some_and(|out| out.contains("Pairing successful"));
                    if !paired {
                        return (
                            None,
                            Some("Pairing failed. Check that the device is in pairing mode."),
                        );
                    }
                    let connected = run("bluetoothctl", &["info", &id])
                        .await
                        .is_some_and(|out| out.lines().any(|line| line.trim() == "Connected: yes"))
                        || command(
                            "bluetoothctl",
                            &["--timeout", "12", "connect", &id],
                            14,
                            None,
                        )
                        .await
                        .is_some_and(|out| out.contains("Connection successful"));
                    (
                        None,
                        (!connected).then_some("Bluetooth could not connect to this device"),
                    )
                }
            }
            RadioAction::Disconnect(id) => {
                let Some(item) = self.items.iter().find(|entry| entry.id == id) else {
                    return (
                        None,
                        Some("The selected device or network is no longer available"),
                    );
                };
                let success = if self.kind == RadioKind::Wifi {
                    command("nmcli", &["device", "disconnect", &item.interface], 8, None)
                        .await
                        .is_some()
                } else {
                    command(
                        "bluetoothctl",
                        &["--timeout", "8", "disconnect", &id],
                        10,
                        None,
                    )
                    .await
                    .is_some_and(|out| out.contains("Disconnection successful"))
                };
                (
                    None,
                    (!success).then_some("The connection could not be disconnected"),
                )
            }
            RadioAction::Forget(id) => {
                let success = match self.kind {
                    RadioKind::Wifi => command(
                        "nmcli",
                        &["--wait", "8", "connection", "delete", "uuid", &id],
                        10,
                        None,
                    )
                    .await
                    .is_some(),
                    RadioKind::Bluetooth => {
                        command("bluetoothctl", &["--timeout", "8", "remove", &id], 10, None)
                            .await
                            .is_some_and(|out| out.contains("has been removed"))
                    }
                };
                (
                    None,
                    (!success).then_some("Couldn’t forget this connection"),
                )
            }
            RadioAction::Open(_) | RadioAction::Scan => (None, None),
        }
    }
}

async fn wifi_list(enabled: bool, scan: bool) -> (Vec<RadioEntry>, Option<&'static str>) {
    let saved = command(
        "nmcli",
        &[
            "-t",
            "-e",
            "yes",
            "-f",
            "NAME,UUID,TYPE,DEVICE",
            "connection",
            "show",
        ],
        4,
        None,
    );
    let nearby = async {
        if !enabled {
            return Some(String::new());
        }
        let mut args = WIFI_FIELDS.to_vec();
        args.extend(["--rescan", if scan { "yes" } else { "no" }]);
        command("nmcli", &args, 12, None).await
    };
    let (saved, nearby) = tokio::join!(saved, nearby);
    let error = if saved.is_none() {
        Some("Saved Wi-Fi profiles could not be read")
    } else if nearby.is_none() {
        Some("Nearby Wi-Fi networks could not be read")
    } else {
        None
    };
    let mut entries = saved_wifi_entries(saved.as_deref().unwrap_or_default());
    let mut nearby = wifi_entries(nearby.as_deref().unwrap_or_default());
    // The active connection already has a UUID-backed row with the same adapter.
    nearby.retain(|ap| {
        !ap.connected
            || !entries
                .iter()
                .any(|profile| profile.connected && profile.interface == ap.interface)
    });
    entries.append(&mut nearby);
    (entries, error)
}

async fn bluetooth_list(enabled: bool, scan: bool) -> (Vec<RadioEntry>, Option<&'static str>) {
    if enabled && scan {
        // BlueZ releases discovery when this bounded client disconnects.
        let _ = command("bluetoothctl", &["--timeout", "6", "scan", "on"], 8, None).await;
    }
    let (all, paired, connected) = tokio::join!(
        run("bluetoothctl", &["devices"]),
        run("bluetoothctl", &["devices", "Paired"]),
        run("bluetoothctl", &["devices", "Connected"])
    );
    let error = (paired.is_none() || (enabled && (all.is_none() || connected.is_none())))
        .then_some("Some Bluetooth devices could not be read");
    (
        bluetooth_entries(
            if enabled {
                all.as_deref().unwrap_or_default()
            } else {
                ""
            },
            paired.as_deref().unwrap_or_default(),
            if enabled {
                connected.as_deref().unwrap_or_default()
            } else {
                ""
            },
        ),
        error,
    )
}

// Terse nmcli escapes both its delimiter and literal backslashes. Split only unescaped fields.
fn nm_fields(line: &str) -> Vec<String> {
    let mut fields = vec![String::new()];
    let mut escaped = false;
    for ch in line.chars() {
        if !escaped && ch == '\\' {
            escaped = true;
            continue;
        }
        if !escaped && ch == ':' {
            fields.push(String::new());
        } else if let Some(field) = fields.last_mut() {
            field.push(ch);
        }
        escaped = false;
    }
    fields
}

fn hardware_address(value: &str) -> bool {
    value.len() == 17
        && value.split(':').count() == 6
        && value
            .split(':')
            .all(|part| part.len() == 2 && part.bytes().all(|b| b.is_ascii_hexdigit()))
}

fn profile_id(value: &str) -> bool {
    value.len() == 36
        && value.bytes().enumerate().all(|(index, byte)| {
            if matches!(index, 8 | 13 | 18 | 23) {
                byte == b'-'
            } else {
                byte.is_ascii_hexdigit()
            }
        })
}

pub(crate) fn valid_radio_id(value: &str) -> bool {
    hardware_address(value) || profile_id(value)
}

fn display_name(text: &str) -> String {
    text.chars()
        .filter(|ch| !ch.is_control())
        .take(128)
        .collect()
}

fn saved_wifi_entries(data: &str) -> Vec<RadioEntry> {
    data.lines()
        .filter_map(|line| {
            let [name, id, kind, interface]: [String; 4] = nm_fields(line).try_into().ok()?;
            if !matches!(kind.as_str(), "802-11-wireless" | "wifi") || !profile_id(&id) {
                return None;
            }
            let connected = !interface.is_empty()
                && interface != "--"
                && !interface.chars().any(char::is_control);
            Some(RadioEntry {
                id,
                name: display_name(&name),
                connected,
                secured: false,
                paired: false,
                saved: true,
                strength: None,
                interface,
            })
        })
        .collect()
}

fn wifi_entries(data: &str) -> Vec<RadioEntry> {
    let mut entries: Vec<_> = data
        .lines()
        .filter_map(|line| {
            let [active, name, id, signal, security, interface]: [String; 6] =
                nm_fields(line).try_into().ok()?;
            if name.is_empty()
                || name == "--"
                || !hardware_address(&id)
                || interface.is_empty()
                || interface.bytes().any(|byte| byte.is_ascii_control())
            {
                return None;
            }
            Some(RadioEntry {
                id,
                name: display_name(&name),
                connected: active == "*",
                secured: !security.is_empty() && security != "--",
                paired: false,
                saved: false,
                strength: signal.parse::<u8>().ok().filter(|level| *level <= 100),
                interface,
            })
        })
        .collect();
    entries.sort_by_key(|entry| (!entry.connected, std::cmp::Reverse(entry.strength)));
    let mut seen = HashSet::new();
    entries.retain(|entry| seen.insert((entry.name.clone(), entry.secured)));
    entries
}

fn device(line: &str) -> Option<(&str, &str)> {
    let (address, name) = line.strip_prefix("Device ")?.split_once(' ')?;
    hardware_address(address).then_some((address, name.trim()))
}

fn bluetooth_entries(all: &str, paired: &str, connected: &str) -> Vec<RadioEntry> {
    let paired_devices: Vec<_> = paired.lines().filter_map(device).collect();
    let connected_devices: Vec<_> = connected.lines().filter_map(device).collect();
    let paired_ids: HashSet<_> = paired_devices.iter().map(|(id, _)| *id).collect();
    let connected_ids: HashSet<_> = connected_devices.iter().map(|(id, _)| *id).collect();
    let mut seen = HashSet::new();
    all.lines()
        .filter_map(device)
        .chain(paired_devices)
        .chain(connected_devices)
        .filter(|(id, _)| seen.insert(*id))
        .map(|(id, name)| RadioEntry {
            id: id.into(),
            name: if name.is_empty() {
                id.into()
            } else {
                display_name(name)
            },
            connected: connected_ids.contains(id),
            secured: false,
            paired: paired_ids.contains(id),
            saved: false,
            strength: None,
            interface: String::new(),
        })
        .collect()
}

async fn command(
    program: &str,
    args: &[&str],
    seconds: u64,
    input: Option<&str>,
) -> Option<String> {
    let mut child = Command::new(program)
        .args(args)
        .env("LC_ALL", "C")
        .env("TERM", "dumb")
        .stdin(if input.is_some() {
            Stdio::piped()
        } else {
            Stdio::null()
        })
        .stdout(Stdio::piped())
        .stderr(Stdio::null())
        .kill_on_drop(true)
        .spawn()
        .ok()?;
    let mut out = Vec::new();
    let stdout = child.stdout.take()?;
    tokio::time::timeout(Duration::from_secs(seconds), async {
        if let Some(secret) = input {
            let mut stdin = child.stdin.take()?;
            stdin.write_all(secret.as_bytes()).await.ok()?;
            stdin.write_all(b"\n").await.ok()?;
        }
        const LIMIT: u64 = 64 * 1024;
        stdout.take(LIMIT + 1).read_to_end(&mut out).await.ok()?;
        if out.len() as u64 > LIMIT || !child.wait().await.ok()?.success() {
            return None;
        }
        Some(String::from_utf8_lossy(&out).trim().into())
    })
    .await
    .ok()?
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn wifi_preserves_delimiters_and_prefers_active_access_point() {
        let data = r":Guest\:5G\\WiFi:00\:11\:22\:33\:44\:55:90:WPA2:wlan0
*:Guest\:5G\\WiFi:00\:11\:22\:33\:44\:56:50:WPA2:wlan0";
        let entries = wifi_entries(data);
        assert_eq!(entries.len(), 1);
        assert_eq!(entries[0].name, "Guest:5G\\WiFi");
        assert!(entries[0].connected && entries[0].secured);
    }

    #[test]
    fn saved_wifi_requires_a_wireless_uuid_and_preserves_profile_names() {
        let profiles = saved_wifi_entries(
            r"Studio\:Saved:8e20a701-1a47-45de-b8d9-53e24d57063a:802-11-wireless:
Wired:165e008c-6f7c-49bb-a0c3-38bc90984d3f:802-3-ethernet:en-test
Wrong:bad-id:802-11-wireless:wlan0",
        );
        assert_eq!(profiles.len(), 1);
        assert!(profiles[0].saved && !profiles[0].connected);
        assert_eq!(profiles[0].name, "Studio:Saved");
    }

    #[test]
    fn bluetooth_keeps_pairing_and_connection_separate() {
        let all = "Device 00:11:22:33:44:55 Headphones\nDevice 00:11:22:33:44:56 Keyboard";
        let entries = bluetooth_entries(all, all, "Device 00:11:22:33:44:56 Keyboard");
        assert!(entries[0].paired && !entries[0].connected);
        assert!(entries[1].connected);
    }
}
