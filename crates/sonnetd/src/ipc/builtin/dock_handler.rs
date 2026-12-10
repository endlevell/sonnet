use crate::{
    Error, Result,
    config::SettingsStore,
    core::{AppCatalog, DomainEvent, EventBus, LauncherService},
    ipc::{Handler, arity, handler::Reply},
    services::desktop_controls::run_bounded,
};
use serde::{Deserialize, Serialize};
use serde_json::{Map, Value, json};
use std::{
    borrow::Cow,
    cell::{Cell, RefCell},
    collections::{HashMap, HashSet},
    rc::Rc,
    time::Duration,
};

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct Client {
    address: String,
    class: String,
    initial_class: String,
    mapped: bool,
    #[serde(default, rename = "focusHistoryID", alias = "focusHistoryId")]
    focus_history_id: Option<i32>,
}

#[derive(Serialize)]
struct Entry<'a> {
    id: Cow<'a, str>,
    name: &'a str,
    icon: &'a str,
    #[serde(skip_serializing_if = "str::is_empty")]
    address: &'a str,
}

struct VisualOrder {
    ranks: HashMap<String, usize>,
    pins: Vec<Value>,
}

/// Owns the dock's session state and resolves commands against the launcher catalog.
pub(crate) struct DockHandler {
    launcher: Rc<LauncherService>,
    settings: Rc<SettingsStore>,
    bus: Rc<EventBus>,
    expanded: Cell<bool>,
    order: RefCell<Option<VisualOrder>>,
}

impl DockHandler {
    pub(crate) fn new(
        launcher: Rc<LauncherService>,
        settings: Rc<SettingsStore>,
        bus: Rc<EventBus>,
    ) -> Self {
        Self {
            launcher,
            settings,
            bus,
            expanded: Cell::new(false),
            order: RefCell::default(),
        }
    }

    fn enabled(&self) -> bool {
        self.settings.flag("dock.enabled", true)
    }

    fn set_expanded(&self, expanded: bool) {
        let expanded = expanded && self.enabled();
        if self.expanded.replace(expanded) != expanded {
            if expanded {
                self.launcher.catalog(true, |_| ());
            }
            self.bus.publish(DomainEvent::DockChanged(expanded));
        }
    }

    async fn row(&self, refresh: bool) -> Result<Value> {
        let clients = run_bounded("hyprctl", &["-j", "clients"], 1024 * 1024).await;
        let mut clients = match clients {
            Some(raw) => serde_json::from_str::<Vec<Client>>(&raw)?,
            None => return Ok(json!([])),
        };
        clients.retain(|c| c.mapped && super::overview_handler::valid_address(&c.address));
        clients.sort_by_key(|c| c.focus_history_id.filter(|&n| n >= 0).unwrap_or(i32::MAX));
        let mut settings = self.settings.values("dock.");
        let ids = take_ids(&mut settings, "pinned");
        let hidden = take_ids(&mut settings, "hidden");
        let hidden: HashSet<_> = hidden.iter().filter_map(Value::as_str).collect();
        let mut order = self.order.borrow_mut();
        // Explicit edits to the pin list take precedence over an earlier drag.
        if order.as_ref().is_some_and(|order| order.pins != ids) {
            *order = None;
        }
        self.launcher.catalog(refresh, |catalog| {
            let mut matched = HashMap::new();
            let mut seen = HashSet::new();
            let mut unknown = Vec::new();
            for client in &clients {
                let class = if client.class.is_empty() {
                    &client.initial_class
                } else {
                    &client.class
                };
                let app = catalog
                    .for_window_class(class)
                    .or_else(|| catalog.for_window_class(&client.initial_class));
                let id = app.map_or_else(
                    || Cow::Owned(format!("window:{}", class.to_lowercase())),
                    |app| Cow::Borrowed(app.id.as_str()),
                );
                if let Some(app) = app {
                    matched
                        .entry(app.id.as_str())
                        .or_insert((app, client.address.as_str()));
                } else if seen.insert(class.to_lowercase()) {
                    unknown.push(Entry {
                        id,
                        name: class,
                        icon: "",
                        address: &client.address,
                    });
                }
            }
            let mut entries = Vec::new();
            for id in ids.iter().filter_map(Value::as_str) {
                let running = matched.remove(id);
                let app = running
                    .map(|(app, _)| app)
                    .or_else(|| catalog.apps.iter().find(|a| a.id == id));
                entries.push(Entry {
                    id: Cow::Borrowed(id),
                    name: app.map_or(id.trim_end_matches(".desktop"), |a| &a.name),
                    icon: app.map_or("", |a| &a.icon),
                    address: running.map_or("", |(_, address)| address),
                });
            }
            let mut running = unknown;
            running.extend(matched.into_values().map(|(app, address)| Entry {
                id: Cow::Borrowed(&app.id),
                name: &app.name,
                icon: &app.icon,
                address,
            }));
            running.retain(|entry| !hidden.contains(entry.id.as_ref()));
            running.sort_by(|a, b| a.name.cmp(b.name).then(a.id.cmp(&b.id)));
            entries.extend(running);
            if let Some(order) = order.as_mut() {
                let visible: HashSet<_> = entries.iter().map(|entry| entry.id.as_ref()).collect();
                order.ranks.retain(|id, _| visible.contains(id.as_str()));
                entries.sort_by_key(|entry| {
                    order
                        .ranks
                        .get(entry.id.as_ref())
                        .copied()
                        .unwrap_or(usize::MAX)
                });
            }
            bounded_entries(entries)
        })
    }

