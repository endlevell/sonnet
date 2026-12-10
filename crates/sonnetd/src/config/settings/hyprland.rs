use super::{
    keybinds,
    store::{SettingsStore, atomic_write},
};
use crate::{
    Error, Result,
    core::{DomainEvent, EventBus, Service},
};
use serde_json::{Map, Value, json};
use std::{
    cell::{Cell, RefCell},
    fs, io,
    path::{Path, PathBuf},
    rc::Rc,
    time::Duration,
};
use tokio::{
    process::Command,
    task::JoinHandle,
    time::{Instant, sleep_until, timeout},
};

const PREFIX: &str = "hyprland.";
const INCLUDE: &str = "require(\"config.sonnet-generated\")";
const APPLY_INTERVAL: Duration = Duration::from_millis(160);
const OPTIONS: &[(&str, &str)] = &[
    ("gapsIn", "general:gaps_in"),
    ("gapsOut", "general:gaps_out"),
    ("borderSize", "general:border_size"),
    ("rounding", "decoration:rounding"),
    ("blur", "decoration:blur:enabled"),
    ("blurSize", "decoration:blur:size"),
    ("blurPasses", "decoration:blur:passes"),
    ("shadows", "decoration:shadow:enabled"),
    ("animations", "animations:enabled"),
    ("inactiveOpacity", "decoration:inactive_opacity"),
    ("followMouse", "input:follow_mouse"),
    ("repeatRate", "input:repeat_rate"),
    ("repeatDelay", "input:repeat_delay"),
    ("keyboardLayout", "input:kb_layout"),
];

#[derive(Default)]
struct Status {
    available: bool,
    error: Option<String>,
    defaults: Map<String, Value>,
}

/// Applies validated Sonnet overrides to one native Hyprland Lua session.
pub struct HyprlandSettings {
    root: PathBuf,
    store: Rc<SettingsStore>,
    bus: Rc<EventBus>,
    status: RefCell<Status>,
    applying: Cell<bool>,
}

impl HyprlandSettings {
    pub fn new(root: PathBuf, store: Rc<SettingsStore>, bus: Rc<EventBus>) -> Self {
        Self {
            root,
            store,
            bus,
            status: RefCell::new(Status::default()),
            applying: Cell::new(false),
        }
    }

    pub fn status(&self) -> Value {
        let status = self.status.borrow();
        json!({"available": status.available, "error": status.error, "defaults": status.defaults})
    }

    pub async fn keybinds(&self) -> Result<Value> {
        let mut rows = read_keybinds().await?;
        let overrides = self
            .store
            .values(PREFIX)
            .remove("keybinds")
            .unwrap_or(json!({}));
        for row in &mut rows {
            if row["submap"] == ""
                && let Some(chord) = row["chord"].as_str()
            {
                let custom = overrides.get(chord).cloned();
                row["custom"] = json!(custom.is_some());
                row["binding"] = custom.unwrap_or(Value::Null);
            }
        }
        for (chord, binding) in overrides.as_object().into_iter().flatten() {
            if binding["action"] == "disabled" {
                rows.push(json!({"chord": chord, "display": chord, "description": binding["description"],
                                 "editable": true, "custom": true, "binding": binding, "disabled": true}));
            }
        }
        Ok(
            json!({"rows": rows, "actions": keybinds::catalog(), "available": self.status.borrow().available}),
        )
    }

