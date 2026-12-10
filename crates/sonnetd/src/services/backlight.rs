use super::desktop_controls::run;
use std::{fs, path::PathBuf};
use tokio::sync::Mutex;

/// Reads the internal panel and serializes absolute and relative brightness changes.
pub(crate) struct Backlight {
    root: PathBuf,
    changes: Mutex<()>,
}

impl Backlight {
    pub(crate) fn new(root: PathBuf) -> Self {
        Self {
            root,
            changes: Mutex::new(()),
        }
    }

    fn device(&self) -> Option<(String, u32, u32)> {
        fs::read_dir(&self.root)
            .ok()?
            .flatten()
            .filter_map(|entry| {
                let path = entry.path();
                let device = entry.file_name().into_string().ok()?;
                let max: u32 = fs::read_to_string(path.join("max_brightness"))
                    .ok()?
                    .trim()
                    .parse()
                    .ok()?;
                let raw: u32 = fs::read_to_string(path.join("brightness"))
                    .ok()?
                    .trim()
                    .parse()
                    .ok()?;
                (max > 0).then_some((device, raw, max))
            })
            .min_by(|left, right| left.0.cmp(&right.0))
    }

    pub(crate) fn level(&self) -> Option<u8> {
        let (_, raw, max) = self.device()?;
        Some(percent(raw, max))
    }

    pub(crate) async fn set(&self, level: u8) -> Option<u8> {
        self.change(|_| level).await
    }

    pub(crate) async fn step(&self, delta: i8) -> Option<u8> {
        self.change(|level| (i16::from(level) + i16::from(delta)).clamp(1, 100) as u8)
            .await
    }

    async fn change(&self, target: impl FnOnce(u8) -> u8) -> Option<u8> {
        let _guard = self.changes.lock().await;
        let (device, current, max) = self.device()?;
        let previous = percent(current, max);
        let level = target(previous);
        if previous == level {
            return Some(previous);
        }
        // Keep the panel usable at the minimum. Round to the nearest hardware level.
        let raw = ((u64::from(level) * u64::from(max) + 50) / 100).clamp(1, u64::from(max));
        let session_id = std::env::var("XDG_SESSION_ID").unwrap_or_default();
        let session =
            if !session_id.is_empty() && session_id.bytes().all(|b| b.is_ascii_alphanumeric()) {
                &session_id
            } else {
                "auto"
            };
        run(
            "busctl",
            &[
                "--system",
                "--allow-interactive-authorization=no",
                "call",
                "org.freedesktop.login1",
                &format!("/org/freedesktop/login1/session/{session}"),
                "org.freedesktop.login1.Session",
                "SetBrightness",
                "ssu",
                "backlight",
                &device,
                &raw.to_string(),
            ],
        )
        .await?;
        self.level()
    }
}

fn percent(raw: u32, max: u32) -> u8 {
    ((u64::from(raw.min(max)) * 100 + u64::from(max) / 2) / u64::from(max)) as u8
}