    fn apps(&self, args: &[Value]) -> Result<Value> {
        arity(args, 2)?;
        let query = args[0]
            .as_str()
            .filter(|s| s.len() <= 256)
            .ok_or_else(|| Error::InvalidArgs("Search is limited to 256 UTF-8 bytes".into()))?;
        let offset = args[1]
            .as_u64()
            .filter(|&n| n <= 16384)
            .ok_or_else(|| Error::InvalidArgs("Invalid app offset".into()))?
            as usize;
        self.launcher.catalog(false, |catalog| {
            let hits = catalog.matches(query);
            let page = bounded_entries(hits.iter().skip(offset).map(|&i| {
                let app = &catalog.apps[i];
                Entry {
                    id: Cow::Borrowed(&app.id),
                    name: &app.name,
                    icon: &app.icon,
                    address: "",
                }
            }))?;
            let next = offset + page.as_array().map_or(0, Vec::len);
            Ok(json!({"items":page,"next":(next < hits.len()).then_some(next)}))
        })
    }

    fn pins(&self) -> Vec<Value> {
        take_ids(&mut self.settings.values("dock."), "pinned")
    }

    async fn place(&self, args: &[Value]) -> Result<Value> {
        arity(args, 3)?;
        let id = args[0]
            .as_str()
            .filter(|id| !id.is_empty() && id.len() <= 1024)
            .ok_or_else(|| Error::InvalidArgs("Expected a dock app ID".into()))?;
        let before = match &args[1] {
            Value::Null => None,
            Value::String(id) => Some(id.as_str()),
            _ => {
                return Err(Error::InvalidArgs(
                    "Expected an anchor app ID or null".into(),
                ));
            }
        };
        let from_grid = args[2]
            .as_bool()
            .ok_or_else(|| Error::InvalidArgs("Expected a grid source flag".into()))?;
        let snapshot = self.row(false).await?;
        let mut ids: Vec<_> = snapshot
            .as_array()
            .into_iter()
            .flatten()
            .filter_map(|entry| entry.get("id").and_then(Value::as_str))
            .collect();
        let was_visible = ids.contains(&id);
        if !from_grid && !was_visible {
            return Err(Error::InvalidArgs(
                "That app is no longer in the dock".into(),
            ));
        }
        ids.retain(|&other| other != id);
        let insert = before
            .and_then(|before| ids.iter().position(|&other| other == before))
            .unwrap_or(ids.len());
        let pins = self.pins();
        if from_grid || pins.iter().any(|pin| pin.as_str() == Some(id)) {
            let next_pin = ids[insert..]
                .iter()
                .find(|&&other| pins.iter().any(|pin| pin.as_str() == Some(other)));
            self.edit_pin("pin", &[json!(id), json!(next_pin)])?;
        }
        ids.insert(insert, id);
        self.order.replace(Some(VisualOrder {
            pins: self.pins(),
            ranks: ids
                .into_iter()
                .enumerate()
                .map(|(index, id)| (id.to_owned(), index))
                .collect(),
        }));
        self.row(false).await
    }

