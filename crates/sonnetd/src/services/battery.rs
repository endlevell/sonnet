use crate::core::BatteryReading;
use std::{fs, path::Path};

pub(super) fn read_battery(root: &Path) -> BatteryReading {
    let Ok(entries) = fs::read_dir(root) else {
        return BatteryReading::default();
    };
    let mut paths: Vec<_> = entries.filter_map(|r| r.ok().map(|e| e.path())).collect();
    paths.sort();
    for path in &paths {
        let text = |name| supply_text(path, name);
        if text("type") != "Battery" || text("scope") == "Device" || text("present") == "0" {
            continue;
        }
        let Some(percent) = text("capacity").parse::<u8>().ok().filter(|p| *p <= 100) else {
            continue;
        };
        let status = text("status");
        let charging = status == "Charging";
        let plugged_in = charging || paths.iter().any(|path| external_power_online(path));
        let detail = match status.as_str() {
            "Full" => "Fully charged",
            "Charging" => "Charging",
            "Discharging" if plugged_in => "Plugged in · Discharging",
            "Discharging" => "On battery",
            "Not charging" if plugged_in => "Plugged in",
            "Not charging" => "Not charging",
            _ => "Battery",
        };
        let health = battery_health(path);
        let cycle_count = supply_text(path, "cycle_count").parse().ok();
        let estimate = if status == "Discharging" && plugged_in {
            None
        } else {
            battery_estimate(path, &status)
        };
        return BatteryReading {
            percent: Some(percent),
            charging,
            plugged_in,
            label: format!("{percent}%"),
            detail: detail.into(),
            health,
            cycle_count,
            estimate,
        };
    }
    BatteryReading::default()
}

fn supply_number(path: &Path, name: &str) -> Option<u64> {
    supply_text(path, name).parse().ok()
}

fn battery_health(path: &Path) -> Option<u8> {
    [
        ("energy_full", "energy_full_design"),
        ("charge_full", "charge_full_design"),
    ]
    .into_iter()
    .find_map(|(full, design)| {
        let full = supply_number(path, full)?;
        let design = supply_number(path, design)?;
        (full > 0 && design > 0).then(|| (full.saturating_mul(100) / design).min(100) as u8)
    })
}

fn battery_estimate(path: &Path, status: &str) -> Option<String> {
    let charging = match status {
        "Charging" => true,
        "Discharging" => false,
        _ => return None,
    };
    let minutes = [
        ("energy_now", "energy_full", "power_now"),
        ("charge_now", "charge_full", "current_now"),
    ]
    .into_iter()
    .find_map(|(now, full, rate)| {
        let now = supply_number(path, now)?;
        let rate = supply_number(path, rate)?;
        let remaining = if charging {
            supply_number(path, full)?.checked_sub(now)?
        } else {
            now
        };
        (remaining > 0 && rate > 0).then(|| remaining.saturating_mul(60).div_ceil(rate))
    })?;
    match minutes {
        1..=59 => Some(format!("{minutes}m")),
        60..=1440 => Some(format!("{}h {:02}m", minutes / 60, minutes % 60)),
        _ => None,
    }
}

fn supply_text(path: &Path, name: &str) -> String {
    fs::read_to_string(path.join(name))
        .unwrap_or_default()
        .trim()
        .to_owned()
}

fn external_power_online(path: &Path) -> bool {
    let kind = supply_text(path, "type");
    (matches!(kind.as_str(), "Mains" | "Wireless") || kind.starts_with("USB"))
        && supply_text(path, "scope") != "Device"
        && supply_text(path, "online") == "1"
}
#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn absent_or_invalid_battery_is_not_zero_percent() {
        let root = std::env::temp_dir().join(format!("sonnet-battery-{}", std::process::id()));
        let battery = root.join("BAT0");
        fs::create_dir_all(&battery).unwrap();
        fs::write(battery.join("type"), "Battery").unwrap();
        fs::write(battery.join("capacity"), "75").unwrap();
        fs::write(battery.join("status"), "Charging").unwrap();
        let reading = read_battery(&root);
        assert_eq!(reading.percent, Some(75));
        assert!(reading.charging);
        fs::write(battery.join("capacity"), "101").unwrap();
        assert_eq!(read_battery(&root).percent, None);
        fs::remove_dir_all(root).unwrap();
    }

    #[test]
    fn battery_metrics_use_matching_units() {
        let root =
            std::env::temp_dir().join(format!("sonnet-battery-metrics-{}", std::process::id()));
        fs::create_dir_all(&root).unwrap();
        for (name, value) in [
            ("energy_now", "15000000"),
            ("energy_full", "30000000"),
            ("charge_full", "4000000"),
            ("charge_full_design", "5000000"),
            ("current_now", "1000000"),
        ] {
            fs::write(root.join(name), value).unwrap();
        }
        assert_eq!(battery_health(&root), Some(80));
        assert_eq!(battery_estimate(&root, "Discharging"), None);
        fs::write(root.join("power_now"), "10000000").unwrap();
        assert_eq!(
            battery_estimate(&root, "Charging").as_deref(),
            Some("1h 30m")
        );
        assert_eq!(battery_estimate(&root, "Full"), None);
        fs::remove_dir_all(root).unwrap();
    }

    #[test]
    fn plugged_in_does_not_require_active_charging() {
        let root =
            std::env::temp_dir().join(format!("sonnet-external-power-{}", std::process::id()));
        let battery = root.join("BAT0");
        let adapter = root.join("AC");
        fs::create_dir_all(&battery).unwrap();
        fs::create_dir_all(&adapter).unwrap();
        fs::write(battery.join("type"), "Battery").unwrap();
        fs::write(battery.join("capacity"), "97").unwrap();
        fs::write(adapter.join("type"), "Mains").unwrap();
        fs::write(adapter.join("online"), "1").unwrap();
        for status in ["Not charging", "Full"] {
            fs::write(battery.join("status"), status).unwrap();
            let reading = read_battery(&root);
            assert!(reading.plugged_in);
            assert!(!reading.charging);
        }
        fs::write(adapter.join("online"), "0").unwrap();
        fs::write(battery.join("status"), "Discharging").unwrap();
        assert!(!read_battery(&root).plugged_in);
        fs::write(adapter.join("online"), "1").unwrap();
        fs::write(adapter.join("scope"), "Device").unwrap();
        assert!(!read_battery(&root).plugged_in);
        fs::remove_dir_all(root).unwrap();
    }
}
