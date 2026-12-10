use crate::{Error, Result};
use serde::{Deserialize, Serialize};
use serde_json::Value;
use std::{
    env,
    fs::{self, File, OpenOptions},
    os::unix::fs::OpenOptionsExt,
    path::{Path, PathBuf},
    process::{Output, Stdio},
    time::{Duration, SystemTime, UNIX_EPOCH},
};
use tokio::process::Command;

const DEADLINE: Duration = Duration::from_secs(8);

/// A compositor output, a logical desktop rectangle, or a native window export.
#[derive(Debug, Deserialize)]
#[serde(tag = "mode", rename_all = "lowercase", deny_unknown_fields)]
pub enum CaptureSource {
    Area {
        x: i32,
        y: i32,
        width: u32,
        height: u32,
    },
    Window {
        id: String,
    },
    Screen {
        output: String,
    },
}

impl CaptureSource {
    fn grim_args(&self) -> Result<[&str; 2]> {
        match self {
            Self::Window { id }
                if !id.is_empty()
                    && id.len() <= 16
                    && id.bytes().all(|b| b.is_ascii_hexdigit()) =>
            {
                Ok(["-T", id])
            }
            Self::Screen { output }
                if !output.is_empty()
                    && output.len() <= 128
                    && !output.chars().any(char::is_control) =>
            {
                Ok(["-o", output])
            }
            _ => Err(Error::InvalidArgs("Invalid screenshot target".into())),
        }
    }

    pub(super) fn validate(&self) -> Result<()> {
        if let Self::Area { width, height, .. } = self {
            if (1..=32768).contains(width) && (1..=32768).contains(height) {
                return Ok(());
            }
            return Err(Error::InvalidArgs("Invalid screenshot area".into()));
        }
        self.grim_args().map(|_| ())
    }
}

#[derive(Deserialize, Serialize)]
#[serde(rename_all = "camelCase")]
pub(super) struct CaptureWindow {
    stable_id: String,
    at: [i32; 2],
    size: [i32; 2],
    #[serde(skip_serializing)]
    visible: bool,
    #[serde(skip_serializing)]
    mapped: bool,
    #[serde(skip_serializing)]
    hidden: bool,
    #[serde(skip_serializing)]
    floating: bool,
    #[serde(skip_serializing)]
    fullscreen: u8,
    #[serde(skip_serializing)]
    monitor: i64,
    #[serde(skip_serializing)]
    workspace: Workspace,
    #[serde(default, skip_serializing)]
    allowed_over_fullscreen: bool,
    #[serde(default, skip_serializing)]
    pinned: bool,
    #[serde(skip)]
    on_special_workspace: bool,
}

#[derive(Deserialize)]
struct Workspace {
    id: i64,
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct CaptureMonitor {
    id: i64,
    active_workspace: Workspace,
    special_workspace: Workspace,
}

/// Uses Hyprland for target discovery and grim for clean native PNG captures.
pub(super) struct DesktopCapture {
    home: PathBuf,
    override_dir: Option<PathBuf>,
}

impl DesktopCapture {
    pub(super) fn new(home: PathBuf) -> Self {
        Self {
            home,
            override_dir: env::var_os("HYPR_SCREENSHOT_DIR")
                .map(PathBuf::from)
                .filter(|path| path.is_absolute()),
        }
    }

    async fn output(program: &str, args: &[&str]) -> Result<Output> {
        let mut command = Command::new(program);
        command.args(args).kill_on_drop(true).stdin(Stdio::null());
        let output = tokio::time::timeout(DEADLINE, command.output())
            .await
            .map_err(|_| Error::Config(format!("{program} timed out")))?
            .map_err(|error| Error::Config(format!("{program} could not start: {error}")))?;
        if output.status.success() {
            Ok(output)
        } else {
            Err(Error::Config(format!(
                "{program} could not complete the request"
            )))
        }
    }

