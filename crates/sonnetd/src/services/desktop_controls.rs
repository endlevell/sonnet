use super::backlight::Backlight;
use crate::core::{ControlAction, ControlSnapshot, NetworkTransport};
use serde::Deserialize;
use std::{fs, path::Path, process::Stdio, rc::Rc, time::Duration};
use tokio::{io::AsyncReadExt, process::Command};
use zbus::Connection;

const AUDIO_SINK: &str = "@DEFAULT_AUDIO_SINK@";
/// Adapts the installed Linux desktop providers with bounded, on-demand commands.
pub(crate) struct DesktopControls {
    backlight: Rc<Backlight>,
}

impl DesktopControls {
    pub(crate) fn new(backlight: Rc<Backlight>) -> Self {
        Self { backlight }
    }

    pub(crate) async fn read(&self) -> ControlSnapshot {
        let ((wifi, network_transport, network), bluetooth, night_light, gamemode, sound, profile) = tokio::join!(
            network(),
            bluetooth(),
            night_light(),
            game_mode(None),
            sound(),
            power_profile()
        );
        ControlSnapshot {
            wifi,
            network,
            network_transport,
            bluetooth,
            night_light,
            gamemode,
            brightness: self.backlight.level(),
            volume: sound.map(|(level, _)| level),
            muted: sound.is_some_and(|(_, muted)| muted),
            power_profile: profile.0,
            power_profiles: profile.1,
            ..ControlSnapshot::default()
        }
    }

    pub(crate) async fn apply(&self, action: &ControlAction) -> bool {
        match action {
            ControlAction::Wifi(on) => run("nmcli", &["radio", "wifi", on_off(*on)])
                .await
                .is_some(),
            ControlAction::Bluetooth(on) => run("bluetoothctl", &["power", on_off(*on)])
                .await
                .is_some_and(|out| out.contains("succeeded")),
            ControlAction::NightLight(true) => {
                hyprsunset(&["temperature", "4200"]).await.as_deref() == Some("ok")
            }
            ControlAction::NightLight(false) => {
                hyprsunset(&["identity"]).await.as_deref() == Some("ok")
            }
            ControlAction::GameMode(on) => game_mode(Some(*on)).await == Some(*on),
            ControlAction::Brightness(level) => self.backlight.set(*level).await.is_some(),
            ControlAction::Volume(level) => run(
                "wpctl",
                &["set-volume", "-l", "1", AUDIO_SINK, &format!("{level}%")],
            )
            .await
            .is_some(),
            ControlAction::Mute(muted) => run(
                "wpctl",
                &["set-mute", AUDIO_SINK, if *muted { "1" } else { "0" }],
            )
            .await
            .is_some(),
            ControlAction::PowerProfile(profile) => {
                run("powerprofilesctl", &["set", profile]).await.is_some()
            }
        }
    }
}

pub(crate) const POWER_PROFILES: [&str; 3] = ["power-saver", "balanced", "performance"];

async fn power_profile() -> (Option<String>, Vec<String>) {
    let output = run("powerprofilesctl", &["list"]).await.unwrap_or_default();
    parse_power_profiles(&output)
}

fn parse_power_profiles(output: &str) -> (Option<String>, Vec<String>) {
    let mut active = None;
    let mut available = Vec::with_capacity(POWER_PROFILES.len());
    for line in output.lines().map(str::trim) {
        let name = line.trim_start_matches('*').trim().trim_end_matches(':');
        if POWER_PROFILES.contains(&name)
            && line.ends_with(':')
            && !available.iter().any(|profile| profile == name)
        {
            if line.starts_with('*') {
                active = Some(name.to_owned());
            }
            available.push(name.to_owned());
        }
    }
    (active, available)
}

async fn game_mode(request: Option<bool>) -> Option<bool> {
    const SERVICE: &str = "com.feralinteractive.GameMode";
    const PATH: &str = "/com/feralinteractive/GameMode";
    // GameMode removes dead clients itself. Register Sonnet's PID so other
    // applications can keep their own requests when the tile is switched off.
    let pid = i32::try_from(std::process::id()).ok()?;
    tokio::time::timeout(Duration::from_secs(2), async {
        let connection = Connection::session().await.ok()?;
        let query = connection
            .call_method(Some(SERVICE), PATH, Some(SERVICE), "QueryStatus", &(pid,))
            .await
            .ok()?;
        let enabled = match query.body().deserialize::<i32>().ok()? {
            0 | 1 => false,
            2 => true,
            _ => return None,
        };
        let Some(requested) = request.filter(|&requested| requested != enabled) else {
            return Some(enabled);
        };
        let method = if requested {
            "RegisterGame"
        } else {
            "UnregisterGame"
        };
        let response = connection
            .call_method(Some(SERVICE), PATH, Some(SERVICE), method, &(pid,))
            .await
            .ok()?;
        (response.body().deserialize::<i32>().ok()? == 0).then_some(requested)
    })
    .await
    .ok()?
}

#[derive(Deserialize)]
struct DefaultRoute<'a> {
    dev: Option<&'a str>,
    metric: Option<u32>,
}

fn preferred_interface(routes: &str) -> Option<&str> {
    serde_json::from_str::<Vec<DefaultRoute<'_>>>(routes)
        .ok()?
        .into_iter()
        .filter_map(|route| Some((route.metric.unwrap_or(0), route.dev?)))
        .min_by_key(|(metric, _)| *metric)
        .map(|(_, device)| device)
}

