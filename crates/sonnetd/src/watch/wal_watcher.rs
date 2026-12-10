use super::FileWatcher;
use crate::{
    Result,
    core::{Service, ThemeService},
};
use std::{path::PathBuf, rc::Rc};

/// Reloads pywal when its palette file changes.
pub struct WalWatcher(FileWatcher);

impl WalWatcher {
    pub fn new(path: PathBuf, theme: Rc<ThemeService>) -> Self {
        Self(FileWatcher::new(
            path,
            Rc::new(move || {
                if let Err(e) = theme.reload() {
                    eprintln!("sonnetd: keeping previous palette: {e}");
                }
            }),
        ))
    }
}

impl Service for WalWatcher {
    fn start(&mut self) -> Result<()> {
        self.0.start()
    }

    fn stop(&mut self) {
        self.0.stop();
    }
}