    pub(super) async fn windows(&self) -> Result<Vec<CaptureWindow>> {
        let data = Self::output("hyprctl", &["-j", "--batch", "monitors ; clients"]).await?;
        Self::selectable_windows(&data.stdout)
    }

    fn selectable_windows(data: &[u8]) -> Result<Vec<CaptureWindow>> {
        let mut snapshot = serde_json::Deserializer::from_slice(data);
        let monitors = Vec::<CaptureMonitor>::deserialize(&mut snapshot)?;
        let mut windows = Vec::<CaptureWindow>::deserialize(&mut snapshot)?;
        snapshot.end()?;
        windows.retain_mut(|window| {
            if !window.visible
                || !window.mapped
                || window.hidden
                || window.size.iter().any(|n| *n <= 0)
            {
                return false;
            }
            let Some(monitor) = monitors.iter().find(|monitor| monitor.id == window.monitor) else {
                return false;
            };
            // Hyprland's client "visible" flag does not check the monitor's workspace.
            window.on_special_workspace = monitor.special_workspace.id != 0
                && monitor.special_workspace.id == window.workspace.id;
            window.pinned
                || window.on_special_workspace
                || monitor.active_workspace.id == window.workspace.id
        });
        // Hyprland lists back-to-front within each stacking group.
        windows.reverse();
        windows.sort_by_key(|window| {
            std::cmp::Reverse((
                window.pinned,
                window.on_special_workspace,
                window.floating && window.allowed_over_fullscreen,
                window.fullscreen != 0,
                window.floating,
            ))
        });
        Ok(windows)
    }

    async fn ensure_overlays_clear(&self) -> Result<()> {
        let data = Self::output("hyprctl", &["-j", "layers"]).await?;
        let monitors: serde_json::Map<String, Value> = serde_json::from_slice(&data.stdout)?;
        for monitor in monitors.values() {
            let levels = monitor["levels"]
                .as_object()
                .ok_or_else(|| Error::Config("Hyprland returned invalid layer geometry".into()))?;
            for level in levels.values().filter_map(Value::as_array) {
                if level.iter().any(|layer| {
                    // Hyprland can retain already-unmapped layers in its list until
                    // rendering catches up. Capture layers have compositor fades off.
                    layer["alpha"].as_f64().is_none_or(|alpha| alpha > 0.0)
                        && layer["pid"].as_i64().is_none_or(|pid| pid > 0)
                        && matches!(
                            layer["namespace"].as_str(),
                            Some("sonnet-capture-selection" | "sonnet-capture-shutter")
                        )
                }) {
                    return Err(Error::Config(
                        "Capture overlay is still closing. Try again.".into(),
                    ));
                }
            }
        }
        Ok(())
    }

    async fn destination(&self) -> PathBuf {
        if let Some(path) = &self.override_dir {
            return path.clone();
        }
        let pictures = Self::output("xdg-user-dir", &["PICTURES"])
            .await
            .ok()
            .and_then(|output| String::from_utf8(output.stdout).ok())
            .map(|path| PathBuf::from(path.trim_end_matches(['\n', '\r'])))
            .filter(|path| path.is_absolute())
            .unwrap_or_else(|| self.home.join("Pictures"));
        pictures.join("Screenshots")
    }

