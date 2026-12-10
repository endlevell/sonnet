use super::{
    DomainEvent, EventBus, IslandService, IslandState, WallpaperApplier, WallpaperCatalog,
    WallpaperPreview, WallpaperSnapshot,
};
use crate::{Error, Result};
use std::{
    cell::{Cell, RefCell},
    fs,
    io::Read,
    path::{Path, PathBuf},
    rc::Rc,
};
use tokio::task::JoinHandle;

/// Owns wallpaper filtering, wraparound and explicit application.
pub struct WallpaperService {
    catalog: RefCell<WallpaperCatalog>,
    applier: Rc<WallpaperApplier>,
    saved: PathBuf,
    island: Rc<IslandService>,
    bus: Rc<EventBus>,
    snapshot: RefCell<WallpaperSnapshot>,
    matches: RefCell<Vec<usize>>,
    generation: Cell<u64>,
    task: RefCell<Option<JoinHandle<()>>>,
    pending: RefCell<Option<PathBuf>>,
}
impl WallpaperService {
    pub fn new(
        catalog: WallpaperCatalog,
        applier: WallpaperApplier,
        saved: PathBuf,
        island: Rc<IslandService>,
        bus: Rc<EventBus>,
    ) -> Self {
        Self {
            catalog: RefCell::new(catalog),
            applier: Rc::new(applier),
            saved,
            island,
            bus,
            snapshot: RefCell::default(),
            matches: RefCell::default(),
            generation: Cell::new(0),
            task: RefCell::default(),
            pending: RefCell::default(),
        }
    }
    pub fn get(&self) -> WallpaperSnapshot {
        self.snapshot.borrow().clone()
    }
    pub fn current_url(&self) -> Option<String> {
        let mut saved = String::new();
        fs::File::open(&self.saved)
            .ok()?
            .take(4097)
            .read_to_string(&mut saved)
            .ok()?;
        let path = saved.trim_end();
        (saved.len() <= 4096 && Path::new(path).is_absolute())
            .then(|| super::wallpaper_catalog::file_url(path))
    }
    pub fn toggle(&self) {
        self.island
            .set(if self.island.get() == IslandState::Wallpaper {
                IslandState::Collapsed
            } else {
                IslandState::Wallpaper
            });
    }
    pub fn handle_event(&self, event: &DomainEvent) {
        if let DomainEvent::IslandChanged(state) = event {
            self.generation.set(self.generation.get().wrapping_add(1));
            if *state != IslandState::Wallpaper {
                return;
            }
            let mut next = self.get();
            next.session = self.generation.get();
            next.position = 0;
            next.error = None;
            next.query.clear();
            let refreshed = self.catalog.borrow_mut().refresh();
            match refreshed {
                Ok(()) => {
                    let mut saved = String::new();
                    if let Ok(file) = fs::File::open(&self.saved) {
                        let _ = file.take(4097).read_to_string(&mut saved);
                    }
                    let catalog = self.catalog.borrow();
                    next.selected = if catalog.files.is_empty() {
                        None
                    } else {
                        Some(
                            catalog
                                .files
                                .iter()
                                .position(|f| f.path == Path::new(saved.trim_end()))
                                .unwrap_or(0),
                        )
                    };
                    next.total = catalog.files.len();
                    *self.matches.borrow_mut() = (0..next.total).collect();
                }
                Err(e) => {
                    eprintln!("sonnetd: wallpaper discovery: {e}");
                    next.error =
                        Some("Can't read ~/Pictures/Wallpaper. Check folder permissions.".into());
                    next.selected = None;
                    next.total = 0;
                    self.matches.borrow_mut().clear();
                }
            }
            self.update_items(&mut next);
            self.publish(next);
        }
    }
    pub fn search(&self, query: &str) -> Result<()> {
        if query.len() > 256 {
            return Err(Error::InvalidArgs(
                "search is limited to 256 UTF-8 bytes".into(),
            ));
        }
        let mut next = self.get();
        if self.island.get() != IslandState::Wallpaper {
            return Err(Error::InvalidArgs("picker is closed".into()));
        }
        if next.query == query {
            return Ok(());
        }
        let previous = next
            .selected
            .and_then(|i| self.matches.borrow().get(i).copied());
        let folded = query.to_lowercase();
        let terms: Vec<_> = folded.split_whitespace().collect();
        let matches: Vec<_> = self
            .catalog
            .borrow()
            .files
            .iter()
            .enumerate()
            .filter_map(|(i, file)| {
                let name = file.name.to_lowercase();
                terms.iter().all(|term| name.contains(term)).then_some(i)
            })
            .collect();
        next.query = query.into();
        next.total = matches.len();
        next.selected = previous
            .and_then(|id| matches.iter().position(|&candidate| candidate == id))
            .or_else(|| (!matches.is_empty()).then_some(0));
        next.position = 0;
        next.error = None;
        *self.matches.borrow_mut() = matches;
        self.update_items(&mut next);
        self.publish(next);
        Ok(())
    }
    pub fn step(&self, direction: i64) -> Result<()> {
        if !matches!(direction, -1 | 1) {
            return Err(Error::InvalidArgs("move expects -1 or 1".into()));
        }
        self.select_offset(direction)
    }
    pub fn select_offset(&self, offset: i64) -> Result<()> {
        if !matches!(offset, -2 | -1 | 1 | 2) {
            return Err(Error::InvalidArgs(
                "select expects a visible side offset".into(),
            ));
        }
        let mut next = self.get();
        if self.island.get() != IslandState::Wallpaper {
            return Err(Error::InvalidArgs("picker is closed".into()));
        }
        if next.total < 2 {
            return Ok(());
        }
        next.selected = Some(
            (next.selected.unwrap_or(0) as i64 + offset).rem_euclid(next.total as i64) as usize,
        );
        next.position = next.position.checked_add(offset).ok_or_else(|| {
            Error::InvalidArgs("reopen the picker to reset its navigation coordinate".into())
        })?;
        next.error = None;
        self.update_items(&mut next);
        self.publish(next);
        Ok(())
    }
    fn update_items(&self, next: &mut WallpaperSnapshot) {
        next.items.clear();
        next.name.clear();
        let catalog = self.catalog.borrow();
        let matches = self.matches.borrow();
        let Some(selected) = next.selected.filter(|&i| i < matches.len()) else {
            return;
        };
        next.name = catalog.files[matches[selected]].name.clone();
        let offsets = if next.total == 1 { 0..=0 } else { -2..=2 };
        next.items.reserve(5);
        for offset in offsets {
            let position =
                (selected as i64 + i64::from(offset)).rem_euclid(matches.len() as i64) as usize;
            let id = matches[position];
            let file = &catalog.files[id];
            next.items.push(WallpaperPreview {
                id,
                offset,
                name: file.name.clone(),
                url: file.url.clone(),
            });
        }
    }
    fn publish(&self, next: WallpaperSnapshot) {
        if *self.snapshot.borrow() == next {
            return;
        }
        *self.snapshot.borrow_mut() = next.clone();
        self.bus.publish(DomainEvent::WallpaperChanged(next));
    }
    pub fn apply(self: &Rc<Self>) -> Result<()> {
        let mut next = self.get();
        if self.island.get() != IslandState::Wallpaper {
            return Err(Error::InvalidArgs("picker is closed".into()));
        }
        let index = next
            .selected
            .and_then(|i| self.matches.borrow().get(i).copied())
            .ok_or_else(|| Error::InvalidArgs("no wallpaper selected".into()))?;
        let image = match self.catalog.borrow().validate(index) {
            Ok(image) => image,
            Err(e) => {
                next.error =
                    Some("This wallpaper is no longer available. Reopen the picker.".into());
                self.publish(next);
                self.finish_pick();
                eprintln!("sonnetd: wallpaper: {e}");
                return Ok(());
            }
        };
        next.error = None;
        next.applying_url = next
            .items
            .iter()
            .find(|preview| preview.offset == 0)
            .map(|preview| preview.url.clone());
        if next.applying {
            // Only the most recent queued choice matters. Concurrent helpers
            // could publish palettes in a different order from the wallpapers.
            *self.pending.borrow_mut() = Some(image);
            self.publish(next);
            self.finish_pick();
            return Ok(());
        }
        next.applying = true;
        self.publish(next);
        self.finish_pick();
        let applier = self.applier.clone();
        let weak = Rc::downgrade(self);
        *self.task.borrow_mut() = Some(tokio::task::spawn_local(async move {
            let mut job = Ok(image);
            loop {
                let result = match job {
                    Ok(image) => applier.apply(&image).await,
                    Err(error) => Err(error),
                };
                if let Err(e) = &result {
                    eprintln!("sonnetd: wallpaper apply: {e}");
                }
                let Some(service) = weak.upgrade() else { break };
                let queued = service.pending.borrow_mut().take();
                if let Some(image) = queued {
                    job = service.catalog.borrow().validate_path(&image);
                    continue;
                }
                let mut next = service.get();
                next.applying = false;
                next.applying_url = None;
                if let Err(e) = result {
                    next.error = Some(e.to_string().chars().take(512).collect());
                }
                service.publish(next);
                break;
            }
        }));
        Ok(())
    }

    fn finish_pick(&self) {
        // Publish the selected preview first. Closing the picker then hands the
        // same decoded image to the apply phase without fading to the old desktop.
        self.island.wallpaper_picked();
        self.island.set(IslandState::Collapsed);
    }
}
impl Drop for WallpaperService {
    fn drop(&mut self) {
        if let Some(task) = self.task.get_mut().take() {
            task.abort();
        }
    }
}
