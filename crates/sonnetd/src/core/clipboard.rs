use super::{DomainEvent, IslandService, IslandState};
use crate::{Error, Result, config::SettingsStore};
use serde::Serialize;
use serde_json::{Value, json};
use std::{
    cell::RefCell,
    collections::HashMap,
    fs::{self, OpenOptions},
    io::{ErrorKind, Write},
    os::unix::fs::OpenOptionsExt,
    path::PathBuf,
    process::Stdio,
    rc::Rc,
    time::{Duration, SystemTime, UNIX_EPOCH},
};
use tokio::{
    io::{AsyncReadExt, AsyncWriteExt},
    process::Command,
    sync::Semaphore,
};

const TIMEOUT: Duration = Duration::from_secs(4);
const MAX_HISTORY: usize = 100;
const MAX_ITEM_BYTES: usize = 32 * 1024 * 1024;
const MAX_PREVIEW_BYTES: usize = 2 * MAX_ITEM_BYTES;
const MAX_PREVIEWS: usize = 12;

#[derive(Serialize)]
struct Entry<'a> {
    id: &'a str,
    kind: &'static str,
    label: &'a str,
    detail: &'a str,
}

/// Reads the existing cliphist store on demand and serves private image previews to visible history rows.
pub struct ClipboardService {
    history: PathBuf,
    runtime: PathBuf,
    island: Rc<IslandService>,
    settings: Rc<SettingsStore>,
    jobs: Semaphore,
    previews: RefCell<HashMap<u64, Preview>>,
}

impl ClipboardService {
    pub fn new(
        history: PathBuf,
        runtime: PathBuf,
        island: Rc<IslandService>,
        settings: Rc<SettingsStore>,
    ) -> Self {
        Self {
            history,
            runtime,
            island,
            settings,
            jobs: Semaphore::new(4),
            previews: RefCell::new(HashMap::new()),
        }
    }

    pub fn toggle(&self) -> Result<()> {
        self.require_enabled()?;
        self.island
            .set(if self.island.get() == IslandState::Clipboard {
                IslandState::Collapsed
            } else {
                IslandState::Clipboard
            });
        Ok(())
    }

    pub fn handle_event(&self, event: &DomainEvent) {
        if matches!(event, DomainEvent::SettingsChanged(_)) && self.require_enabled().is_err() {
            self.previews.borrow_mut().clear();
            if self.island.get() == IslandState::Clipboard {
                self.island.set(IslandState::Collapsed);
            }
        }
        if matches!(event, DomainEvent::IslandChanged(_))
            && self.island.get() != IslandState::Clipboard
        {
            self.previews.borrow_mut().clear();
        }
    }

    pub fn release_preview(&self, id: u64) {
        self.previews.borrow_mut().remove(&id);
    }

    pub async fn list(&self, category: &str) -> Result<Value> {
        self.require_enabled()?;
        if !matches!(category, "all" | "text" | "image") {
            return Err(Error::InvalidArgs("Expected all, text or image".into()));
        }
        if let Err(error) = self.history.metadata() {
            return if error.kind() == ErrorKind::NotFound {
                Ok(json!([]))
            } else {
                Err(error.into())
            };
        }
        let _job = self.acquire()?;
        let mut command = self.cliphist();
        command.args(["-preview-width", "96", "list"]);
        let data = Self::run(command, "cliphist", None, 1024 * 1024).await?;
        self.require_enabled()?;
        let text = String::from_utf8_lossy(&data);
        let entries: Vec<_> = text
            .lines()
            .filter_map(Self::entry)
            .filter(|entry| category == "all" || entry.kind == category)
            .take(MAX_HISTORY)
            .collect();
        Ok(json!(entries))
    }

