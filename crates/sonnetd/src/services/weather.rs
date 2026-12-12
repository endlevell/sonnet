use crate::{
    Error, Result,
    config::SettingsStore,
    core::{DomainEvent, EventBus, IslandService, IslandState, Service, WeatherReading},
};
use serde::Deserialize;
use std::{
    process::Stdio,
    rc::Rc,
    time::{Duration, Instant},
};
use tokio::{io::AsyncReadExt, task::JoinHandle};

/// Demand-refreshed weather; no periodic HTTP worker or polling timer.
pub struct WeatherService {
    island: Rc<IslandService>,
    bus: Rc<EventBus>,
    settings: Rc<SettingsStore>,
    task: Option<JoinHandle<()>>,
}
impl WeatherService {
    pub fn new(island: Rc<IslandService>, bus: Rc<EventBus>, settings: Rc<SettingsStore>) -> Self {
        Self {
            island,
            bus,
            settings,
            task: None,
        }
    }
}
impl Service for WeatherService {
    fn start(&mut self) -> Result<()> {
        if self.task.is_some() {
            return Ok(());
        }
        let mut events = self.bus.subscribe();
        let island = self.island.clone();
        let settings = self.settings.clone();
        self.task = Some(tokio::task::spawn_local(async move {
            let mut location = None;
            let mut url = None;
            let mut last_attempt = None;
            let mut freshness = Duration::from_secs(600);
            'refresh: loop {
                if !settings.flag("weather.enabled", true) {
                    location = None;
                    island.update_weather(WeatherReading {
                        location: String::new(),
                        condition: "Online weather is off".into(),
                        attribution: String::new(),
                        ..Default::default()
                    });
                    while !settings.flag("weather.enabled", true) {
                        if matches!(
                            events.recv().await,
                            Err(tokio::sync::broadcast::error::RecvError::Closed)
                        ) {
                            return;
                        }
                    }
                }
                let current = Location::read(&settings);
                if location.as_ref() != Some(&current) {
                    location = Some(current.clone());
                    url = None;
                    last_attempt = None;
                    island.update_weather(WeatherReading {
                        location: current.city.clone(),
                        ..Default::default()
                    });
                }
                if last_attempt.is_none_or(|at: Instant| at.elapsed() >= freshness) {
                    last_attempt = Some(Instant::now());
                    let changes = async {
                        loop {
                            if matches!(
                                events.recv().await,
                                Err(tokio::sync::broadcast::error::RecvError::Closed)
                            ) {
                                return false;
                            }
                            if !settings.flag("weather.enabled", true)
                                || Location::read(&settings) != current
                            {
                                return true;
                            }
                        }
                    };
                    let result = tokio::select! {
                        biased;
                        changed = changes => if changed { continue 'refresh } else { return },
                        result = fetch(&current, &mut url) => result,
                    };
                    match result {
                        Ok(weather) => {
                            freshness = Duration::from_secs(600);
                            island.update_weather(weather);
                        }
                        Err(error) => {
                            freshness = Duration::from_secs(30);
                            eprintln!("sonnetd: weather: {error}");
                            island.update_weather(WeatherReading {
                                location: current.city.clone(),
                                ..Default::default()
                            });
                        }
                    }
                }
                loop {
                    match events.recv().await {
                        Ok(event)
                            if matches!(
                                &*event,
                                DomainEvent::IslandChanged(
                                    IslandState::ControlCenter | IslandState::Widgets
                                )
                            ) =>
                        {
                            break;
                        }
                        Ok(event)
                            if matches!(&*event, DomainEvent::SettingsChanged(_))
                                && (!settings.flag("weather.enabled", true)
                                    || Location::read(&settings) != current) =>
                        {
                            break;
                        }
                        Err(tokio::sync::broadcast::error::RecvError::Lagged(_)) => break,
                        Ok(_) => {}
                        Err(tokio::sync::broadcast::error::RecvError::Closed) => return,
                    }
                }
            }
        }));
        Ok(())
    }
    fn stop(&mut self) {
        if let Some(task) = self.task.take() {
            task.abort();
        }
    }
}
impl Drop for WeatherService {
    fn drop(&mut self) {
        self.stop();
    }
}
async fn get(url: &str) -> Result<Vec<u8>> {
    let mut child = tokio::process::Command::new("curl")
        .args([
            "--disable",
            "--fail",
            "--silent",
            "--show-error",
            "--proto",
            "=https",
            "--connect-timeout",
            "4",
            "--max-time",
            "10",
            url,
        ])
        .stdin(Stdio::null())
        .stdout(Stdio::piped())
        .stderr(Stdio::null())
        .kill_on_drop(true)
        .spawn()?;
    let mut output = Vec::with_capacity(2048);
    let stdout = child
        .stdout
        .take()
        .ok_or_else(|| Error::Config("weather response pipe unavailable".into()))?;
    stdout.take(8193).read_to_end(&mut output).await?;
    if output.len() > 8192 {
        child.kill().await?;
        return Err(Error::Config("weather response exceeds 8 KiB".into()));
    }
    if !child.wait().await?.success() {
        return Err(Error::Config("weather service unreachable".into()));
    }
    Ok(output)
}
#[derive(Deserialize)]
struct Places {
    #[serde(default)]
    results: Vec<Place>,
}
#[derive(Deserialize)]
struct Place {
    latitude: f64,
    longitude: f64,
}
#[derive(Clone, PartialEq, Eq)]
struct Location {
    city: String,
    country: String,
}

