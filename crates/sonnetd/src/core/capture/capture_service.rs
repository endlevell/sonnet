use super::{CaptureSource, desktop_capture::DesktopCapture};
use crate::{
    Error, Result,
    core::{DomainEvent, EventBus, IslandService, IslandState},
};
use serde_json::json;
use std::{cell::Cell, path::PathBuf, rc::Rc};

/// Owns the screenshot island mode and serializes capture jobs.
pub struct CaptureService {
    island: Rc<IslandService>,
    bus: Rc<EventBus>,
    desktop: DesktopCapture,
    saving: Cell<bool>,
}

impl CaptureService {
    pub fn new(island: Rc<IslandService>, bus: Rc<EventBus>, home: PathBuf) -> Self {
        Self {
            island,
            bus,
            desktop: DesktopCapture::new(home),
            saving: Cell::new(false),
        }
    }

    pub fn toggle(&self) {
        self.island
            .set(if self.island.get() == IslandState::Screenshot {
                IslandState::Collapsed
            } else {
                IslandState::Screenshot
            });
    }

    pub fn windows(self: &Rc<Self>, request: u32) -> Result<()> {
        self.check_ready()?;
        let service = self.clone();
        let revision = service.island.revision();
        tokio::task::spawn_local(async move {
            let result = service.desktop.windows().await;
            if service.island.revision() == revision {
                let snapshot = match result {
                    Ok(windows) => json!({"request": request, "windows": windows}),
                    Err(error) => json!({"request": request, "error": error.to_string()}),
                };
                service.bus.publish(DomainEvent::CaptureWindows(snapshot));
            }
        });
        Ok(())
    }

    pub fn save(self: &Rc<Self>, source: CaptureSource, request: u32) -> Result<()> {
        self.check_ready()?;
        self.save_job(source, request, true)
    }

    pub(crate) fn save_area(self: &Rc<Self>, source: CaptureSource, request: u32) -> Result<()> {
        if !matches!(&source, CaptureSource::Area { .. }) {
            return Err(Error::InvalidArgs("Direct capture requires an area".into()));
        }
        self.save_job(source, request, false)
    }

    fn save_job(
        self: &Rc<Self>,
        source: CaptureSource,
        request: u32,
        close_chooser: bool,
    ) -> Result<()> {
        if self.saving.get() {
            return Err(Error::InvalidArgs(
                "A screenshot is already being saved".into(),
            ));
        }
        source.validate()?;
        self.saving.set(true);
        let revision = self.island.revision();
        let service = self.clone();
        tokio::task::spawn_local(async move {
            let result = service.desktop.save(&source).await;
            service.saving.set(false);
            let success = result.is_ok();
            let snapshot = match result {
                Ok((path, copied)) => {
                    json!({"request": request, "path": path.to_string_lossy(), "copied": copied})
                }
                Err(error) => json!({"request": request, "error": error.to_string()}),
            };
            service.bus.publish(DomainEvent::CaptureFinished(snapshot));
            if success && close_chooser && service.island.revision() == revision {
                service.island.set(IslandState::Collapsed);
            }
        });
        Ok(())
    }

    fn check_ready(&self) -> Result<()> {
        if self.island.get() != IslandState::Screenshot {
            return Err(Error::InvalidArgs("The screenshot island is closed".into()));
        }
        if self.saving.get() {
            return Err(Error::InvalidArgs(
                "A screenshot is already being saved".into(),
            ));
        }
        Ok(())
    }
}
