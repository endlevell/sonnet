use crate::{Error, Result};
use serde::Serialize;
use std::{process::Stdio, time::Duration};
use tokio::{process::Command, time::timeout};

#[derive(Clone, Serialize)]
pub(super) struct Choice {
    pub id: String,
    label: String,
}

#[derive(Clone, Serialize)]
pub(super) struct CaptureOptions {
    pub monitors: Vec<Choice>,
    pub microphones: Vec<Choice>,
    pub codecs: Vec<String>,
    pub region: bool,
}

impl CaptureOptions {
    pub async fn probe() -> Result<Self> {
        let info = query("--info").await?;
        let mut section = "";
        let mut options = Self {
            monitors: Vec::new(),
            microphones: Vec::new(),
            codecs: Vec::new(),
            region: false,
        };
        for line in info.lines() {
            if let Some(name) = line.strip_prefix("section=") {
                section = name.trim();
                continue;
            }
            match section {
                "video_codecs"
                    if matches!(
                        line,
                        "h264"
                            | "hevc"
                            | "av1"
                            | "vp8"
                            | "vp9"
                            | "hevc_hdr"
                            | "av1_hdr"
                            | "hevc_10bit"
                            | "av1_10bit"
                    ) =>
                {
                    options.codecs.push(line.into());
                }
                "capture_options" if line == "region" => {
                    options.region = has_slurp();
                }
                "capture_options"
                    if let Some((name, size)) = line.split_once('|')
                        && !name.starts_with('/')
                        && !name.is_empty()
                        && !name.contains(';')
                        && size.split_once('x').is_some_and(|(w, h)| {
                            w.parse::<u32>().is_ok() && h.parse::<u32>().is_ok()
                        }) =>
                {
                    options.monitors.push(Choice {
                        id: name.into(),
                        label: format!("{name} · {size}"),
                    });
                }
                _ => {}
            }
        }
        if options.codecs.is_empty() || (options.monitors.is_empty() && !options.region) {
            return Err(Error::Config("GPU Screen Recorder reported no supported hardware codec or display capture target. Run gpu-screen-recorder --info in the Hyprland session.".into()));
        }
        if let Ok(audio) = query("--list-audio-devices").await {
            options.microphones = audio
                .lines()
                .filter_map(|line| {
                    let (id, label) = line.split_once('|')?;
                    (!id.is_empty()
                        && id != "default_output"
                        && !id.ends_with(".monitor")
                        && !id.contains('|'))
                    .then(|| Choice {
                        id: id.into(),
                        label: label.into(),
                    })
                })
                .collect();
        }
        Ok(options)
    }

    pub fn formats(codec: &str) -> &'static [&'static str] {
        match codec {
            "vp8" | "vp9" => &["webm", "mkv"],
            "av1" | "av1_hdr" | "av1_10bit" => &["mp4", "mkv", "webm"],
            _ => &["mp4", "mkv"],
        }
    }
}

fn has_slurp() -> bool {
    std::env::var_os("PATH").is_some_and(|path| {
        std::env::split_paths(&path).any(|directory| directory.join("slurp").is_file())
    })
}

async fn query(flag: &str) -> Result<String> {
    let result = timeout(
        Duration::from_secs(5),
        Command::new("gpu-screen-recorder")
            .arg(flag)
            .stdin(Stdio::null())
            .kill_on_drop(true)
            .output(),
    )
    .await
    .map_err(|_| Error::Config(format!("gpu-screen-recorder {flag} timed out")))?
    .map_err(|error| Error::Config(format!("Could not run gpu-screen-recorder {flag}: {error}")))?;
    if !result.status.success() {
        let stderr = String::from_utf8_lossy(&result.stderr);
        return Err(Error::Config(format!(
            "gpu-screen-recorder {flag} exited with {}{}",
            result.status,
            if stderr.trim().is_empty() {
                String::new()
            } else {
                format!(": {}", stderr.trim())
            },
        )));
    }
    Ok(String::from_utf8_lossy(&result.stdout).into_owned())
}