    pub async fn edit_keybind(&self, request: &Value) -> Result<Value> {
        let invalid = |message: &str| Error::InvalidArgs(message.into());
        if !self.status.borrow().available || !self.store.disk_healthy() {
            return Err(Error::Config("Hyprland settings are unavailable.".into()));
        }
        let operation = request["operation"].as_str().unwrap_or_default();
        let original = request["original"]
            .as_str()
            .filter(|s| !s.is_empty())
            .map(|s| keybinds::chord(s).ok_or_else(|| invalid("Unsupported shortcut.")))
            .transpose()?;
        let rows = read_keybinds().await?;
        if self.applying.get() {
            return Err(invalid("Wait for the previous Hyprland change to apply."));
        }
        let mut values = self
            .store
            .values(PREFIX)
            .remove("keybinds")
            .and_then(|value| value.as_object().cloned())
            .unwrap_or_default();
        let applied = generated_values(&self.path())?;
        if applied
            .get("keybinds")
            .and_then(Value::as_object)
            .into_iter()
            .flatten()
            .ne(values.iter())
        {
            return Err(invalid("Wait for the previous shortcut change to apply."));
        }
        let target = if operation == "save" {
            Some(
                keybinds::chord(request["chord"].as_str().unwrap_or_default())
                    .ok_or_else(|| invalid("Enter a key such as SUPER + SHIFT + K."))?,
            )
        } else {
            None
        };
        let mut inherited = false;
        if let Some(old) = &original {
            let existing = rows
                .iter()
                .find(|row| row["chord"] == old.as_str() && row["editable"] == true);
            if rows
                .iter()
                .any(|row| row["chord"] == old.as_str() && row["editable"] != true)
            {
                return Err(invalid("This key is also used by a Hyprland submap."));
            }
            if !values.contains_key(old) && existing.is_none() {
                return Err(invalid("This shortcut changed. Refresh the list."));
            }
            let previous = values.remove(old);
            inherited = previous
                .as_ref()
                .is_none_or(|item| item["inherited"] == true);
            if operation == "restore" && previous.is_none() {
                return Err(invalid("This shortcut has no override to restore."));
            }
            if inherited
                && (operation == "delete" || operation == "save" && target.as_ref() != Some(old))
            {
                let description = previous
                    .as_ref()
                    .and_then(|entry| entry["description"].as_str())
                    .or_else(|| existing.and_then(|row| row["description"].as_str()))
                    .unwrap_or_default();
                values.insert(old.clone(), json!({"action": "disabled", "argument": "", "description":description, "inherited": true}));
            }
        }
        match (operation, target) {
            ("save", Some(chord)) => {
                let same_shortcut = original.as_ref() == Some(&chord);
                if !same_shortcut
                    && (values.contains_key(&chord)
                        || rows.iter().any(|row| row["chord"] == chord.as_str()))
                {
                    return Err(invalid(
                        "That shortcut is already in use. Edit its binding or choose another key.",
                    ));
                }
                if request["action"] == "disabled" {
                    return Err(invalid("Choose an action for this shortcut."));
                }
                values.insert(chord, json!({
                    "action": request["action"], "argument": request["argument"],
                    "description": request["description"], "inherited": same_shortcut && inherited
                }));
            }
            ("delete" | "restore", None) if original.is_some() => (),
            _ => return Err(invalid("Unknown shortcut operation.")),
        }
        let normalized = keybinds::normalize(&Value::Object(values), false).ok_or_else(|| invalid(
                "Check the action and its argument. Commands need text and workspaces need a number from 1 to 999.",
            ))?;
        if applied
            .get("keybinds")
            .and_then(Value::as_object)
            .into_iter()
            .flatten()
            .eq(normalized.as_object().into_iter().flatten())
        {
            return Ok(Value::Bool(false));
        }
        self.store
            .set(&json!({"hyprland.keybinds": normalized}), false)?;
        Ok(Value::Bool(true))
    }

    fn publish(&self, error: Option<String>) {
        self.status.borrow_mut().error = error;
        self.bus
            .publish(DomainEvent::HyprlandSettingsChanged(self.status()));
    }

    fn path(&self) -> PathBuf {
        self.root.join("config/sonnet-generated.lua")
    }

    async fn run(&self) {
        if let Err(error) = self.watch().await {
            self.publish(Some(error.to_string()));
        }
    }

    async fn watch(&self) -> Result<()> {
        let mut events = self.bus.subscribe();
        if std::env::var_os("HYPRLAND_INSTANCE_SIGNATURE").is_none() {
            return Err(Error::Config(
                "Start Sonnet inside the Hyprland session to edit compositor settings.".into(),
            ));
        }
        if !fs::read_to_string(self.root.join("hyprland.lua"))?.contains(INCLUDE) {
            return Err(Error::Config(
                "The Hyprland Lua config needs the Sonnet generated-file include.".into(),
            ));
        }
        let version = ctl(&["version"]).await?;
        checked(&["eval", "return true"]).await.map_err(|error| {
            Error::Config(format!(
                "Sonnet requires native Lua Hyprland settings. {}. {error}",
                version.lines().next().unwrap_or("Unknown version")
            ))
        })?;

        let path = self.path();
        let mut applied = generated_values(&path)?;
        self.read_defaults(&applied).await;
        self.status.borrow_mut().available = true;
        self.publish(config_errors().await.err().map(|error| error.to_string()));

        let mut deadline = (applied != self.store.values(PREFIX)).then(Instant::now);
        loop {
            tokio::select! {
                event = events.recv() => {
                    if event.is_ok_and(|event| matches!(*event, DomainEvent::SettingsChanged(_))) &&
                        applied != self.store.values(PREFIX)
                    {
                        deadline.get_or_insert_with(|| Instant::now() + APPLY_INTERVAL);
                    }
                }
                () = async {
                    match deadline {
                        Some(at) => sleep_until(at).await,
                        None => std::future::pending().await,
                    }
                } => {
                    deadline = None;
                    let wanted = self.store.values(PREFIX);
                    if wanted == applied || !self.store.disk_healthy() { continue; }
                    self.applying.set(true);
                    let result = self.apply(&path, &applied, &wanted).await;
                    self.applying.set(false);
                    match result {
                        Ok(()) => {
                            let removed = applied.keys().any(|key| !wanted.contains_key(key));
                            applied = wanted;
                            if removed { self.read_defaults(&applied).await; }
                            self.publish(None);
                        }
                        Err(error) => {
                            self.store.restore_hyprland(&wanted, &applied);
                            self.publish(Some(error.to_string()));
                        }
                    }
                    if self.store.values(PREFIX) != applied {
                        deadline.get_or_insert_with(|| Instant::now() + APPLY_INTERVAL);
                    }
                }
            }
        }
    }