fn interface_transport(device: &str) -> Option<NetworkTransport> {
    if !matches!(
        Path::new(device).components().next(),
        Some(std::path::Component::Normal(_))
    ) || device.contains('/')
    {
        return None;
    }
    let path = Path::new("/sys/class/net").join(device);
    if path.join("wireless").exists() || path.join("phy80211").exists() {
        Some(NetworkTransport::Wifi)
    } else if path.join("device").exists()
        && fs::read_to_string(path.join("type")).is_ok_and(|value| value.trim() == "1")
    {
        Some(NetworkTransport::Ethernet)
    } else {
        None
    }
}

async fn network() -> (Option<bool>, Option<NetworkTransport>, Option<String>) {
    let (radio, devices, ipv4, ipv6) = tokio::join!(
        run("nmcli", &["radio", "wifi"]),
        run(
            "nmcli",
            &[
                "-t",
                "-e",
                "no",
                "-f",
                "DEVICE,TYPE,STATE,CONNECTION",
                "device",
                "status"
            ]
        ),
        run("ip", &["-j", "route", "show", "default"]),
        run("ip", &["-j", "-6", "route", "show", "default"]),
    );
    let enabled = match radio.as_deref() {
        Some("enabled") => Some(true),
        Some("disabled") => Some(false),
        _ => None,
    };
    let active = devices
        .as_deref()
        .unwrap_or_default()
        .lines()
        .filter_map(|line| {
            let mut fields = line.splitn(4, ':');
            let (device, kind, state, profile) = (
                fields.next()?,
                fields.next()?,
                fields.next()?,
                fields.next()?,
            );
            if !matches!(state, "connected" | "connected (externally)") {
                return None;
            }
            let transport = match kind {
                "ethernet" => NetworkTransport::Ethernet,
                "wifi" if enabled != Some(false) => NetworkTransport::Wifi,
                _ => return None,
            };
            Some((device, transport, profile))
        });
    let preferred = ipv4
        .as_deref()
        .and_then(preferred_interface)
        .or_else(|| ipv6.as_deref().and_then(preferred_interface));
    let chosen = preferred
        .and_then(|interface| {
            active
                .clone()
                .find(|(device, _, _)| *device == interface)
                .or_else(|| Some((interface, interface_transport(interface)?, "")))
        })
        .or_else(|| active.min_by_key(|(_, kind, _)| *kind != NetworkTransport::Ethernet));
    let Some((device, transport, profile)) = chosen else {
        return (enabled, None, None);
    };
    let name = if transport == NetworkTransport::Wifi && enabled != Some(false) {
        wireless_name(device).await.or_else(|| {
            let profile = bounded_text(profile, 64);
            (!profile.is_empty() && profile != "--").then_some(profile)
        })
    } else {
        None
    };
    (enabled, Some(transport), name)
}

async fn wireless_name(device: &str) -> Option<String> {
    run(
        "nmcli",
        &[
            "-t",
            "-e",
            "no",
            "-f",
            "ACTIVE,SSID",
            "device",
            "wifi",
            "list",
            "ifname",
            device,
            "--rescan",
            "no",
        ],
    )
    .await
    .and_then(|out| {
        out.lines()
            .find_map(|line| line.strip_prefix("yes:"))
            .map(|ssid| bounded_text(ssid, 64))
    })
    .filter(|ssid| !ssid.is_empty())
}

async fn bluetooth() -> Option<bool> {
    let out = run("bluetoothctl", &["show"]).await?;
    match out
        .lines()
        .find_map(|line| line.trim().strip_prefix("Powered: "))?
    {
        "yes" => Some(true),
        "no" => Some(false),
        _ => None,
    }
}

async fn night_light() -> Option<bool> {
    match hyprsunset(&["identity", "get"]).await?.as_str() {
        "true" => Some(false),
        "false" => Some(true),
        _ => None,
    }
}

async fn hyprsunset(args: &[&str]) -> Option<String> {
    let mut argv = vec!["hyprsunset"];
    argv.extend_from_slice(args);
    run("hyprctl", &argv).await
}

async fn sound() -> Option<(u8, bool)> {
    let out = run("wpctl", &["get-volume", AUDIO_SINK]).await?;
    let value: f64 = out
        .strip_prefix("Volume: ")?
        .split_whitespace()
        .next()?
        .parse()
        .ok()?;
    value.is_finite().then(|| {
        (
            (value * 100.0).round().clamp(0.0, 100.0) as u8,
            out.contains("[MUTED]"),
        )
    })
}

fn bounded_text(text: &str, limit: usize) -> String {
    text.chars()
        .filter(|c| !c.is_control())
        .take(limit)
        .collect()
}

fn on_off(enabled: bool) -> &'static str {
    if enabled { "on" } else { "off" }
}

pub(crate) async fn run(executable: &str, args: &[&str]) -> Option<String> {
    run_bounded(executable, args, 32 * 1024).await
}

pub(crate) async fn run_bounded(executable: &str, args: &[&str], limit: u64) -> Option<String> {
    run_with_timeout(executable, args, limit, Duration::from_secs(2)).await
}

pub(crate) async fn run_with_timeout(
    executable: &str,
    args: &[&str],
    limit: u64,
    timeout: Duration,
) -> Option<String> {
    let mut child = Command::new(executable)
        .args(args)
        .env("LC_ALL", "C")
        .stdin(Stdio::null())
        .stdout(Stdio::piped())
        .stderr(Stdio::null())
        .kill_on_drop(true)
        .spawn()
        .ok()?;
    let mut out = Vec::new();
    let reader = child.stdout.take()?;
    tokio::time::timeout(timeout, async {
        reader.take(limit + 1).read_to_end(&mut out).await.ok()?;
        if out.len() as u64 > limit || !child.wait().await.ok()?.success() {
            return None;
        }
        Some(String::from_utf8_lossy(&out).trim().to_owned())
    })
    .await
    .ok()?
}
