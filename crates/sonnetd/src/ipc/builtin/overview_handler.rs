use crate::{
    Error, Result,
    config::SettingsStore,
    core::{AppCatalog, IslandService, IslandState},
    ipc::{Handler, arity, handler::Reply},
    services::desktop_controls::run_bounded,
};
use serde::{Deserialize, Serialize};
use serde_json::{Value, json};
use std::{fs, os::unix::fs::DirBuilderExt, path::PathBuf, rc::Rc};

#[derive(Deserialize)]
struct Workspace {
    id: i64,
    name: String,
    #[serde(default)]
    monitor: String,
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct Monitor {
    name: String,
    id: i64,
    width: f64,
    height: f64,
    x: f64,
    y: f64,
    scale: f64,
    transform: u8,
    focused: bool,
    active_workspace: Workspace,
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct Client {
    address: String,
    pid: u32,
    workspace: Workspace,
    monitor: i64,
    at: [f64; 2],
    size: [f64; 2],
    class: String,
    initial_class: String,
    title: String,
    mapped: bool,
    hidden: bool,
    floating: bool,
    fullscreen: u8,
    #[serde(default, rename = "focusHistoryID", alias = "focusHistoryId")]
    focus_history_id: Option<i32>,
}

#[derive(Serialize)]
struct Card {
    id: i64,
    label: String,
    windows: Vec<Window>,
}

#[derive(Serialize)]
struct Window {
    address: String,
    title: String,
    icon: String,
    x: f64,
    y: f64,
    width: f64,
    height: f64,
    focused: bool,
    cache_path: Option<String>,
    cached: bool,
}

/// Provides bounded compositor snapshots and address-based workspace actions.
pub(crate) struct OverviewHandler {
    island: Rc<IslandService>,
    settings: Rc<SettingsStore>,
    cache_dir: PathBuf,
}

impl OverviewHandler {
    pub(crate) fn new(
        island: Rc<IslandService>,
        settings: Rc<SettingsStore>,
        runtime: PathBuf,
    ) -> Self {
        Self {
            island,
            settings,
            cache_dir: runtime.join(format!("sonnet-overview-{}", std::process::id())),
        }
    }

    async fn snapshot(&self, output: &str) -> Result<Value> {
        let data = run_bounded(
            "hyprctl",
            &["-j", "--batch", "monitors ; workspaces ; clients"],
            1024 * 1024,
        )
        .await
        .ok_or_else(|| Error::Config("Hyprland workspace data is unavailable".into()))?;
        let mut json = serde_json::Deserializer::from_str(&data);
        let monitors = Vec::<Monitor>::deserialize(&mut json)?;
        let workspaces = Vec::<Workspace>::deserialize(&mut json)?;
        let mut clients = Vec::<Client>::deserialize(&mut json)?;
        json.end()?;
        let monitor = monitors
            .iter()
            .find(|m| m.name == output)
            .or_else(|| monitors.iter().find(|m| m.focused))
            .ok_or_else(|| Error::Config("No monitor is available".into()))?;
        let (wide, tall) = if monitor.transform % 2 == 1 {
            (monitor.height, monitor.width)
        } else {
            (monitor.width, monitor.height)
        };
        let width = wide / monitor.scale;
        let height = tall / monitor.scale;
        if !(width.is_finite() && height.is_finite() && width > 0.0 && height > 0.0) {
            return Err(Error::Config("Invalid monitor dimensions".into()));
        }

        let count = self.settings.number("overview.count", 10) as usize;
        let mut regular: Vec<_> = workspaces
            .iter()
            .filter(|w| w.id > 0 && w.monitor == monitor.name)
            .collect();
        regular.sort_by_key(|w| w.id);
        let mut cards: Vec<Card> = regular
            .iter()
            .enumerate()
            .filter(|(index, w)| {
                *index < count
                    || w.id == monitor.active_workspace.id
                    || clients.iter().any(|c| c.mapped && c.workspace.id == w.id)
            })
            .map(|(_, w)| Card {
                id: w.id,
                label: w.name.chars().take(24).collect(),
                windows: Vec::new(),
            })
            .collect();
        // Existing per-monitor workspace IDs take priority. Free numeric IDs fill missing slots.
        for id in 1.. {
            if cards.len() >= count {
                break;
            }
            if !workspaces.iter().any(|w| w.id == id) {
                cards.push(Card {
                    id,
                    label: id.to_string(),
                    windows: Vec::new(),
                });
            }
        }
        let cache = fs::DirBuilder::new()
            .mode(0o700)
            .create(&self.cache_dir)
            .is_ok()
            || fs::symlink_metadata(&self.cache_dir).is_ok_and(|entry| entry.is_dir());
        if cache && let Ok(entries) = fs::read_dir(&self.cache_dir) {
            for entry in entries.flatten() {
                if !clients.iter().any(|c| {
                    valid_address(&c.address)
                        && entry.file_name() == std::ffi::OsStr::new(&cache_name(c))
                }) {
                    let _ = fs::remove_file(entry.path());
                }
            }
        }

        let mut catalog = AppCatalog::new();
        catalog.refresh();
        clients.reverse();
        clients.sort_by_key(|c| {
            (
                c.fullscreen & 2 != 0,
                c.floating,
                c.focus_history_id == Some(0),
            )
        });
        for client in clients.into_iter().filter(|c| {
            c.monitor == monitor.id
                && c.mapped
                && !c.hidden
                && valid_address(&c.address)
                && c.size.iter().all(|size| *size > 0.0)
        }) {
            let Some(card) = cards.iter_mut().find(|w| w.id == client.workspace.id) else {
                continue;
            };
            let app = catalog
                .for_window_class(&client.class)
                .or_else(|| catalog.for_window_class(&client.initial_class));
            let icon = app.map_or_else(String::new, |app| app.icon.chars().take(256).collect());
            let path = cache.then(|| self.cache_dir.join(cache_name(&client)));
            let cached = path.as_ref().is_some_and(|path| path.is_file());
            let fullscreen = client.fullscreen == 2 || client.fullscreen == 3;
            card.windows.push(Window {
                address: client.address,
                title: client
                    .title
                    .chars()
                    .filter(|c| !c.is_control())
                    .take(200)
                    .collect(),
                icon,
                x: if fullscreen {
                    0.0
                } else {
                    (client.at[0] - monitor.x) / width
                },
                y: if fullscreen {
                    0.0
                } else {
                    (client.at[1] - monitor.y) / height
                },
                width: if fullscreen {
                    1.0
                } else {
                    client.size[0] / width
                },
                height: if fullscreen {
                    1.0
                } else {
                    client.size[1] / height
                },
                focused: client.focus_history_id == Some(0),
                cache_path: path.map(|path| path.to_string_lossy().into_owned()),
                cached,
            });
        }
        Ok(json!({"output": monitor.name, "aspect": width / height,
            "active": monitor.active_workspace.id, "cards": cards}))
    }

    async fn action(&self, name: &str, args: &[Value]) -> Result<Value> {
        if self.island.get() != IslandState::Overview {
            return Err(Error::InvalidArgs("Workspace overview is closed".into()));
        }
        let revision = self.island.revision();
        let address = |index: usize| {
            args.get(index)
                .and_then(Value::as_str)
                .filter(|s| valid_address(s))
                .ok_or_else(|| Error::InvalidArgs("Expected a window address".into()))
        };
        let workspace = |index: usize| {
            args.get(index)
                .and_then(Value::as_u64)
                .filter(|id| (1..u32::MAX as u64).contains(id))
                .ok_or_else(|| Error::InvalidArgs("Expected a regular workspace ID".into()))
        };
        let dispatch = match name {
            "snapshot" => {
                arity(args, 1)?;
                let output = args[0]
                    .as_str()
                    .filter(|s| s.len() <= 128)
                    .ok_or_else(|| Error::InvalidArgs("Expected a monitor name".into()))?;
                return self.snapshot(output).await;
            }
            "switch" | "scroll" => {
                arity(args, 1)?;
                format!("hl.dsp.focus({{ workspace = {} }})", workspace(0)?)
            }
            "focus" => {
                arity(args, 1)?;
                format!("hl.dsp.focus({{ window = \"address:{}\" }})", address(0)?)
            }
            "close-window" => {
                arity(args, 1)?;
                format!(
                    "hl.dsp.window.close({{ window = \"address:{}\" }})",
                    address(0)?
                )
            }
            "move" => {
                arity(args, 2)?;
                format!(
                    "hl.dsp.window.move({{ window = \"address:{}\", workspace = {}, follow = false }})",
                    address(0)?,
                    workspace(1)?
                )
            }
            _ => return Err(Error::UnknownFunction(name.into())),
        };
        if run_bounded("hyprctl", &["dispatch", &dispatch], 4096)
            .await
            .as_deref()
            != Some("ok")
        {
            return Err(Error::Config(
                "Hyprland could not complete the workspace action".into(),
            ));
        }
        if matches!(name, "switch" | "focus") && self.island.revision() == revision {
            self.island.set(IslandState::Collapsed);
        }
        Ok(Value::Null)
    }
}

pub(super) fn valid_address(address: &str) -> bool {
    address.strip_prefix("0x").is_some_and(|hex| {
        !hex.is_empty() && hex.len() <= 16 && hex.bytes().all(|byte| byte.is_ascii_hexdigit())
    })
}

fn cache_name(client: &Client) -> String {
    format!("{}-{}.png", client.pid, client.address)
}

impl Drop for OverviewHandler {
    fn drop(&mut self) {
        let _ = fs::remove_dir_all(&self.cache_dir);
    }
}

impl Handler for OverviewHandler {
    fn call(&self, name: &str, args: &[Value]) -> Result<Value> {
        arity(args, 0)?;
        let open = match name {
            "open" => true,
            "close" => false,
            "toggle" => self.island.get() != IslandState::Overview,
            _ => return Err(Error::UnknownFunction(name.into())),
        };
        if open {
            self.island.set(IslandState::Overview);
        } else if self.island.get() == IslandState::Overview {
            self.island.set(IslandState::Collapsed);
        }
        Ok(json!(self.island.get()))
    }

    fn deferred<'a>(&'a self, name: &'a str, args: &'a [Value]) -> Option<Reply<'a>> {
        (!matches!(name, "open" | "close" | "toggle"))
            .then(|| Box::pin(self.action(name, args)) as Reply<'a>)
    }

    fn functions(&self) -> Vec<String> {
        [
            "open",
            "close",
            "toggle",
            "snapshot",
            "switch",
            "scroll",
            "focus",
            "move",
            "close-window",
        ]
        .map(String::from)
        .into()
    }
}
