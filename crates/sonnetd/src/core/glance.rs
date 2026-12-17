use serde::Serialize;

/// A coherent snapshot of the information currently displayed by the island.
#[derive(Clone, Debug, Default, PartialEq, Eq, Serialize)]
pub struct GlanceState {
    pub(crate) clock: ClockReading,
    pub(crate) battery: BatteryReading,
    pub(crate) weather: WeatherReading,
}
/// Display-ready local time; formatting belongs to the daemon.
#[derive(Clone, Debug, PartialEq, Eq, Serialize)]
pub(crate) struct ClockReading {
    pub time: String,
    pub date: String,
}
impl Default for ClockReading {
    fn default() -> Self {
        Self {
            time: "—:—".into(),
            date: String::new(),
        }
    }
}
/// A missing percentage is an unavailable battery, never a fabricated zero.
#[derive(Clone, Debug, PartialEq, Eq, Serialize)]
pub(crate) struct BatteryReading {
    pub percent: Option<u8>,
    pub charging: bool,
    pub plugged_in: bool,
    pub label: String,
    pub detail: String,
    pub health: Option<u8>,
    pub cycle_count: Option<u32>,
    pub estimate: Option<String>,
}
impl Default for BatteryReading {
    fn default() -> Self {
        Self {
            percent: None,
            charging: false,
            plugged_in: false,
            label: "No battery".into(),
            detail: "Unavailable".into(),
            health: None,
            cycle_count: None,
            estimate: None,
        }
    }
}
/// Current weather conditions, prepared for presentation without QML interpretation.
#[derive(Clone, Debug, PartialEq, Eq, Serialize)]
pub(crate) struct WeatherReading {
    pub temperature: String,
    pub location: String,
    pub condition: String,
    pub attribution: String,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub high: Option<String>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub low: Option<String>,
}
impl Default for WeatherReading {
    fn default() -> Self {
        Self {
            temperature: "—°".into(),
            location: "Tangerang".into(),
            condition: "Weather unavailable".into(),
            attribution: "Weather by Open-Meteo".into(),
            high: None,
            low: None,
        }
    }
}
