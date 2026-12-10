use crate::{Error, Result, core::ThemeService, watch::WalSource};
use std::{
    fs::{self, OpenOptions},
    io::{Read, Write},
    os::unix::fs::OpenOptionsExt,
    path::{Path, PathBuf},
    process::Stdio,
    rc::Rc,
    time::{Duration, SystemTime, UNIX_EPOCH},
};

/// Adapts the existing owned Hyprland wallpaper pipeline and synchronizes Sonnet's pywal source.
pub struct WallpaperApplier {
    helper: PathBuf,
    palette: PathBuf,
    destination: PathBuf,
    theme: Rc<ThemeService>,
}
impl WallpaperApplier {
    pub fn new(
        helper: PathBuf,
        palette: PathBuf,
        destination: PathBuf,
        theme: Rc<ThemeService>,
    ) -> Self {
        Self {
            helper,
            palette,
            destination,
            theme,
        }
    }
    pub async fn apply(&self, image: &Path) -> Result<()> {
        if !self.helper.is_file() {
            return Err(Error::Config(format!(
                "Wallpaper helper is missing: {}",
                self.helper.display()
            )));
        }
        let mut command = tokio::process::Command::new("bash");
        command
            .arg(&self.helper)
            .arg(image)
            .stdin(Stdio::null())
            .stdout(Stdio::null())
            .stderr(Stdio::inherit())
            .kill_on_drop(true);
        command.process_group(0);
        let mut child = command.spawn()?;
        let pid = child
            .id()
            .ok_or_else(|| Error::Config("wallpaper helper has no process ID".into()))?;
        let mut group = ApplyGroup(Some(pid));
        let status = tokio::time::timeout(Duration::from_secs(120), child.wait()).await;
        let status = match status {
            Ok(Ok(status)) => {
                group.0 = None;
                status
            }
            Ok(Err(e)) => return Err(e.into()),
            Err(_) => {
                drop(group);
                let _ = child.wait().await;
                return Err(Error::Config(
                    "Wallpaper update timed out. Check the daemon log.".into(),
                ));
            }
        };
        if !status.success() {
            return Err(Error::Config(
                "Wallpaper update failed. Check the daemon log.".into(),
            ));
        }
        self.synchronize(image).map_err(|e| {
            Error::Config(format!(
                "Wallpaper set, but Sonnet palette sync failed: {e}"
            ))
        })
    }
    fn synchronize(&self, image: &Path) -> Result<()> {
        let mut bytes = Vec::new();
        fs::File::open(&self.palette)?
            .take(65_537)
            .read_to_end(&mut bytes)?;
        if bytes.len() > 65_536 {
            return Err(Error::Config("generated palette exceeds 64 KiB".into()));
        }
        let value: serde_json::Value = serde_json::from_slice(&bytes)?;
        let generated_for = value["wallpaper"]
            .as_str()
            .ok_or_else(|| Error::Config("generated palette has no wallpaper identity".into()))?;
        if Path::new(generated_for).canonicalize()? != image {
            return Err(Error::Config(
                "generated palette belongs to a different wallpaper".into(),
            ));
        }
        // Validate the exact bytes being published, rather than re-reading a changing source.
        WalSource::parse(&bytes)?;
        let parent = self
            .destination
            .parent()
            .ok_or_else(|| Error::Config("invalid palette destination".into()))?;
        fs::create_dir_all(parent)?;
        let stamp = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .map_err(|e| Error::Config(e.to_string()))?
            .as_nanos();
        let temporary = parent.join(format!(".sonnet-wallpaper-{}-{stamp}", std::process::id()));
        let mut file = OpenOptions::new()
            .write(true)
            .create_new(true)
            .mode(0o600)
            .open(&temporary)?;
        let result = (|| -> Result<()> {
            file.write_all(&bytes)?;
            file.sync_all()?;
            fs::rename(&temporary, &self.destination)?;
            Ok(())
        })();
        let _ = fs::remove_file(&temporary);
        result?;
        self.theme.reload()?;
        Ok(())
    }
}
struct ApplyGroup(Option<u32>);
impl Drop for ApplyGroup {
    fn drop(&mut self) {
        if let Some(pid) = self.0 {
            // SAFETY: this child created its own process group. It is still unreaped here;
            // the guard is disarmed immediately after wait completes, preventing PID reuse.
            unsafe {
                libc::kill(-(pid as i32), libc::SIGKILL);
            }
        }
    }
}
