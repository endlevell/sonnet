use super::schema::specs;
use crate::{
    Error, Result,
    core::{DomainEvent, EventBus, Service},
    watch::FileWatcher,
};
use serde_json::{Map, Value, json};
use std::{
    cell::RefCell,
    fs::{self, OpenOptions},
    io::{self, Read, Write},
    os::unix::fs::OpenOptionsExt,
    path::{Path, PathBuf},
    rc::Rc,
    time::Duration,
};
use tokio::{sync::Notify, task::JoinHandle};

const LIMIT: u64 = 256 * 1024;
const SAVE_DELAY: Duration = Duration::from_millis(300);

#[derive(Default)]
struct State {
    values: Map<String, Value>,
    extra: Map<String, Value>,
    disk: Option<Vec<u8>>,
    dirty: bool,
    error: Option<String>,
}

/// Validates live preferences once and owns their on-disk representation.
pub struct SettingsStore {
    path: PathBuf,
    state: RefCell<State>,
    bus: Rc<EventBus>,
    changed: Notify,
}

impl SettingsStore {
    pub fn new(path: PathBuf, bus: Rc<EventBus>) -> Self {
        Self {
            path,
            state: RefCell::default(),
            bus,
            changed: Notify::new(),
        }
    }

    pub fn schema(&self) -> Value {
        json!({"controls": specs().map(|spec| spec.describe()).collect::<Vec<_>>(),
               "directory": self.path.parent().and_then(Path::to_str), "version": env!("CARGO_PKG_VERSION")})
    }

    pub fn snapshot(&self) -> Value {
        let state = self.state.borrow();
        json!({"values": state.values, "error": state.error})
    }

    pub fn values(&self, prefix: &str) -> Map<String, Value> {
        self.state
            .borrow()
            .values
            .iter()
            .filter_map(|(key, value)| {
                key.strip_prefix(prefix)
                    .map(|name| (name.into(), value.clone()))
            })
            .collect()
    }

    pub fn number(&self, key: &str, default: u64) -> u64 {
        self.state
            .borrow()
            .values
            .get(key)
            .and_then(Value::as_f64)
            .map_or(default, |n| n as u64)
    }

    pub fn flag(&self, key: &str, default: bool) -> bool {
        self.state
            .borrow()
            .values
            .get(key)
            .and_then(Value::as_bool)
            .unwrap_or(default)
    }

    pub fn text<T>(&self, key: &str, default: &str, use_text: impl FnOnce(&str) -> T) -> T {
        let state = self.state.borrow();
        use_text(
            state
                .values
                .get(key)
                .and_then(Value::as_str)
                .unwrap_or(default),
        )
    }

    pub fn strings(&self, key: &str) -> Vec<String> {
        self.state
            .borrow()
            .values
            .get(key)
            .and_then(Value::as_array)
            .map(|items| {
                items
                    .iter()
                    .filter_map(Value::as_str)
                    .map(str::to_owned)
                    .collect()
            })
            .unwrap_or_default()
    }

    pub fn set(&self, patch: &Value, clamp: bool) -> Result<()> {
        let patch = patch
            .as_object()
            .ok_or_else(|| Error::InvalidArgs("settings.set expects an object".into()))?;
        let mut values = self.state.borrow().values.clone();
        for (key, value) in patch {
            let spec = specs()
                .find(|spec| spec.key == key)
                .ok_or_else(|| Error::InvalidArgs(format!("Unknown setting: {key}")))?;
            if value.is_null() {
                values.remove(key);
            } else {
                let normalized = spec
                    .normalize(value, clamp)
                    .ok_or_else(|| Error::InvalidArgs(format!("Invalid value for {}", spec.key)))?;
                values.insert(key.clone(), normalized);
            }
        }
        self.replace(values);
        Ok(())
    }

    /// Claim the fresh install before the shell creates any blackout surfaces.
    pub fn claim_onboarding(&self) -> Result<bool> {
        self.load()?;
        if self.state.borrow().disk.is_some() || self.flag("onboarding.completed", false) {
            return Ok(false);
        }
        self.set(&json!({"onboarding.completed": false}), false)?;
        self.flush()?;
        Ok(!self.flag("onboarding.completed", true))
    }

