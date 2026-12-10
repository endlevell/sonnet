use super::{
    ControlSnapshot, GlanceState, IslandState, LauncherSnapshot, NotificationBanner, Palette,
    PowerSnapshot, RecorderCommand, WallpaperSnapshot,
};
use serde_json::Value;
use sonnet_proto::Event;
use std::rc::Rc;
use tokio::sync::broadcast;

/// Domain events remain typed until they cross the wire boundary.
#[derive(Debug)]
pub enum DomainEvent {
    IslandChanged(IslandState),
    LauncherChanged(LauncherSnapshot),
    DockChanged(bool),
    WallpaperChanged(WallpaperSnapshot),
    WallpaperPicked,
    PickerChanged(Value),
    PickerReady(String),
    CaptureWindows(Value),
    CaptureFinished(Value),
    ControlChanged(ControlSnapshot),
    BrightnessChanged(u8),
    PowerChanged(PowerSnapshot),
    ThemeChanged(Palette),
    MotionChanged(Value),
    SettingsChanged(Value),
    SettingsToggle,
    OnboardingRequested(bool),
    HyprlandSettingsChanged(Value),
    LockRequested,
    RecorderRequested(RecorderCommand),
    LockPreviewRequested,
    LockPreviewTestRequested,
    GlanceChanged(GlanceState),
    Notification(Value),
    NotificationChanged(Option<NotificationBanner>),
    LuaError(String),
    ExecExited { pid: u32, code: Option<i32> },
}
impl DomainEvent {
    pub fn wire(&self) -> Event {
        match self {
            Self::CaptureWindows(data) => Event::new("capture.windows", data.clone()),
            Self::CaptureFinished(data) => Event::new("capture.finished", data.clone()),
            Self::PickerChanged(data) => Event::new("picker.changed", data.clone()),
            Self::PickerReady(token) => Event::new("picker.ready", Value::String(token.clone())),
            Self::WallpaperPicked => Event::new("island.wallpaper-picked", Value::Null),
            Self::WallpaperChanged(s) => Event::new("wallpaper.changed", serde_json::json!(s)),
            Self::DockChanged(expanded) => Event::new("dock.changed", (*expanded).into()),
            Self::LauncherChanged(s) => Event::new("launcher.changed", serde_json::json!(s)),
            Self::ControlChanged(s) => Event::new("control.changed", serde_json::json!(s)),
            Self::BrightnessChanged(level) => Event::new("brightness.changed", (*level).into()),
            Self::PowerChanged(s) => Event::new("power.changed", serde_json::json!(s)),
            Self::IslandChanged(s) => {
                Event::new("island.changed", Value::String(s.as_str().into()))
            }
            Self::GlanceChanged(state) => Event::new("island.glance", serde_json::json!(state)),
            Self::ThemeChanged(p) => Event::new("theme.changed", p.value()),
            Self::HyprlandSettingsChanged(data) => Event::new("settings.hyprland", data.clone()),
            Self::OnboardingRequested(start) => Event::new("onboarding.requested", (*start).into()),
            Self::SettingsToggle => Event::new("settings.toggle", Value::Null),
            Self::SettingsChanged(settings) => Event::new("settings.changed", settings.clone()),
            Self::MotionChanged(settings) => Event::new("motion.changed", settings.clone()),
            Self::RecorderRequested(command) => {
                Event::new("recorder.requested", serde_json::json!(command))
            }
            Self::LockRequested => Event::new("lock.requested", Value::Null),
            Self::LockPreviewRequested => Event::new("lock.preview-requested", Value::Null),
            Self::LockPreviewTestRequested => {
                Event::new("lock.preview-test-requested", Value::Null)
            }
            Self::NotificationChanged(banner) => {
                Event::new("notification.changed", serde_json::json!(banner))
            }
            Self::Notification(v) => Event::new("notify", v.clone()),
            Self::LuaError(message) => {
                Event::new("lua.error", serde_json::json!({"message":message}))
            }
            Self::ExecExited { pid, code } => {
                Event::new("exec.exited", serde_json::json!({"pid":pid,"code":code}))
            }
        }
    }
}
/// A bounded single-threaded fanout; lagging consumers must resynchronize.
pub struct EventBus {
    sender: broadcast::Sender<Rc<DomainEvent>>,
}
impl EventBus {
    pub fn new() -> Self {
        let (sender, _) = broadcast::channel(64);
        Self { sender }
    }
    pub fn publish(&self, event: DomainEvent) {
        let _ = self.sender.send(Rc::new(event));
    }
    pub fn subscribe(&self) -> broadcast::Receiver<Rc<DomainEvent>> {
        self.sender.subscribe()
    }
}
impl Default for EventBus {
    fn default() -> Self {
        Self::new()
    }
}