    async fn read_defaults(&self, applied: &Map<String, Value>) {
        let mut defaults = self.status.borrow().defaults.clone();
        for &(key, option) in OPTIONS {
            if applied.contains_key(key) {
                continue;
            }
            if let Ok(output) = ctl(&["-j", "getoption", option]).await
                && let Ok(value) = serde_json::from_str::<Value>(&output)
                && let Some(value) = option_value(&value, key)
            {
                defaults.insert(format!("{PREFIX}{key}"), value);
            }
        }
        self.status.borrow_mut().defaults = defaults;
    }

    async fn apply(
        &self,
        path: &Path,
        applied: &Map<String, Value>,
        wanted: &Map<String, Value>,
    ) -> Result<()> {
        config_errors().await?;
        let previous = fs::read(path)?;
        let body = generated_source(wanted);
        let shortcuts_changed = applied.get("keybinds") != wanted.get("keybinds");
        let removed = applied.keys().any(|key| !wanted.contains_key(key));
        let shortcuts = wanted.get("keybinds").and_then(Value::as_object);
        if shortcuts_changed && let Some(shortcuts) = shortcuts {
            let rows = read_keybinds().await?;
            if let Some(chord) = rows.iter().find_map(|row| {
                let chord = row["chord"].as_str()?;
                (row["editable"] != true && shortcuts.contains_key(chord)).then_some(chord)
            }) {
                return Err(Error::Config(format!(
                    "{chord} is also used by a Hyprland submap."
                )));
            }
        }
        let result = async {
            if removed || shortcuts_changed {
                // Reload reveals the underlying handwritten values and asymmetric gaps.
                atomic_write(path, body.as_bytes())?;
                checked(&["reload", "config-only"]).await?;
                config_errors().await?;
                if shortcuts_changed {
                    let rows = read_keybinds().await?;
                    for (chord, binding) in shortcuts.into_iter().flatten() {
                        let count = rows
                            .iter()
                            .filter(|row| row["chord"] == chord.as_str() && row["editable"] == true)
                            .count();
                        if count != usize::from(binding["action"] != "disabled") {
                            return Err(Error::Config(format!(
                                "Could not replace {chord} in the active Hyprland configuration."
                            )));
                        }
                    }
                }
            } else {
                let changed = wanted
                    .iter()
                    .filter(|(key, value)| applied.get(*key) != Some(*value))
                    .map(|(key, value)| (key.clone(), value.clone()))
                    .collect();
                // Validate the live options before replacing the known-good startup file.
                checked(&["eval", &config_source(&changed)]).await?;
                config_errors().await?;
                atomic_write(path, body.as_bytes())?;
            }
            Ok::<_, Error>(())
        }
        .await;
        if let Err(error) = result {
            let recovery = async {
                if fs::read(path)? != previous {
                    atomic_write(path, &previous)?;
                }
                checked(&["reload", "config-only"]).await?;
                config_errors().await
            }
            .await;
            return Err(Error::Config(match recovery {
                Ok(()) => {
                    format!("Hyprland rejected the change. Previous settings restored. {error}")
                }
                Err(recovery) => {
                    format!("Hyprland rejected the change: {error}. Restore failed: {recovery}")
                }
            }));
        }
        Ok(())
    }
}

/// Installs the event-driven compositor settings worker into the daemon lifecycle.
pub struct HyprlandSettingsWorker {
    service: Rc<HyprlandSettings>,
    task: Option<JoinHandle<()>>,
}

impl HyprlandSettingsWorker {
    pub fn new(service: Rc<HyprlandSettings>) -> Self {
        Self {
            service,
            task: None,
        }
    }
}

impl Service for HyprlandSettingsWorker {
    fn start(&mut self) -> Result<()> {
        let service = self.service.clone();
        self.task = Some(tokio::task::spawn_local(async move { service.run().await }));
        Ok(())
    }

    fn stop(&mut self) {
        if let Some(task) = self.task.take() {
            task.abort();
        }
    }
}