impl Location {
    fn read(settings: &SettingsStore) -> Self {
        Self {
            city: settings.text("weather.city", "Tangerang", str::to_owned),
            country: settings.text("weather.country", "ID", str::to_owned),
        }
    }

    fn geocode_url(&self) -> String {
        use std::fmt::Write;
        let mut url = String::from("https://geocoding-api.open-meteo.com/v1/search?name=");
        for byte in self.city.bytes() {
            if byte.is_ascii_alphanumeric() || b"-_.~".contains(&byte) {
                url.push(char::from(byte));
            } else {
                let _ = write!(url, "%{byte:02X}");
            }
        }
        url.push_str("&count=1&language=en&format=json");
        if !self.country.is_empty() {
            url.push_str("&countryCode=");
            url.push_str(&self.country);
        }
        url
    }
}

async fn fetch(location: &Location, url: &mut Option<String>) -> Result<WeatherReading> {
    if url.is_none() {
        let places: Places = serde_json::from_slice(&get(&location.geocode_url()).await?)?;
        let place = places
            .results
            .first()
            .ok_or_else(|| Error::Config(format!("{} was not found", location.city)))?;
        if !place.latitude.is_finite()
            || !(-90.0..=90.0).contains(&place.latitude)
            || !place.longitude.is_finite()
            || !(-180.0..=180.0).contains(&place.longitude)
        {
            return Err(Error::Config("invalid weather coordinates".into()));
        }
        *url = Some(format!(
            "https://api.open-meteo.com/v1/forecast?latitude={}&longitude={}&current=temperature_2m,weather_code&daily=temperature_2m_max,temperature_2m_min&forecast_days=1&temperature_unit=celsius&timezone=auto",
            place.latitude, place.longitude
        ));
    }
    let address = url
        .as_deref()
        .ok_or_else(|| Error::Config("weather URL unavailable".into()))?;
    decode(&get(address).await?, &location.city)
}
fn decode(bytes: &[u8], city: &str) -> Result<WeatherReading> {
    #[derive(Deserialize)]
    struct Response {
        current: Current,
        daily: Option<Daily>,
    }
    #[derive(Deserialize)]
    struct Daily {
        temperature_2m_max: Vec<Option<f64>>,
        temperature_2m_min: Vec<Option<f64>>,
    }
    #[derive(Deserialize)]
    struct Current {
        temperature_2m: f64,
        weather_code: u16,
        time: String,
    }
    let response: Response = serde_json::from_slice(bytes)?;
    let current = response.current;
    if !current.temperature_2m.is_finite()
        || !(-100.0..=100.0).contains(&current.temperature_2m)
        || !valid_observation_time(&current.time)
    {
        return Err(Error::Config("invalid weather reading".into()));
    }
    let condition = match current.weather_code {
        0 => "Clear",
        1 => "Mostly clear",
        2 => "Partly cloudy",
        3 => "Overcast",
        45 | 48 => "Fog",
        51 | 53 | 55 | 56 | 57 => "Drizzle",
        61 | 63 | 65 | 66 | 67 | 80 | 81 | 82 => "Rain",
        71 | 73 | 75 | 77 | 85 | 86 => "Snow",
        95 | 96 | 99 => "Thunderstorms",
        _ => "Current conditions",
    };
    let temperature = |values: &[Option<f64>]| {
        values
            .first()
            .copied()
            .flatten()
            .filter(|value| (-100.0..=100.0).contains(value))
            .map(|value| format!("{value:.0}°"))
    };
    Ok(WeatherReading {
        temperature: format!("{:.0}°", current.temperature_2m),
        location: city.into(),
        condition: condition.into(),
        attribution: format!("Open-Meteo · {}", current.time.replace('T', " ")),
        high: response
            .daily
            .as_ref()
            .and_then(|daily| temperature(&daily.temperature_2m_max)),
        low: response
            .daily
            .as_ref()
            .and_then(|daily| temperature(&daily.temperature_2m_min)),
    })
}
fn valid_observation_time(value: &str) -> bool {
    let bytes = value.as_bytes();
    if !matches!(bytes.len(), 16 | 19) {
        return false;
    }
    bytes.iter().enumerate().all(|(i, c)| match i {
        4 | 7 => *c == b'-',
        10 => *c == b'T',
        13 | 16 => *c == b':',
        _ => c.is_ascii_digit(),
    })
}
#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn geocoding_preserves_city_text_and_filters_country() {
        let location = Location {
            city: "São Paulo & coast".to_owned(),
            country: "BR".to_owned(),
        };
        assert_eq!(
            location.geocode_url(),
            "https://geocoding-api.open-meteo.com/v1/search?name=S%C3%A3o%20Paulo%20%26%20coast&count=1&language=en&format=json&countryCode=BR"
        );
    }

    #[test]
    fn current_conditions_are_bounded_and_display_ready() {
        let reading = decode(
            br#"{"current":{"temperature_2m":28.4,"weather_code":3,"time":"2026-11-29T14:00"}}"#,
            "Tangerang",
        )
        .unwrap();
        assert_eq!(reading.temperature, "28°");
        assert_eq!(reading.location, "Tangerang");
        assert_eq!(reading.condition, "Overcast");
        assert!(
            decode(
                br#"{"current":{"temperature_2m":200,"weather_code":0,"time":"x"}}"#,
                "Tangerang"
            )
            .is_err()
        );
        assert!(decode(b"{}", "Tangerang").is_err());
    }
}
