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
        return BatteryReading {
            percent: Some(percent),
            charging,
            plugged_in,
            label: format!("{percent}%"),
            detail: detail.into(),
        };
    }
    BatteryReading::default()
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