    pub(super) async fn save(&self, source: &CaptureSource) -> Result<(PathBuf, bool)> {
        if let CaptureSource::Window { id } = source {
            if !self
                .windows()
                .await?
                .iter()
                .any(|window| &window.stable_id == id)
            {
                return Err(Error::Config(
                    "The selected window is no longer visible".into(),
                ));
            }
        } else {
            self.ensure_overlays_clear().await?;
        }
        let directory = self.destination().await;
        fs::create_dir_all(&directory)?;
        let stamp = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .map_err(|error| Error::Config(error.to_string()))?;
        let stem = format!(
            "Screenshot-{}-{:09}-{}",
            stamp.as_secs(),
            stamp.subsec_nanos(),
            std::process::id()
        );
        let destination = directory.join(format!("{stem}.png"));
        let partial_path = directory.join(format!(".{stem}.part"));
        let file = OpenOptions::new()
            .create_new(true)
            .write(true)
            .mode(0o600)
            .open(&partial_path)?;
        let temporary = PartialImage(partial_path);
        let mut command = Command::new("grim");
        match source {
            CaptureSource::Area {
                x,
                y,
                width,
                height,
            } => {
                command.args(["-g", &format!("{x},{y} {width}x{height}")]);
            }
            _ => {
                command.args(source.grim_args()?);
            }
        }
        command.args(["-t", "png", "-"]).stdout(file);
        Self::status(command, "grim").await?;
        if fs::metadata(&temporary.0)?.len() < 8 {
            return Err(Error::Config(
                "The compositor returned an empty screenshot".into(),
            ));
        }
        fs::rename(&temporary.0, &destination)?;
        let copied = Self::copy(&destination).await.is_ok();
        Ok((destination, copied))
    }

    async fn copy(path: &Path) -> Result<()> {
        let mut command = Command::new("wl-copy");
        command
            .args(["--type", "image/png"])
            .stdin(File::open(path)?)
            .stdout(Stdio::null());
        Self::status(command, "wl-copy").await
    }

    async fn status(mut command: Command, program: &str) -> Result<()> {
        command.kill_on_drop(true).stderr(Stdio::null());
        let status = tokio::time::timeout(DEADLINE, command.status())
            .await
            .map_err(|_| Error::Config(format!("{program} timed out")))?
            .map_err(|error| Error::Config(format!("{program} could not start: {error}")))?;
        if status.success() {
            Ok(())
        } else {
            Err(Error::Config(format!(
                "{program} could not capture the requested source"
            )))
        }
    }
}

struct PartialImage(PathBuf);

impl Drop for PartialImage {
    fn drop(&mut self) {
        let _ = fs::remove_file(&self.0);
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    #[test]
    fn inactive_workspaces_cannot_supply_overlapping_capture_targets() {
        let monitor = json!({
            "id": 1, "activeWorkspace": {"id": 1026}, "specialWorkspace": {"id": -99}
        });
        let window = |id, workspace, pinned| {
            json!({
                "stableId": id, "at": [1930, 10], "size": [1900, 1060],
                "monitor": 1, "workspace": {"id": workspace}, "visible": true,
                "mapped": true, "hidden": false, "floating": true, "fullscreen": 0, "pinned": pinned
            })
        };
        let windows = [
            window("a", 1026, false),
            window("b", -99, false),
            window("c", 2, false),
            window("d", 2, true),
        ];
        let snapshot = format!("{}\n{}", json!([monitor]), json!(windows));
        let targets = DesktopCapture::selectable_windows(snapshot.as_bytes()).unwrap();
        let ids: Vec<_> = targets
            .iter()
            .map(|window| window.stable_id.as_str())
            .collect();
        assert_eq!(ids, ["d", "b", "a"]);
    }

    #[test]
    fn validates_logical_regions_and_native_window_ids() {
        let region = json!({"mode":"area","x":-32,"y":-8,"width":640,"height":480});
        let source: CaptureSource = serde_json::from_value(region.clone()).unwrap();
        assert!(source.validate().is_ok());
        let mut empty = region;
        empty["width"] = json!(0);
        let source: CaptureSource = serde_json::from_value(empty).unwrap();
        assert!(source.validate().is_err());

        let native_window = CaptureSource::Window {
            id: "18000004".into(),
        };
        assert_eq!(native_window.grim_args().unwrap(), ["-T", "18000004"]);
        let invalid_window = CaptureSource::Window {
            id: "address:0x18000004".into(),
        };
        assert!(invalid_window.validate().is_err());
    }
}
