use crate::{Error, Result};
use std::{
    env,
    fs::{self, OpenOptions},
    io::Write,
    os::unix::fs::{MetadataExt, OpenOptionsExt},
    path::PathBuf,
};
/// Resolved XDG paths, injected instead of read repeatedly by services.
#[derive(Clone)]
pub struct Paths {
    pub runtime: PathBuf,
    pub home: PathBuf,
    pub socket: PathBuf,
    pub config: PathBuf,
    pub hypr_config: PathBuf,
    pub wal: PathBuf,
    pub wallpaper_directory: PathBuf,
    pub wallpaper_helper: PathBuf,
    pub wallpaper_palette: PathBuf,
    pub wallpaper_saved: PathBuf,
    pub clipboard_history: PathBuf,
}
impl Paths {
    pub fn new() -> Result<Self> {
        let home = env::var_os("HOME")
            .map(PathBuf::from)
            .filter(|p| p.is_absolute())
            .ok_or_else(|| Error::Config("HOME must be an absolute path".into()))?;
        let runtime = env::var_os("XDG_RUNTIME_DIR")
            .map(PathBuf::from)
            .filter(|p| p.is_absolute())
            .ok_or_else(|| {
                Error::Config("XDG_RUNTIME_DIR must point to a private runtime directory".into())
            })?;
        let meta = fs::symlink_metadata(&runtime)?;
        // SAFETY: getuid has no arguments and does not dereference memory.
        if !meta.is_dir() || meta.uid() != unsafe { libc::getuid() } || meta.mode() & 0o077 != 0 {
            return Err(Error::Config(
                "XDG_RUNTIME_DIR must be an owned, private directory (0700)".into(),
            ));
        }
        let xdg = |key: &str, default: PathBuf| {
            env::var_os(key)
                .map(PathBuf::from)
                .filter(|p| p.is_absolute())
                .unwrap_or(default)
        };
        let state = xdg("XDG_STATE_HOME", home.join(".local/state")).join("hypr");
        let hypr_config = xdg(
            "HYPR_CONFIG_ROOT",
            xdg("XDG_CONFIG_HOME", home.join(".config")).join("hypr"),
        );
        Ok(Self {
            wallpaper_directory: home.join("Pictures/Wallpaper"),
            wallpaper_helper: env::var_os("SONNET_DESKTOP_ROOT")
                .map(PathBuf::from)
                .filter(|path| path.is_absolute())
                .map(|path| path.join("integrations/hyprland/wallpaper/sonnet-restore"))
                .unwrap_or_else(|| hypr_config.join("scripts/wallpaper/restore")),
            hypr_config,
            wallpaper_palette: xdg("XDG_CACHE_HOME", home.join(".cache"))
                .join("hypr/pywal/colors/colors.json"),
            clipboard_history: state.join("clipboard.db"),
            wallpaper_saved: state.join("wallpaper"),
            socket: runtime.join("sonnet.sock"),
            runtime,
            home: home.clone(),
            config: xdg("XDG_CONFIG_HOME", home.join(".config")).join("sonnet"),
            // pywal 3 uses PYWAL_CACHE_DIR rather than XDG_CACHE_HOME.
            wal: xdg("PYWAL_CACHE_DIR", home.join(".cache/wal")).join("colors.json"),
        })
    }
    pub fn generate_defaults(&self) -> Result<()> {
        fs::create_dir_all(&self.config)?;
        match OpenOptions::new()
            .write(true)
            .create_new(true)
            .mode(0o600)
            .open(self.config.join("init.lua"))
        {
            Ok(mut f) => f.write_all(
                b"-- Sonnet startup script. Reload with `sonnet reload`.
",
            )?,
            Err(e) if e.kind() == std::io::ErrorKind::AlreadyExists => {}
            Err(e) => return Err(e.into()),
        }
        Ok(())
    }
}
