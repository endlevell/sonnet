use serde_json::{Value, json};
use std::fs;

pub(crate) fn snapshot() -> Value {
    let memory = fs::read_to_string("/proc/meminfo").ok().and_then(|data| {
        let value = |key: &str| {
            data.lines()
                .find_map(|line| line.strip_prefix(key))?
                .split_whitespace()
                .next()?
                .parse::<u64>()
                .ok()
        };
        let total = value("MemTotal:")?;
        let used = total.saturating_sub(value("MemAvailable:")?);
        (total > 0).then_some(json!({
            "used": used as f64 / 1_048_576.0,
            "total": total as f64 / 1_048_576.0,
            "percent": (100 * used / total).min(100)
        }))
    });
    let load = fs::read_to_string("/proc/loadavg").ok().and_then(|data| {
        let averages: Vec<f64> = data
            .split_whitespace()
            .take(3)
            .filter_map(|value| value.parse::<f64>().ok())
            .collect();
        (averages.len() == 3 && averages.iter().all(|n| n.is_finite())).then_some(averages)
    });
    let cpus = std::thread::available_parallelism().map_or(1, std::num::NonZeroUsize::get);
    json!({ "memory": memory, "load": load, "cpus": cpus })
}
