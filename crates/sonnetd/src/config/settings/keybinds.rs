use serde::{Deserialize, Serialize};
use serde_json::{Map, Value, json};
use std::fmt::Write;

const MODIFIERS: &[(u32, &str)] = &[(64, "SUPER"), (4, "CTRL"), (8, "ALT"), (1, "SHIFT")];
const DISPLAY_MODIFIERS: &[(u32, &str)] = &[(2, "CAPS"), (16, "MOD2"), (32, "MOD3"), (128, "MOD5")];

#[derive(Clone, Copy, Deserialize, PartialEq, Serialize)]
#[serde(rename_all = "kebab-case")]
enum Action {
    Command,
    Launcher,
    ControlCenter,
    Wallpaper,
    Settings,
    Screenshot,
    Clipboard,
    Tray,
    CloseWindow,
    ToggleFloating,
    ToggleFullscreen,
    Workspace,
    Disabled,
}

const ACTIONS: &[(Action, &str)] = &[
    (Action::Command, "Run command"),
    (Action::Launcher, "Open app launcher"),
    (Action::ControlCenter, "Open Control Center"),
    (Action::Wallpaper, "Open wallpaper picker"),
    (Action::Settings, "Open Sonnet Settings"),
    (Action::Screenshot, "Open screenshot tools"),
    (Action::Clipboard, "Open clipboard history"),
    (Action::Tray, "Open system tray"),
    (Action::CloseWindow, "Close active window"),
    (Action::ToggleFloating, "Toggle floating"),
    (Action::ToggleFullscreen, "Toggle fullscreen"),
    (Action::Workspace, "Switch to workspace"),
];

#[derive(Deserialize, Serialize)]
#[serde(deny_unknown_fields)]
struct Binding {
    action: Action,
    #[serde(default)]
    argument: String,
    #[serde(default)]
    description: String,
    #[serde(default)]
    inherited: bool,
}

pub(super) fn chord(raw: &str) -> Option<String> {
    let mut parts = raw.rsplit('+');
    let key = parts.next()?.trim();
    if key.is_empty()
        || key.len() > 64
        || key.eq_ignore_ascii_case("all")
        || key.eq_ignore_ascii_case("catchall")
        || !key.bytes().all(|b| b.is_ascii_alphanumeric() || b == b'_')
    {
        return None;
    }
    let mut mask = 0;
    for part in parts {
        let (bit, _) = MODIFIERS
            .iter()
            .find(|(_, name)| part.trim().eq_ignore_ascii_case(name))?;
        if mask & bit != 0 {
            return None;
        }
        mask |= bit;
    }
    Some(format_chord(
        mask,
        if key.eq_ignore_ascii_case("enter") {
            "Return"
        } else {
            key
        },
    ))
}

fn format_chord(mask: u32, key: &str) -> String {
    let mut parts = MODIFIERS
        .iter()
        .chain(DISPLAY_MODIFIERS)
        .filter_map(|(bit, name)| (mask & bit != 0).then_some(*name))
        .collect::<Vec<_>>();
    parts.push(key);
    parts.join(" + ").to_ascii_uppercase()
}

pub(super) fn normalize(value: &Value, skip_invalid: bool) -> Option<Value> {
    let mut bindings = Map::new();
    for (key, value) in value.as_object()? {
        let entry = (|| {
            let chord = chord(key)?;
            let mut binding = Binding::deserialize(value).ok()?;
            binding.description = binding.description.trim().to_owned();
            binding.argument = binding.argument.trim().to_owned();
            if binding.description.len() > 120
                || binding.description.chars().any(char::is_control)
                || binding.argument.len() > 2048
                || binding.argument.chars().any(char::is_control)
            {
                return None;
            }
            match binding.action {
                Action::Command if binding.argument.is_empty() => return None,
                Action::Command => (),
                Action::Workspace
                    if binding
                        .argument
                        .parse::<u16>()
                        .is_ok_and(|n| (1..=999).contains(&n)) => {}
                Action::Workspace => return None,
                _ => binding.argument.clear(),
            }
            if bindings.len() >= 128 || bindings.contains_key(&chord) {
                return None;
            }
            Some((chord, json!(binding)))
        })();
        match entry {
            Some((chord, binding)) => {
                bindings.insert(chord, binding);
            }
            None if !skip_invalid => return None,
            None => (),
        }
    }
    Some(Value::Object(bindings))
}

fn lua(text: &str) -> String {
    format!("\"{}\"", text.replace('\\', "\\\\").replace('"', "\\\""))
}

fn unbind_variants(source: &mut String, prefix: &str, modifiers: &[&str], key: &str) {
    if modifiers.is_empty() {
        let _ = writeln!(source, "hl.unbind({})", lua(&format!("{prefix}{key}")));
    } else {
        for (index, modifier) in modifiers.iter().enumerate() {
            let mut remaining = modifiers.to_vec();
            remaining.remove(index);
            unbind_variants(source, &format!("{prefix}{modifier} + "), &remaining, key);
        }
    }
}