    fn entry(line: &str) -> Option<Entry<'_>> {
        let (id, label) = line.split_once('\t')?;
        id.parse::<u64>().ok()?;
        let image = label
            .strip_prefix("[[ binary data ")
            .and_then(|label| label.strip_suffix(" ]]"))
            .and_then(|label| {
                let (info, dimensions) = label.rsplit_once(' ')?;
                let (width, height) = dimensions.split_once('x')?;
                width.parse::<u32>().ok()?;
                height.parse::<u32>().ok()?;
                let (_, format) = info.rsplit_once(' ')?;
                matches!(format, "png" | "jpeg" | "gif" | "bmp" | "tiff" | "webp")
                    .then_some((format, dimensions))
            });
        Some(match image {
            Some((format, dimensions)) => Entry {
                id,
                kind: "image",
                label: format,
                detail: dimensions,
            },
            None if label.chars().any(char::is_control) => return None,
            None => Entry {
                id,
                kind: "text",
                label,
                detail: "",
            },
        })
    }

    pub async fn preview(&self, id: u64) -> Result<Value> {
        self.require_enabled()?;
        if self.island.get() != IslandState::Clipboard {
            return Err(Error::InvalidArgs(
                "Open the clipboard picker to preview images".into(),
            ));
        }
        if let Some(preview) = self.previews.borrow().get(&id) {
            return Ok(json!({"path": preview.path}));
        }
        let _job = self.acquire()?;
        let revision = self.island.revision();
        let data = self.decode(id).await?;
        self.require_enabled()?;
        let mime = image_mime(&data)
            .ok_or_else(|| Error::InvalidArgs("This item has no image preview".into()))?;
        if self.island.revision() != revision {
            return Err(Error::InvalidArgs("Clipboard picker changed".into()));
        }
        let mut previews = self.previews.borrow_mut();
        if let Some(preview) = previews.get(&id) {
            return Ok(json!({"path": preview.path}));
        }
        let retained_bytes: usize = previews.values().map(|preview| preview.bytes).sum();
        if previews.len() >= MAX_PREVIEWS || retained_bytes + data.len() > MAX_PREVIEW_BYTES {
            return Err(Error::Config(
                "Clipboard previews reached their size limit".into(),
            ));
        }

        let stamp = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .map_err(|_| Error::Config("System clock is unavailable".into()))?
            .as_nanos();
        let extension = mime.trim_start_matches("image/");
        let path = self
            .runtime
            .join(format!("sonnet-clip-{stamp}-{id}.{extension}"));
        let mut file = OpenOptions::new()
            .write(true)
            .create_new(true)
            .mode(0o600)
            .open(&path)?;
        let preview = Preview {
            path,
            bytes: data.len(),
        };
        file.write_all(&data)?;
        let result = json!({"path": preview.path});
        previews.insert(id, preview);
        Ok(result)
    }

    pub async fn copy(&self, id: u64) -> Result<Value> {
        self.require_enabled()?;
        let _job = self.acquire()?;
        let data = self.decode(id).await?;
        self.require_enabled()?;
        let mime = image_mime(&data).unwrap_or_else(|| {
            if std::str::from_utf8(&data).is_ok() && !data.contains(&0) {
                "text/plain;charset=utf-8"
            } else {
                "application/octet-stream"
            }
        });
        let mut command = Command::new("wl-copy");
        command.args(["--type", mime]);
        Self::run(command, "wl-copy", Some(&data), 0).await?;
        Ok(Value::Null)
    }

    fn acquire(&self) -> Result<tokio::sync::SemaphorePermit<'_>> {
        self.jobs
            .try_acquire()
            .map_err(|_| Error::Config("Clipboard is busy".into()))
    }

    fn require_enabled(&self) -> Result<()> {
        if self.settings.flag("clipboard.enabled", true) {
            Ok(())
        } else {
            Err(Error::InvalidArgs("Clipboard history is disabled".into()))
        }
    }

    fn cliphist(&self) -> Command {
        let mut command = Command::new("cliphist");
        command
            .args(["-config-path", "/dev/null", "-db-path"])
            .arg(&self.history);
        command
    }

    async fn decode(&self, id: u64) -> Result<Vec<u8>> {
        let mut command = self.cliphist();
        command.arg("decode");
        Self::run(
            command,
            "cliphist",
            Some(id.to_string().as_bytes()),
            MAX_ITEM_BYTES,
        )
        .await
    }

    async fn run(
        mut command: Command,
        program: &str,
        input: Option<&[u8]>,
        limit: usize,
    ) -> Result<Vec<u8>> {
        command
            .kill_on_drop(true)
            .stdin(if input.is_some() {
                Stdio::piped()
            } else {
                Stdio::null()
            })
            .stdout(if limit > 0 {
                Stdio::piped()
            } else {
                Stdio::null()
            })
            .stderr(Stdio::null());
        let mut child = command
            .spawn()
            .map_err(|error| Error::Config(format!("Could not start {program}: {error}")))?;
        let stdout = child.stdout.take();
        let mut stdin = child.stdin.take();
        tokio::time::timeout(TIMEOUT, async {
            let write = async {
                if let (Some(mut pipe), Some(data)) = (stdin.take(), input) {
                    pipe.write_all(data).await?;
                }
                Ok::<_, Error>(())
            };
            let read = async {
                let mut bytes = Vec::new();
                if let Some(output) = stdout {
                    output
                        .take(limit as u64 + 1)
                        .read_to_end(&mut bytes)
                        .await?;
                }
                if bytes.len() > limit {
                    return Err(Error::Config(
                        "Clipboard item exceeds the supported size".into(),
                    ));
                }
                Ok(bytes)
            };
            let ((), bytes) = tokio::try_join!(write, read)?;
            if child.wait().await?.success() {
                Ok(bytes)
            } else {
                Err(Error::Config(format!(
                    "{program} could not read or restore the clipboard item"
                )))
            }
        })
        .await
        .map_err(|_| Error::Config(format!("{program} timed out")))?
    }
}

fn image_mime(bytes: &[u8]) -> Option<&'static str> {
    match bytes {
        [137, b'P', b'N', b'G', 13, 10, 26, 10, ..] => Some("image/png"),
        [255, 216, 255, ..] => Some("image/jpeg"),
        [b'G', b'I', b'F', b'8', b'7' | b'9', b'a', ..] => Some("image/gif"),
        [b'B', b'M', ..] => Some("image/bmp"),
        [b'I', b'I', 42, 0, ..] | [b'M', b'M', 0, 42, ..] => Some("image/tiff"),
        [
            b'R',
            b'I',
            b'F',
            b'F',
            _,
            _,
            _,
            _,
            b'W',
            b'E',
            b'B',
            b'P',
            ..,
        ] => Some("image/webp"),
        _ => None,
    }
}

struct Preview {
    path: PathBuf,
    bytes: usize,
}
impl Drop for Preview {
    fn drop(&mut self) {
        let _ = fs::remove_file(&self.path);
    }
}
