mod backlight;
mod battery;
mod clock;
pub(crate) mod desktop_controls;
mod hardware;
pub(crate) mod mixer;
pub(crate) mod radio;
pub(crate) mod spectrum;
mod weather;
pub(crate) mod widget_stats;
pub(crate) use backlight::Backlight;
pub use clock::ClockService;
pub(crate) use desktop_controls::DesktopControls;
pub(crate) use hardware::HardwareMonitor;
pub use weather::WeatherService;
mod notification_bus;
pub(crate) use notification_bus::run_notification_bus;

pub(crate) use desktop_controls::run as desktop_command;