    pub fn reset(&self, prefix: &str) {
        let mut values = self.state.borrow().values.clone();
        values.retain(|key, _| key == "onboarding.completed" || !key.starts_with(prefix));
        self.replace(values);
    }

    pub(super) fn disk_healthy(&self) -> bool {
        self.state.borrow().error.is_none()
    }

    pub(super) fn restore_hyprland(
        &self,
        rejected: &Map<String, Value>,
        previous: &Map<String, Value>,
    ) {
        const PREFIX: &str = "hyprland.";
        if self.values(PREFIX) == *rejected {
            let mut values = self.state.borrow().values.clone();
            values.retain(|key, _| !key.starts_with(PREFIX));
            values.extend(
                previous
                    .iter()
                    .map(|(key, value)| (format!("{PREFIX}{key}"), value.clone())),
            );
            self.replace(values);
        }
    }

    fn replace(&self, values: Map<String, Value>) {
        let mut state = self.state.borrow_mut();
        if state.values != values {
            let old_motion = motion_values(&state.values);
            state.values = values;
            state.dirty = true;
            drop(state);
            self.changed.notify_one();
            self.publish(old_motion);
        }
    }

    fn publish(&self, old_motion: Map<String, Value>) {
        self.bus
            .publish(DomainEvent::SettingsChanged(self.snapshot()));
        let motion = self.values("motion.");
        if motion != old_motion {
            self.bus
                .publish(DomainEvent::MotionChanged(Value::Object(motion)));
        }
    }

    fn report(&self, error: Option<String>) {
        let mut state = self.state.borrow_mut();
        if state.error != error {
            state.error = error;
            drop(state);
            self.bus
                .publish(DomainEvent::SettingsChanged(self.snapshot()));
        }
    }

    fn read(&self) -> Result<Option<Vec<u8>>> {
        let mut file = match fs::File::open(&self.path) {
            Ok(file) => file.take(LIMIT + 1),
            Err(error) if error.kind() == io::ErrorKind::NotFound => return Ok(None),
            Err(error) => return Err(error.into()),
        };
        let mut bytes = Vec::new();
        file.read_to_end(&mut bytes)?;
        if bytes.len() as u64 > LIMIT {
            return Err(Error::Config("settings.json exceeds 256 KiB".into()));
        }
        Ok(Some(bytes))
    }

    fn refresh(&self) {
        if let Err(error) = self.load() {
            self.report(Some(format!("Could not read settings.json: {error}")));
        }
    }

    fn load(&self) -> Result<()> {
        let disk = self.read()?;
        let mut state = self.state.borrow_mut();
        if state.disk == disk && state.error.is_none() {
            return Ok(());
        }
        let mut extra = match disk.as_deref() {
            Some(bytes) => serde_json::from_slice::<Map<String, Value>>(bytes)?,
            None => Map::new(),
        };
        let old_motion = motion_values(&state.values);
        let mut values: Map<String, Value> = specs()
            .filter_map(|spec| {
                let value = spec.normalize(&extra.remove(spec.key)?, true)?;
                Some((spec.key.into(), value))
            })
            .collect();
        let migrated = disk.is_some() && !values.contains_key("onboarding.completed");
        if migrated {
            values.insert("onboarding.completed".into(), Value::Bool(true));
        }
        let send = state.values != values || state.error.is_some();
        *state = State {
            disk,
            values,
            extra,
            dirty: migrated,
            ..State::default()
        };
        drop(state);
        if migrated {
            self.changed.notify_one();
        }
        if send {
            self.publish(old_motion);
        }
        Ok(())
    }

    fn flush(&self) -> Result<()> {
        let mut state = self.state.borrow_mut();
        if !state.dirty {
            return Ok(());
        }
        // A hand edit that arrived during the debounce takes precedence over a stale UI write.
        if self.read()? != state.disk {
            drop(state);
            return self.load();
        }
        let mut contents = state.extra.clone();
        contents.extend(state.values.clone());
        let mut bytes = serde_json::to_vec_pretty(&contents)?;
        bytes.push(b'\n');
        atomic_write(&self.path, &bytes)?;
        state.disk = Some(bytes);
        state.dirty = false;
        drop(state);
        self.report(None);
        Ok(())
    }
}