pub(super) fn source(overrides: Option<&Value>) -> String {
    let mut source = String::new();
    for (chord, value) in overrides.and_then(Value::as_object).into_iter().flatten() {
        let Some(chord) = self::chord(chord) else {
            continue;
        };
        let Ok(binding) = Binding::deserialize(value) else {
            continue;
        };
        let parts = chord.split(" + ").collect::<Vec<_>>();
        if let Some((key, modifiers)) = parts.split_last() {
            unbind_variants(&mut source, "", modifiers, key);
        }
        let action = match binding.action {
            Action::Disabled => continue,
            Action::Command => format!("hl.dsp.exec_cmd({})", lua(&binding.argument)),
            Action::Launcher => "hl.dsp.global(\"sonnet:launcher\")".into(),
            Action::ControlCenter => "hl.dsp.global(\"sonnet:control-center\")".into(),
            Action::Wallpaper => "hl.dsp.global(\"sonnet:wallpaper\")".into(),
            Action::Settings => "hl.dsp.global(\"sonnet:settings\")".into(),
            Action::Screenshot => "hl.dsp.global(\"sonnet:capture\")".into(),
            Action::Clipboard => "hl.dsp.global(\"sonnet:clipboard\")".into(),
            Action::Tray => "hl.dsp.global(\"sonnet:tray\")".into(),
            Action::CloseWindow => "hl.dsp.window.close()".into(),
            Action::ToggleFloating => "hl.dsp.window.float({ action = \"toggle\" })".into(),
            Action::ToggleFullscreen => {
                "hl.dsp.window.fullscreen({ action = \"toggle\", mode = \"fullscreen\" })".into()
            }
            Action::Workspace => format!(
                "hl.dsp.focus({{ workspace = {} }})",
                binding.argument.parse::<u16>().unwrap_or(1)
            ),
        };
        let description = if binding.description.is_empty() {
            ACTIONS
                .iter()
                .find(|(action, _)| *action == binding.action)
                .map_or("Sonnet shortcut", |(_, label)| *label)
        } else {
            &binding.description
        };
        let _ = writeln!(
            source,
            "hl.bind({}, {action}, {{ description = {} }})",
            lua(&chord),
            lua(description)
        );
    }
    source
}

pub(super) fn rows(binds: &[Value]) -> Vec<Value> {
    binds
        .iter()
        .map(|bind| {
            let mask = bind["modmask"].as_u64().unwrap_or_default() as u32;
            let raw_key = bind["key"].as_str().unwrap_or_default();
            let key = if bind["catch_all"] == true {
                "catchall".into()
            } else if raw_key.is_empty() {
                format!("code:{}", bind["keycode"])
            } else {
                raw_key.to_owned()
            };
            let display = format_chord(mask, &key);
            let supported_bits = MODIFIERS.iter().fold(0, |bits, (bit, _)| bits | bit);
            let name = (mask & !supported_bits == 0)
                .then(|| chord(&display))
                .flatten();
            let submap = bind["submap"].as_str().unwrap_or_default();
            let action = bind["dispatcher"].as_str().unwrap_or_default();
            let argument = if action == "__lua" {
                ""
            } else {
                bind["arg"].as_str().unwrap_or_default()
            };
            let description = bind["description"]
                .as_str()
                .filter(|s| !s.is_empty())
                .unwrap_or(if action == "__lua" {
                    "Lua binding"
                } else {
                    action
                });
            json!({"chord": name, "display": display, "submap": submap, "description": description,
               "actionDetail": argument, "editable": name.is_some() && submap.is_empty()})
        })
        .collect()
}

pub(super) fn catalog() -> Value {
    json!(
        ACTIONS
            .iter()
            .map(|(action, label)| json!({"id": action, "label": label}))
            .collect::<Vec<_>>()
    )
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn rejects_unbind_all_and_escapes_commands_as_lua_data() {
        assert_eq!(
            chord("shift + super + Enter").as_deref(),
            Some("SUPER + SHIFT + RETURN")
        );
        assert!(normalize(&json!({"all":{"action":"disabled"}}), false).is_none());
        assert!(
            normalize(
                &json!({"SUPER + F1":{"action":"workspace","argument":"0"}}),
                false
            )
            .is_none()
        );
        let overrides = normalize(
            &json!({"Shift + Super + K":{"action":"command",
            "argument":"printf \"hello\"","description":"Show greeting"}}),
            false,
        )
        .unwrap();
        let generated = source(Some(&overrides));
        assert!(generated.contains("hl.unbind(\"SHIFT + SUPER + K\")"));
        assert!(generated.contains(r#"hl.dsp.exec_cmd("printf \"hello\"")"#));
    }
}
