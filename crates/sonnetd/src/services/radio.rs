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
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize)]
pub(crate) struct RadioSnapshot {
    pub kind: RadioKind,
    pub items: Vec<RadioEntry>,
    pub password_for: Option<String>,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize)]
pub(crate) struct RadioEntry {
    id: String,
    name: String,
    connected: bool,
    secured: bool,
    paired: bool,
    strength: Option<u8>,
    #[serde(skip)]
    interface: String,
}

impl RadioSnapshot {
    pub(crate) fn accepts(&self, action: &RadioAction) -> bool {
        match action {
            RadioAction::Open(_) | RadioAction::Scan => true,
            RadioAction::Connect { id, password } => self.items.iter().any(|entry| {
                entry.id == *id
                    && !entry.connected
                    && (password.is_none()
                        || (self.kind == RadioKind::Wifi
                            && self.password_for.as_deref() == Some(id)))
            }),
            RadioAction::Disconnect(id) => self
                .items
                .iter()
                .any(|entry| entry.id == *id && entry.connected),
        }
    }

    pub(crate) async fn read(
        kind: RadioKind,
        enabled: bool,
        scan: bool,
    ) -> (Self, Option<&'static str>) {
        let mut error = None;
        let mut items = match (kind, enabled) {
            (_, false) => Vec::new(),
            (RadioKind::Wifi, true) => {
                let mut args = WIFI_FIELDS.to_vec();
                args.extend(["--rescan", if scan { "yes" } else { "no" }]);
                match command("nmcli", &args, 12, None).await {
                    Some(out) => wifi_entries(&out),
                    None => {
                        error = Some("Wi-Fi networks could not be read");
                        Vec::new()
                    }
                }
            }
            (RadioKind::Bluetooth, true) => {
                if scan {
                    // BlueZ releases discovery when this bounded client disconnects.
                    let _ =
                        command("bluetoothctl", &["--timeout", "6", "scan", "on"], 8, None).await;
                }
                let (all, paired, connected) = tokio::join!(
                    run("bluetoothctl", &["devices"]),
                    run("bluetoothctl", &["devices", "Paired"]),
                    run("bluetoothctl", &["devices", "Connected"])
                );
                match (all, paired, connected) {
                    (Some(all), Some(paired), Some(connected)) => {
                        bluetooth_entries(&all, &paired, &connected)
                    }
                    _ => {
                        error = Some("Bluetooth devices could not be read");
                        Vec::new()
                    }
                }
            }
        };
        items.sort_by_key(|item| {
            (
                !item.connected,
                !item.paired,
                std::cmp::Reverse(item.strength),
            )
        });
        items.truncate(64);
        (
            Self {
                kind,
                items,
                password_for: None,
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
            RadioAction::Open(_) | RadioAction::Scan => (None, None),
        }
    }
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
                name,
                connected: active == "*",
                secured: !security.is_empty() && security != "--",
                paired: false,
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
    let paired: HashSet<_> = paired
        .lines()
        .filter_map(device)
        .map(|(id, _)| id)
        .collect();
    let connected: HashSet<_> = connected
        .lines()
        .filter_map(device)
        .map(|(id, _)| id)
        .collect();
    all.lines()
        .filter_map(device)
        .map(|(id, name)| RadioEntry {
            id: id.into(),
            name: if name.is_empty() { id } else { name }.into(),
            connected: connected.contains(id),
            secured: false,
            paired: paired.contains(id),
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
    fn bluetooth_keeps_pairing_and_connection_separate() {
        let all = "Device 00:11:22:33:44:55 Headphones\nDevice 00:11:22:33:44:56 Keyboard";
        let entries = bluetooth_entries(all, all, "Device 00:11:22:33:44:56 Keyboard");
        assert!(entries[0].paired && !entries[0].connected);
        assert!(entries[1].connected);
    }
}