    fn edit_pin(&self, name: &str, args: &[Value]) -> Result<Value> {
        let add = name == "pin";
        let remove = name == "remove";
        arity(args, if add { 2 } else { 1 })?;
        let id = args[0]
            .as_str()
            .ok_or_else(|| Error::InvalidArgs("Expected a desktop entry ID".into()))?;
        let mut settings = self.settings.values("dock.");
        let mut ids = take_ids(&mut settings, "pinned");
        let previous = remove.then(|| ids.clone());
        let pinned = ids.iter().any(|pin| pin.as_str() == Some(id));
        if !add && !remove && !pinned {
            return Ok(Value::Null);
        }
        ids.retain(|pin| pin.as_str() != Some(id));
        if add {
            if !pinned
                && !self
                    .launcher
                    .catalog(false, |catalog| catalog.apps.iter().any(|app| app.id == id))
            {
                return Err(Error::InvalidArgs("This app is no longer installed".into()));
            }
            let before = match &args[1] {
                Value::Null => None,
                Value::String(before) => ids.iter().position(|pin| pin.as_str() == Some(before)),
                _ => {
                    return Err(Error::InvalidArgs(
                        "Expected an anchor desktop entry ID or null".into(),
                    ));
                }
            };
            ids.insert(before.unwrap_or(ids.len()), json!(id));
        }
        let mut hidden = take_ids(&mut settings, "hidden");
        if remove && !hidden.iter().any(|entry| entry.as_str() == Some(id)) {
            hidden.push(json!(id));
        } else if add {
            hidden.retain(|entry| entry.as_str() != Some(id));
        }
        // A deliberate removal clears the pin and hides the running entry together.
        self.settings.set(
            &json!({
                "dock.pinned": ids,
                "dock.hidden": (!hidden.is_empty()).then_some(hidden),
            }),
            false,
        )?;
        if let Some(previous) = previous
            && let Some(order) = self
                .order
                .borrow_mut()
                .as_mut()
                .filter(|order| order.pins == previous)
        {
            order.pins = ids;
            order.ranks.remove(id);
        }
        Ok(Value::Null)
    }

    async fn activate(&self, args: &[Value]) -> Result<Value> {
        arity(args, 2)?;
        if let Some(address) = args[1]
            .as_str()
            .filter(|s| super::overview_handler::valid_address(s))
        {
            let command = format!("hl.dsp.focus({{ window = \"address:{address}\" }})");
            if run_bounded("hyprctl", &["dispatch", &command], 4096)
                .await
                .as_deref()
                == Some("ok")
            {
                return Ok(Value::Null);
            }
            return Err(Error::Config(
                "Hyprland could not focus the app window".into(),
            ));
        }
        let path = self
            .launcher
            .catalog(false, |catalog| {
                catalog
                    .apps
                    .iter()
                    .find(|a| Some(a.id.as_str()) == args[0].as_str())
                    .map(|a| a.path.clone())
            })
            .ok_or_else(|| Error::InvalidArgs("This app is no longer installed".into()))?;
        let mut child = AppCatalog::launch(&path)?;
        if !matches!(tokio::time::timeout(Duration::from_secs(5), child.wait()).await,
            Ok(Ok(status)) if status.success())
        {
            return Err(Error::Config("GIO could not launch the app".into()));
        }
        Ok(Value::Null)
    }
}

fn take_ids(settings: &mut Map<String, Value>, key: &str) -> Vec<Value> {
    match settings.remove(key) {
        Some(Value::Array(ids)) => ids,
        _ => Vec::new(),
    }
}

fn bounded_entries<'a>(entries: impl IntoIterator<Item = Entry<'a>>) -> Result<Value> {
    let mut items = Vec::new();
    let mut bytes = 256;
    for entry in entries {
        let value = serde_json::to_value(entry)?;
        bytes += serde_json::to_vec(&value)?.len() + 1;
        if bytes >= sonnet_proto::MAX_FRAME {
            break;
        }
        items.push(value);
    }
    Ok(Value::Array(items))
}

impl Handler for DockHandler {
    fn call(&self, name: &str, args: &[Value]) -> Result<Value> {
        match name {
            "apps" => return self.apps(args),
            "pin" | "unpin" => return self.edit_pin(name, args),
            _ => (),
        }
        arity(args, 0)?;
        match name {
            "get" => (),
            "expand" => self.set_expanded(true),
            "collapse" => self.set_expanded(false),
            "toggle" => self.set_expanded(!self.expanded.get()),
            "enable" => self.settings.set(&json!({"dock.enabled":true}), false)?,
            "disable" => {
                self.set_expanded(false);
                self.settings.set(&json!({"dock.enabled":false}), false)?;
            }
            _ => return Err(Error::UnknownFunction(name.into())),
        }
        Ok(json!({"enabled":self.enabled(),"expanded":self.enabled() && self.expanded.get()}))
    }

    fn deferred<'a>(&'a self, name: &'a str, args: &'a [Value]) -> Option<Reply<'a>> {
        match name {
            "row" => Some(Box::pin(async move {
                arity(args, 1)?;
                let refresh = args[0]
                    .as_bool()
                    .ok_or_else(|| Error::InvalidArgs("Expected a refresh flag".into()))?;
                self.row(refresh).await
            })),
            "remove" => Some(Box::pin(async move {
                self.edit_pin("remove", args)?;
                self.row(false).await
            })),
            "place" => Some(Box::pin(self.place(args))),
            "activate" => Some(Box::pin(self.activate(args))),
            _ => None,
        }
    }

    fn functions(&self) -> Vec<String> {
        [
            "get", "expand", "collapse", "toggle", "enable", "disable", "row", "apps", "activate",
            "pin", "unpin", "remove", "place",
        ]
        .map(String::from)
        .into()
    }
}