fn generated_values(path: &Path) -> Result<Map<String, Value>> {
    let file = fs::read_to_string(path)?;
    let header = file
        .lines()
        .nth(1)
        .and_then(|line| line.strip_prefix("-- settings: "))
        .ok_or_else(|| {
            Error::Config("Sonnet could not read the generated Hyprland settings header.".into())
        })?;
    Ok(serde_json::from_str(header)?)
}

fn option_value(value: &Value, key: &str) -> Option<Value> {
    match key {
        "gapsIn" | "gapsOut" => value["css"]
            .as_str()?
            .split_whitespace()
            .next()?
            .parse::<u32>()
            .ok()
            .map(|n| json!(n)),
        "followMouse" => value["int"].as_i64().map(|n| json!(n != 0)),
        _ => ["bool", "int", "float", "str"]
            .iter()
            .find_map(|name| value.get(name).cloned()),
    }
}

fn generated_source(values: &Map<String, Value>) -> String {
    format!(
        "-- Managed by Sonnet Settings.\n-- settings: {}\n{}\n{}\n{}",
        Value::Object(values.clone()),
        config_source(values),
        include_str!("shortcut.lua"),
        keybinds::source(values.get("keybinds"))
    )
}

fn config_source(values: &Map<String, Value>) -> String {
    let mut tables = Map::new();
    for &(key, option) in OPTIONS {
        let Some(value) = values.get(key) else {
            continue;
        };
        let value = match key {
            "followMouse" => json!(i32::from(value.as_bool().unwrap_or(false))),
            "inactiveOpacity" => value.clone(),
            _ if value.is_number() => json!(value.as_f64().unwrap_or_default() as i64),
            _ => value.clone(),
        };
        let mut path = option.split(':').peekable();
        let mut table = &mut tables;
        while let Some(name) = path.next() {
            if path.peek().is_none() {
                table.insert(name.into(), value);
                break;
            }
            let entry = table
                .entry(name)
                .or_insert_with(|| Value::Object(Map::new()));
            let Some(nested) = entry.as_object_mut() else {
                break;
            };
            table = nested;
        }
    }
    format!("hl.config({})", lua_table(&tables))
}

fn lua_table(values: &Map<String, Value>) -> String {
    let fields = values
        .iter()
        .map(|(key, value)| {
            let literal = match value {
                Value::Object(table) => lua_table(table),
                Value::Number(number) => number.to_string(),
                Value::Bool(flag) => flag.to_string(),
                // Only validated XKB layout identifiers reach the generator.
                Value::String(text) => format!("\"{text}\""),
                _ => String::from("nil"),
            };
            format!("{key} = {literal}")
        })
        .collect::<Vec<_>>()
        .join(", ");
    format!("{{ {fields} }}")
}

async fn ctl(args: &[&str]) -> Result<String> {
    let output = timeout(
        Duration::from_secs(4),
        Command::new("hyprctl")
            .args(args)
            .kill_on_drop(true)
            .output(),
    )
    .await
    .map_err(|_| Error::Config("Hyprland did not respond to hyprctl.".into()))??;
    if !output.status.success() {
        return Err(io::Error::other(String::from_utf8_lossy(&output.stderr).trim()).into());
    }
    Ok(String::from_utf8_lossy(&output.stdout).trim().to_string())
}

async fn checked(args: &[&str]) -> Result<()> {
    let output = ctl(args).await?;
    if output == "ok" {
        Ok(())
    } else {
        Err(Error::Config(output))
    }
}

async fn read_keybinds() -> Result<Vec<Value>> {
    let output = ctl(&["-j", "binds"]).await?;
    Ok(keybinds::rows(&serde_json::from_str::<Vec<Value>>(
        &output,
    )?))
}

async fn config_errors() -> Result<()> {
    let output = ctl(&["-j", "configerrors"]).await?;
    let errors: Vec<String> = serde_json::from_str(&output)?;
    let error = errors
        .into_iter()
        .filter(|line| !line.trim().is_empty())
        .collect::<Vec<_>>()
        .join("\n");
    if error.is_empty() {
        Ok(())
    } else {
        Err(Error::Config(error))
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn generates_nested_native_lua_options() {
        let values = json!({"followMouse": false,"keyboardLayout":"us,de","blur":true,"blurPasses":2.0,"gapsOut":9.0});
        let source = config_source(values.as_object().unwrap());
        assert!(source.contains("decoration = { blur = { enabled = true, passes = 2 } }"));
        assert!(source.contains("input = { follow_mouse = 0, kb_layout = \"us,de\" }"));
        assert!(source.contains("general = { gaps_out = 9 }"));
    }
}
