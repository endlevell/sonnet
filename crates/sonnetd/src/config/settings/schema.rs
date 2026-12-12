use serde::Deserialize;
use serde_json::{Value, json};

pub(super) enum Kind {
    Number {
        default: f64,
        min: f64,
        max: f64,
        step: f64,
        unit: &'static str,
        ticks: bool,
    },
    Toggle(bool),
    InternalFlag,
    Text(&'static str),
    Font(&'static str),
    Output,
    WidgetLayout,
    Keybinds,
    AppIds {
        allow_window_ids: bool,
        max: usize,
    },
    StringList {
        max: usize,
        item_max: usize,
    },
    Select(&'static str, &'static [&'static str]),
}

pub(super) struct Spec {
    pub key: &'static str,
    label: &'static str,
    group: &'static str,
    pub kind: Kind,
}

impl Spec {
    pub fn describe(&self) -> Value {
        let mut value = match self.kind {
            Kind::Number {
                default,
                min,
                max,
                step,
                unit,
                ticks,
            } => {
                json!({"kind":"number","default":default,"min":min,"max":max,"step":step,"unit":unit,"ticks":ticks})
            }
            Kind::InternalFlag => json!({"kind":"internal","default":true}),
            Kind::Toggle(default) => json!({"kind":"toggle","default":default}),
            Kind::Text(default) => json!({"kind":"text","default":default}),
            Kind::Font(default) => json!({"kind":"font","default":default}),
            Kind::AppIds { .. } | Kind::WidgetLayout => json!({"kind":"internal","default":[]}),
            Kind::StringList { .. } => json!({"kind":"string-list","default":[]}),
            Kind::Keybinds => json!({"kind":"internal","default":{}}),
            Kind::Output => json!({"kind":"output","default":""}),
            Kind::Select(default, choices) => {
                json!({"kind":"select","default":default,"choices":choices})
            }
        };
        value["key"] = json!(self.key);
        value["label"] = json!(self.label);
        value["group"] = json!(self.group);
        value
    }

    pub fn normalize(&self, value: &Value, clamp: bool) -> Option<Value> {
        match self.kind {
            Kind::WidgetLayout => normalize_widgets(value, clamp),
            Kind::Keybinds => super::keybinds::normalize(value, clamp),
            Kind::Number { min, max, step, .. } => {
                let n = value.as_f64()?;
                if self.key == "motion.lockClockSize" && n == 0.0 {
                    return Some(json!(0.0));
                }
                if !n.is_finite()
                    || (!clamp && (!(min..=max).contains(&n) || (step >= 1.0 && n.fract() != 0.0)))
                {
                    return None;
                }
                let n = n.clamp(min, max);
                let n = if clamp && step >= 1.0 { n.round() } else { n };
                Some(json!(n))
            }
            Kind::AppIds {
                allow_window_ids,
                max,
            } => {
                let mut ids = Vec::new();
                for item in value.as_array()? {
                    let id = item.as_str().filter(|id| {
                        id.len() <= 512
                            && !id.chars().any(char::is_control)
                            && ((id.ends_with(".desktop") && !id.contains('/'))
                                || (allow_window_ids
                                    && id
                                        .strip_prefix("window:")
                                        .is_some_and(|class| !class.is_empty())))
                    });
                    match id {
                        Some(id) if !ids.contains(&id) && ids.len() < max => ids.push(id),
                        Some(id) if ids.contains(&id) => (),
                        _ if !clamp => return None,
                        _ => (),
                    }
                }
                Some(json!(ids))
            }
            Kind::StringList { max, item_max } => {
                let mut items = Vec::new();
                for item in value.as_array()? {
                    let text = item.as_str().map(str::trim).filter(|text| {
                        !text.is_empty()
                            && text.len() <= item_max
                            && !text.chars().any(char::is_control)
                    });
                    match text {
                        Some(text) if items.iter().any(|old| old == text) => (),
                        Some(text) if items.len() < max => items.push(text.to_owned()),
                        Some(_) | None if clamp => (),
                        _ => return None,
                    }
                }
                Some(json!(items))
            }
            Kind::Toggle(_) | Kind::InternalFlag => value.as_bool().map(Value::Bool),
            Kind::Select(_, choices) => value
                .as_str()
                .filter(|text| choices.contains(text))
                .map(|_| value.clone()),
            Kind::Text(_) | Kind::Font(_) | Kind::Output => {
                let text = value.as_str()?.trim();
                if text.len() > 120 || text.chars().any(char::is_control) {
                    return None;
                }
                if self.key == "hyprland.keyboardLayout"
                    && (text.is_empty()
                        || !text.split(',').all(|part| {
                            !part.is_empty()
                                && part.bytes().all(|byte| {
                                    byte.is_ascii_alphanumeric() || byte == b'_' || byte == b'-'
                                })
                        }))
                {
                    return None;
                }
                if self.key == "hyprland.keyboardLayout"
                    && !text.split(',').all(|part| {
                        std::path::Path::new("/usr/share/X11/xkb/symbols")
                            .join(part)
                            .is_file()
                    })
                {
                    return None;
                }
                if self.key == "weather.city" && text.is_empty() {
                    return None;
                }
                if self.key == "weather.country" {
                    if !text.is_empty()
                        && (text.len() != 2 || !text.bytes().all(|c| c.is_ascii_alphabetic()))
                    {
                        return None;
                    }
                    return Some(json!(text.to_ascii_uppercase()));
                }
                Some(json!(text))
            }
        }
    }
}

#[derive(serde::Deserialize, serde::Serialize)]
#[serde(deny_unknown_fields)]
struct WidgetPlacement {
    key: String,
    kind: String,
    output: String,
    x: u16,
    y: u16,
    w: u16,
    h: u16,
}

fn normalize_widgets(value: &Value, skip_invalid: bool) -> Option<Value> {
    let mut widgets = Vec::<WidgetPlacement>::new();
    for item in value.as_array()? {
        if widgets.len() == 24 && skip_invalid {
            break;
        }
        let widget = WidgetPlacement::deserialize(item).ok().filter(|widget| {
            matches!(
                widget.kind.as_str(),
                "clock"
                    | "weather"
                    | "calendar"
                    | "system"
                    | "memory"
                    | "music"
                    | "lyrics"
                    | "visualizer"
            ) && !widget.output.is_empty()
                && widget.output.len() <= 128
                && !widget.output.chars().any(char::is_control)
                && !widget.key.is_empty()
                && widget.key.len() <= 48
                && widget
                    .key
                    .bytes()
                    .all(|c| c.is_ascii_alphanumeric() || c == b'-')
                && widget.w > 0
                && widget.h > 0
                && !widgets.iter().any(|old| old.key == widget.key)
                && widgets.len() < 24
        });
        match widget {
            Some(widget) => widgets.push(widget),
            None if skip_invalid => (),
            None => return None,
        }
    }
    Some(json!(widgets))
}

macro_rules! controls {
    ($(($key:literal, $label:literal, $group:literal, $kind:expr)),* $(,)?) => {
        &[$(Spec { key: $key, label: $label, group: $group, kind: $kind }),*]
    };
}
const fn number(default: f64, min: f64, max: f64, step: f64, unit: &'static str) -> Kind {
    Kind::Number {
        default,
        min,
        max,
        step,
        unit,
        ticks: false,
    }
}
const fn stepped(default: f64, min: f64, max: f64, unit: &'static str) -> Kind {
    Kind::Number {
        default,
        min,
        max,
        step: 1.0,
        unit,
        ticks: true,
    }
}
use Kind::{Font, Output, Select, Text, Toggle};

pub(super) const SHELL: &[Spec] = controls![
    (
        "clipboard.ignorePattern",
        "Ignore matching text",
        "Clipboard privacy",
        Text("")
    ),
    ("weather.enabled", "Online weather", "Weather", Toggle(true)),
    (
        "clipboard.enabled",
        "Save clipboard history",
        "Clipboard privacy",
        Toggle(true)
    ),
    (
        "clipboard.maxItems",
        "History limit",
        "Clipboard privacy",
        stepped(750., 1., 750., "items")
    ),
    (
        "clipboard.maxItemMiB",
        "Maximum item size",
        "Clipboard privacy",
        stepped(32., 1., 32., "MiB")
    ),
    (
        "lua.execRequireAllowlist",
        "Require Lua executable allowlist",
        "Lua",
        Toggle(false)
    ),
    (
        "lua.execAllowlist",
        "Allowed Lua executables",
        "Lua",
        Kind::StringList {
            max: 64,
            item_max: 256
        }
    ),
    (
        "onboarding.completed",
        "Onboarding completed",
        "System",
        Kind::InternalFlag
    ),
    ("hyprland.keybinds", "Keybinds", "Keybinds", Kind::Keybinds),
    (
        "widgets.layout",
        "Desktop widgets",
        "Widgets",
        Kind::WidgetLayout
    ),
    (
        "widgets.snap",
        "Snap widgets to grid",
        "Widgets",
        Toggle(true)
    ),
    (
        "widgets.lyricsStyle",
        "Lyrics style",
        "Widgets",
        Select("karaoke", &["karaoke", "spotlight", "cascade"])
    ),
    (
        "visualizer.enabled",
        "Enable desktop visualizer",
        "Display",
        Toggle(false)
    ),
    ("visualizer.output", "Monitor", "Display", Output),
    (
        "visualizer.style",
        "Style",
        "Display",
        Select("bars", &["bars", "radial", "wave"])
    ),
    (
        "visualizer.anchor",
        "Anchor",
        "Placement",
        Select(
            "bottom",
            &[
                "center",
                "bottom",
                "top",
                "left",
                "right",
                "top-left",
                "top-right",
                "bottom-left",
                "bottom-right"
            ]
        )
    ),
    (
        "visualizer.offsetX",
        "Horizontal offset",
        "Placement",
        number(0., -4096., 4096., 1., "px")
    ),
    (
        "visualizer.offsetY",
        "Vertical offset",
        "Placement",
        number(0., -4096., 4096., 1., "px")
    ),
    (
        "visualizer.width",
        "Width",
        "Placement",
        number(1600., 160., 7680., 1., "px")
    ),
    (
        "visualizer.height",
        "Height",
        "Placement",
        number(320., 80., 4320., 1., "px")
    ),
    (
        "visualizer.barCount",
        "Band count",
        "Bands",
        number(48., 8., 96., 1., "")
    ),
    (
        "visualizer.barWidth",
        "Bar width",
        "Bands",
        number(24., 1., 80., 1., "px")
    ),
    (
        "visualizer.gap",
        "Bar gap",
        "Bands",
        number(8., 0., 48., 1., "px")
    ),
    ("visualizer.rounded", "Rounded caps", "Bands", Toggle(true)),
    (
        "visualizer.mirror",
        "Mirror bars vertically",
        "Bands",
        Toggle(false)
    ),
    (
        "visualizer.radialRadius",
        "Radial radius",
        "Radial",
        number(72., 0., 1536., 1., "px")
    ),
    (
        "visualizer.radialRotation",
        "Radial rotation",
        "Radial",
        number(0., -180., 180., 1., "°")
    ),
    (
        "visualizer.waveFill",
        "Fill the area below the wave",
        "Wave",
        Toggle(false)
    ),
    (
        "visualizer.colorMode",
        "Color mode",
        "Appearance",
        Select("accent", &["accent", "gradient"])
    ),
    ("visualizer.glow", "Glow", "Appearance", Toggle(false)),
    (
        "visualizer.glowStrength",
        "Glow strength",
        "Appearance",
        number(0.32, 0., 1., 0.01, "")
    ),
    ("visualizer.peakHold", "Peak caps", "Motion", Toggle(true)),
    (
        "visualizer.frameRate",
        "Frame rate cap",
        "Motion",
        Select("60", &["30", "60", "120"])
    ),
    (
        "visualizer.idleOpacity",
        "Idle opacity",
        "Silence",
        number(0.18, 0., 1., 0.01, "")
    ),
    (
        "visualizer.idleDelay",
        "Fade after silence",
        "Silence",
        number(2500., 0., 15000., 100., "ms")
    ),
    ("dock.enabled", "Enable dock", "General", Toggle(true)),
    (
        "dock.position",
        "Position",
        "General",
        Select("bottom", &["bottom", "left", "right"])
    ),
    (
        "dock.iconSize",
        "Icon size",
        "Layout",
        number(28., 16., 48., 1., "px")
    ),
    (
        "dock.spacing",
        "Icon spacing",
        "Layout",
        number(8., 2., 24., 1., "px")
    ),
    (
        "dock.margin",
        "Gap from screen edge",
        "Layout",
        number(10., 0., 40., 1., "px")
    ),
    (
        "dock.radius",
        "Corner radius",
        "Layout",
        number(14., 4., 48., 1., "px")
    ),
    (
        "dock.indicators",
        "Show running indicators",
        "Icons",
        Toggle(true)
    ),
    ("dock.labels", "Show labels on hover", "Icons", Toggle(true)),
    (
        "dock.reserve",
        "Reserve screen space",
        "General",
        Toggle(false)
    ),
    (
        "dock.magnify",
        "Hover magnification",
        "Icons",
        Toggle(false)
    ),
    (
        "dock.autoHide",
        "Auto-hide at the screen edge",
        "General",
        Toggle(false)
    ),
    (
        "dock.pinned",
        "Pinned apps",
        "Icons",
        Kind::AppIds {
            allow_window_ids: false,
            max: 32
        }
    ),
    (
        "dock.hidden",
        "Hidden running apps",
        "Icons",
        Kind::AppIds {
            allow_window_ids: true,
            max: 64
        }
    ),
    (
        "motion.dock.swingMaxAngle",
        "Swing limit",
        "Dock",
        number(18., 0., 30., 1., "°")
    ),
    (
        "motion.dock.swingStiffness",
        "Swing spring",
        "Dock",
        number(5., 0.5, 12., 0.1, "")
    ),
    (
        "motion.dock.swingDamping",
        "Swing damping",
        "Dock",
        number(0.45, 0.1, 1., 0.01, "")
    ),
    (
        "motion.dock.idleJiggle",
        "Drag jiggle",
        "Dock",
        number(1.5, 0., 4., 0.1, "°")
    ),
    (
        "notification.presentation",
        "Banner placement",
        "Notifications",
        Select("island", &["island", "standalone"])
    ),
    (
        "control.volumeFeedback",
        "Volume pop-up",
        "Feedback",
        Toggle(true)
    ),
    (
        "weather.city",
        "Weather location",
        "Weather",
        Text("Tangerang")
    ),
    ("weather.country", "Country code", "Weather", Text("ID")),
    ("recorder.source", "Capture source", "Recorder", Text("")),
    (
        "recorder.container",
        "Container",
        "Recorder",
        Select("mp4", &["mp4", "mkv", "webm"])
    ),
    ("recorder.codec", "Video codec", "Recorder", Text("")),
    (
        "recorder.quality",
        "Quality",
        "Recorder",
        Select("high", &["medium", "high", "very_high", "ultra"])
    ),
    (
        "recorder.fps",
        "Frame rate",
        "Recorder",
        Select("60", &["30", "60", "120"])
    ),
    ("recorder.mic", "Microphone", "Recorder", Toggle(false)),
    (
        "recorder.microphone",
        "Microphone device",
        "Recorder",
        Text("default_input")
    ),
    (
        "recorder.systemAudio",
        "System audio",
        "Recorder",
        Toggle(false)
    ),
    (
        "recorder.audioCodec",
        "Audio codec",
        "Recorder",
        Select("aac", &["aac", "opus"])
    ),
    ("recorder.cursor", "Show cursor", "Recorder", Toggle(true)),
    (
        "recorder.directory",
        "Output folder",
        "Recorder",
        Text("~/Videos/Recordings")
    ),
    (
        "recorder.filename",
        "Filename template",
        "Recorder",
        Text("recording-YYYY-MM-DD_HH-MM-SS")
    ),
    ("island.output", "Island display", "Display", Output),
    ("island.notch", "Notch mode", "Shape", Toggle(false)),
    ("island.respectZone", "Respect zone", "Shape", Toggle(false)),
    (
        "island.workspaceIndicator",
        "Workspace indicator",
        "Shape",
        Toggle(true)
    ),
    (
        "island.height",
        "Island height",
        "Shape",
        number(28., 24., 56., 1., "px")
    ),
    (
        "island.width",
        "Collapsed width",
        "Shape",
        number(168., 132., 360., 1., "px")
    ),
    (
        "island.gap",
        "Gap from screen edge",
        "Shape",
        number(4., 0., 48., 1., "px")
    ),
    (
        "island.padding",
        "Inner padding",
        "Shape",
        number(12., 4., 28., 1., "px")
    ),
    (
        "appearance.wallpaperAccent",
        "Accent from the wallpaper",
        "Accent",
        Toggle(true)
    ),
    (
        "appearance.fontSize",
        "Font size",
        "Type",
        stepped(11., 9., 23., "px")
    ),
    (
        "appearance.bodyFont",
        "Body font",
        "Type",
        Font("SF Pro Display")
    ),
    (
        "appearance.displayFont",
        "Display font",
        "Type",
        Font("SF Pro Display")
    ),
    (
        "appearance.spacing",
        "Spacing unit",
        "Shape & depth",
        stepped(4., 3., 8., "px")
    ),
    (
        "appearance.radiusSmall",
        "Small radius",
        "Shape & depth",
        number(4., 0., 24., 1., "px")
    ),
    (
        "appearance.radiusMedium",
        "Medium radius",
        "Shape & depth",
        number(12., 0., 36., 1., "px")
    ),
    (
        "appearance.radiusLarge",
        "Large radius",
        "Shape & depth",
        number(20., 0., 48., 1., "px")
    ),
    (
        "overview.count",
        "Workspace count",
        "Grid",
        stepped(10., 1., 30., "")
    ),
    (
        "overview.columns",
        "Columns",
        "Grid",
        stepped(5., 2., 8., "")
    ),
    (
        "overview.showClose",
        "Show window close buttons",
        "Windows",
        Toggle(true)
    ),
    (
        "launcher.maxResults",
        "Maximum visible results",
        "Results",
        stepped(3., 1., 8., "")
    ),
    (
        "launcher.width",
        "Launcher width",
        "Results",
        number(320., 264., 720., 1., "px")
    ),
    (
        "launcher.rowHeight",
        "Result height",
        "Results",
        number(36., 32., 80., 1., "px")
    ),
    (
        "launcher.queryLimit",
        "Maximum search length",
        "Search",
        number(64., 16., 64., 1., "characters")
    ),
    (
        "lock.maximumDots",
        "Maximum password dots",
        "Password pill",
        stepped(12., 6., 16., "")
    ),
    ("clock.use24Hour", "24-hour time", "Time", Toggle(true)),
    ("clock.showSeconds", "Show seconds", "Time", Toggle(false)),
    (
        "clock.dateFormat",
        "Date format",
        "Date",
        Select(
            "Short weekday",
            &["Short weekday", "Full weekday", "ISO", "Day / month / year"]
        )
    ),
    (
        "notification.banners",
        "Show island banners",
        "Banners",
        Toggle(true)
    ),
    (
        "notification.bodyLines",
        "Message lines",
        "Banners",
        stepped(2., 1., 4., "")
    ),
    (
        "notification.timeout",
        "Default timeout",
        "Banners",
        number(5000., 1000., 15000., 100., "ms")
    ),
    (
        "control.width",
        "Control center width",
        "Layout",
        number(344., 320., 680., 1., "px")
    ),
    (
        "control.previewRows",
        "Notification previews",
        "Layout",
        stepped(2., 1., 2., "")
    ),
    (
        "hyprland.gapsIn",
        "Inner gaps",
        "Windows",
        number(5., 0., 64., 1., "px")
    ),
    (
        "hyprland.gapsOut",
        "Outer gaps",
        "Windows",
        number(10., 0., 96., 1., "px")
    ),
    (
        "hyprland.borderSize",
        "Border size",
        "Windows",
        number(0., 0., 12., 1., "px")
    ),
    (
        "hyprland.rounding",
        "Window rounding",
        "Windows",
        number(12., 0., 48., 1., "px")
    ),
    (
        "hyprland.inactiveOpacity",
        "Inactive window opacity",
        "Windows",
        number(1., 0.3, 1., 0.01, "")
    ),
    ("hyprland.blur", "Blur", "Effects", Toggle(false)),
    (
        "hyprland.blurSize",
        "Blur size",
        "Effects",
        number(8., 1., 20., 1., "px")
    ),
    (
        "hyprland.blurPasses",
        "Blur passes",
        "Effects",
        stepped(1., 1., 4., "")
    ),
    ("hyprland.shadows", "Shadows", "Effects", Toggle(false)),
    (
        "hyprland.animations",
        "Window animations",
        "Effects",
        Toggle(true)
    ),
    (
        "hyprland.followMouse",
        "Focus follows mouse",
        "Input",
        Toggle(true)
    ),
    (
        "hyprland.repeatRate",
        "Keyboard repeat rate",
        "Input",
        number(25., 5., 100., 1., "Hz")
    ),
    (
        "hyprland.repeatDelay",
        "Keyboard repeat delay",
        "Input",
        number(400., 100., 2000., 10., "ms")
    ),
    (
        "hyprland.keyboardLayout",
        "Keyboard layout",
        "Input",
        Text("us")
    ),
];

include!("motion_schema.rs");

pub(super) fn specs() -> impl Iterator<Item = &'static Spec> {
    SHELL.iter().chain(MOTION)
}