fn motion_values(values: &Map<String, Value>) -> Map<String, Value> {
    values
        .iter()
        .filter_map(|(key, value)| {
            key.strip_prefix("motion.")
                .map(|key| (key.into(), value.clone()))
        })
        .collect()
}

pub(super) fn atomic_write(path: &Path, bytes: &[u8]) -> io::Result<()> {
    let temporary = path.with_extension(format!("sonnet-{}.tmp", std::process::id()));
    let mut file = OpenOptions::new()
        .write(true)
        .create_new(true)
        .mode(0o600)
        .open(&temporary)?;
    let result = (|| {
        file.write_all(bytes)?;
        file.sync_all()?;
        fs::rename(&temporary, path)?;
        if let Some(parent) = path.parent() {
            fs::File::open(parent)?.sync_all()?;
        }
        Ok(())
    })();
    if result.is_err() {
        let _ = fs::remove_file(temporary);
    }
    result
}

/// Drives debounced writes and external file changes on the daemon reactor.
pub struct SettingsPersistence {
    store: Rc<SettingsStore>,
    watcher: FileWatcher,
    task: Option<JoinHandle<()>>,
}

impl SettingsPersistence {
    pub fn new(store: Rc<SettingsStore>) -> Self {
        let watched = store.clone();
        Self {
            watcher: FileWatcher::new(store.path.clone(), Rc::new(move || watched.refresh())),
            store,
            task: None,
        }
    }
}

impl Service for SettingsPersistence {
    fn start(&mut self) -> Result<()> {
        if self.task.is_some() {
            return Ok(());
        }
        self.watcher.start()?;
        let store = self.store.clone();
        self.task = Some(tokio::task::spawn_local(async move {
            loop {
                store.changed.notified().await;
                while tokio::time::timeout(SAVE_DELAY, store.changed.notified())
                    .await
                    .is_ok()
                {}
                if let Err(error) = store.flush() {
                    store.report(Some(format!("Could not save settings.json: {error}")));
                }
            }
        }));
        Ok(())
    }

    fn stop(&mut self) {
        self.watcher.stop();
        if let Some(task) = self.task.take() {
            task.abort();
        }
        if let Err(error) = self.store.flush() {
            eprintln!("sonnetd: could not save settings.json: {error}");
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn external_replacements_win_over_pending_writes_and_keep_unknown_keys() {
        let directory = std::env::temp_dir().join(format!(
            "sonnet-settings-{}-{}",
            std::process::id(),
            std::time::SystemTime::now()
                .duration_since(std::time::UNIX_EPOCH)
                .unwrap()
                .as_nanos()
        ));
        fs::create_dir(&directory).unwrap();
        let path = directory.join("settings.json");
        let store = SettingsStore::new(path.clone(), Rc::new(EventBus::new()));

        store.set(&json!({"island.width": 200}), true).unwrap();
        atomic_write(&path, br#"{"island.width":999,"future.setting":true}"#).unwrap();
        store.flush().unwrap();
        assert_eq!(store.number("island.width", 168), 360);

        store.set(&json!({"clock.use24Hour":false}), true).unwrap();
        store.flush().unwrap();
        let saved: Value = serde_json::from_slice(&fs::read(&path).unwrap()).unwrap();
        assert_eq!(saved["future.setting"], true);
        assert_eq!(saved["onboarding.completed"], true);
        assert!(!store.claim_onboarding().unwrap());
        assert_eq!(saved["clock.use24Hour"], false);

        atomic_write(&path, b"invalid JSON").unwrap();
        store.refresh();
        assert_eq!(store.number("island.width", 168), 360);
        assert!(store.snapshot()["error"].is_string());

        let fresh = directory.join("fresh.json");
        let new_store = || SettingsStore::new(fresh.clone(), Rc::new(EventBus::new()));
        let first_run = new_store();
        assert!(first_run.claim_onboarding().unwrap());
        assert!(!first_run.flag("onboarding.completed", true));
        assert!(!new_store().claim_onboarding().unwrap());

        fs::remove_dir_all(directory).unwrap();
    }
}
