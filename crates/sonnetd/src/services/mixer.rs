use super::desktop_controls::{run, run_bounded};
use crate::{Error, Result};
use serde::Deserialize;
use serde_json::{Value, json};
use std::collections::BTreeMap;

#[derive(Deserialize)]
struct Stream {
    index: u32,
    mute: bool,
    #[serde(default)]
    volume: Option<BTreeMap<String, Channel>>,
    #[serde(default)]
    properties: BTreeMap<String, Value>,
    volume_writable: Option<bool>,
}

#[derive(Deserialize)]
struct Channel {
    value: u32,
}

#[derive(Deserialize)]
struct Sink {
    name: String,
    description: String,
    #[serde(default)]
    ports: Vec<Port>,
    active_port: Option<String>,
}

#[derive(Deserialize)]
struct Port {
    name: String,
    description: String,
    availability: String,
}

pub(crate) async fn request(args: &[Value]) -> Result<Value> {
    match args {
        [action] if action == "get" => snapshot().await,
        [action, id, value] if action == "volume" || action == "mute" => {
            let id = id.as_u64().and_then(|id| u32::try_from(id).ok());
            let id = id.ok_or_else(|| Error::InvalidArgs("Invalid playback stream".into()))?;
            let (command, value) = if action == "volume" {
                let level = value
                    .as_u64()
                    .filter(|level| *level <= 100)
                    .ok_or_else(|| {
                        Error::InvalidArgs("Expected a whole percentage from 0 to 100".into())
                    })?;
                ("set-sink-input-volume", format!("{level}%"))
            } else {
                let muted = value
                    .as_bool()
                    .ok_or_else(|| Error::InvalidArgs("Expected a boolean".into()))?;
                (
                    "set-sink-input-mute",
                    if muted { "1".into() } else { "0".into() },
                )
            };
            command_ok(
                &[command, &id.to_string(), &value],
                "Could not change this playback stream",
            )
            .await?;
            Ok(Value::Null)
        }
        [action, name, port] if action == "output" => {
            let name = audio_name(name)?;
            if !port.is_null() {
                let port = audio_name(port)?;
                command_ok(
                    &["set-sink-port", name, port],
                    "Could not switch this audio port",
                )
                .await?;
            }
            command_ok(&["set-default-sink", name], "Could not switch audio output").await?;
            Ok(Value::Null)
        }
        _ => Err(Error::InvalidArgs("Expected a mixer action".into())),
    }
}

async fn snapshot() -> Result<Value> {
    let (streams, sinks, default) = tokio::join!(
        run_bounded("pactl", &["-f", "json", "list", "sink-inputs"], 512 * 1024),
        run_bounded("pactl", &["-f", "json", "list", "sinks"], 256 * 1024),
        run("pactl", &["get-default-sink"]),
    );
    let unavailable = || Error::Config("Audio mixer is unavailable".into());
    let streams: Vec<Stream> =
        serde_json::from_str(&streams.ok_or_else(unavailable)?).map_err(|_| unavailable())?;
    let sinks: Vec<Sink> =
        serde_json::from_str(&sinks.ok_or_else(unavailable)?).map_err(|_| unavailable())?;
    let streams = streams.into_iter().take(32).map(|stream| {
        let name = ["application.name", "media.name"].iter().find_map(|key| {
            let name = stream.properties.get(*key)?.as_str()?;
            (!name.trim().is_empty()).then_some(name)
        }).unwrap_or("Playback stream");
        let volume = stream.volume.as_ref().filter(|channels| !channels.is_empty())
            .map(|channels| {
                let total: u64 = channels.values().map(|channel| u64::from(channel.value)).sum();
                let normal = 65536 * channels.len() as u64;
                (total * 100 + normal / 2) / normal
            });
        json!({
            "key": stream.index.to_string(), "streamId": stream.index, "title": label(name),
            "level": volume.unwrap_or(0), "adjustable": volume.is_some() && stream.volume_writable != Some(false),
            "muted": stream.mute
        })
    }).collect::<Vec<_>>();

    let mut outputs = Vec::new();
    for sink in sinks
        .into_iter()
        .filter(|sink| valid_audio_name(&sink.name))
    {
        let current = default.as_deref() == Some(sink.name.as_str());
        let mut has_port = false;
        for port in &sink.ports {
            let active = sink.active_port.as_deref() == Some(port.name.as_str());
            if !valid_audio_name(&port.name) || (port.availability == "not available" && !active) {
                continue;
            }
            has_port = true;
            outputs.push(json!({
                "key": format!("{}:{}", sink.name, port.name), "sink": sink.name, "port": port.name,
                "title": label(&port.description), "detail": label(&sink.description), "current": current && active
            }));
        }
        if !has_port {
            outputs.push(json!({
                "key": sink.name, "sink": sink.name, "port": "",
                "title": label(&sink.description), "detail": "", "current": current
            }));
        }
    }
    outputs.truncate(32);
    Ok(json!({ "streams": streams, "outputs": outputs }))
}

fn label(text: &str) -> String {
    let mut label = String::new();
    for c in text.chars().filter(|c| !c.is_control()) {
        if label.len() + c.len_utf8() > 96 {
            break;
        }
        label.push(c);
    }
    label
}

fn audio_name(value: &Value) -> Result<&str> {
    value
        .as_str()
        .filter(|name| valid_audio_name(name))
        .ok_or_else(|| Error::InvalidArgs("Invalid audio output".into()))
}

fn valid_audio_name(name: &str) -> bool {
    !name.is_empty()
        && name.len() <= 256
        && !name.starts_with('-')
        && name
            .bytes()
            .all(|c| c.is_ascii_alphanumeric() || b"_.:+-".contains(&c))
}

async fn command_ok(args: &[&str], message: &str) -> Result<()> {
    run("pactl", args)
        .await
        .map(|_| ())
        .ok_or_else(|| Error::Config(message.into()))
}
