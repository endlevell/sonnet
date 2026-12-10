use super::{
    AppCatalog, DomainEvent, EventBus, IslandService, IslandState, LauncherItem, LauncherSnapshot,
};
use crate::{Error, Result, config::SettingsStore};
use std::{
    cell::{Cell, RefCell},
    rc::Rc,
    time::Duration,
};
use tokio::task::JoinHandle;

/// Owns launcher search, bounded selection and native desktop-file activation.
pub struct LauncherService {
    catalog: RefCell<AppCatalog>,
    settings: Rc<SettingsStore>,
    island: Rc<IslandService>,
    bus: Rc<EventBus>,
    snapshot: RefCell<LauncherSnapshot>,
    matches: RefCell<Vec<usize>>,
    selected: Cell<usize>,
    offset: Cell<usize>,
    generation: Cell<u64>,
    task: RefCell<Option<JoinHandle<()>>>,
}
impl LauncherService {
    pub fn new(
        catalog: AppCatalog,
        island: Rc<IslandService>,
        bus: Rc<EventBus>,
        settings: Rc<SettingsStore>,
    ) -> Self {
        Self {
            catalog: RefCell::new(catalog),
            settings,
            island,
            bus,
            snapshot: RefCell::default(),
            matches: RefCell::default(),
            selected: Cell::new(0),
            offset: Cell::new(0),
            generation: Cell::new(0),
            task: RefCell::default(),
        }
    }
    pub(crate) fn catalog<T>(&self, refresh: bool, read: impl FnOnce(&AppCatalog) -> T) -> T {
        // An open launcher holds result indices, so only its own session may refresh them.
        if refresh && self.island.get() != IslandState::Launcher {
            let mut catalog = self.catalog.borrow_mut();
            catalog.refresh();
            return read(&catalog);
        }
        read(&self.catalog.borrow())
    }

    pub fn get(&self) -> LauncherSnapshot {
        self.snapshot.borrow().clone()
    }
    pub fn toggle(&self) {
        self.island
            .set(if self.island.get() == IslandState::Launcher {
                IslandState::Collapsed
            } else {
                IslandState::Launcher
            });
    }
    pub fn handle_event(&self, event: &DomainEvent) {
        if let DomainEvent::IslandChanged(state) = event {
            self.generation.set(self.generation.get().wrapping_add(1));
            if *state == IslandState::Launcher {
                self.catalog.borrow_mut().refresh();
                let _ = self.search_in_session("", self.generation.get());
            }
        } else if matches!(event, DomainEvent::SettingsChanged(_))
            && self.island.get() == IslandState::Launcher
        {
            let mut next = self.get();
            self.update_rows(&mut next);
            self.publish(next);
        }
    }
    pub fn search(&self, query: &str) -> Result<()> {
        let session = self.snapshot.borrow().session;
        self.search_in_session(query, session)
    }
    fn search_in_session(&self, query: &str, session: u64) -> Result<()> {
        if query.len() > 256 {
            return Err(Error::InvalidArgs(
                "search is limited to 256 UTF-8 bytes".into(),
            ));
        }
        *self.matches.borrow_mut() = self.catalog.borrow().matches(query);
        self.selected.set(0);
        self.offset.set(0);
        let mut next = self.get();
        next.session = session;
        next.query = query.into();
        next.error = None;
        self.update_rows(&mut next);
        self.publish(next);
        Ok(())
    }
    pub fn step(&self, direction: i64) -> Result<()> {
        if direction != -1 && direction != 1 {
            return Err(Error::InvalidArgs("move expects -1 or 1".into()));
        }
        let count = self.matches.borrow().len();
        if count == 0 {
            return Ok(());
        }
        self.selected
            .set((self.selected.get() as i64 + direction).rem_euclid(count as i64) as usize);
        let mut next = self.get();
        self.update_rows(&mut next);
        self.publish(next);
        Ok(())
    }
    fn update_rows(&self, next: &mut LauncherSnapshot) {
        let catalog = self.catalog.borrow();
        let hits = self.matches.borrow();
        let visible = self.settings.number("launcher.maxResults", 3) as usize;
        let selected = self.selected.get();
        let offset = self.offset.get().min(hits.len().saturating_sub(visible));
        self.offset
            .set(offset.clamp(selected.saturating_sub(visible - 1), selected));
        next.total = hits.len();
        next.selected = (!hits.is_empty()).then(|| self.selected.get() - self.offset.get());
        next.items = hits
            .iter()
            .skip(self.offset.get())
            .take(visible)
            .map(|&i| {
                let app = &catalog.apps[i];
                LauncherItem {
                    id: app.id.clone(),
                    name: app.name.clone(),
                    detail: app.detail.clone(),
                    icon: app.icon.clone(),
                }
            })
            .collect();
    }
    fn publish(&self, next: LauncherSnapshot) {
        if *self.snapshot.borrow() == next {
            return;
        }
        *self.snapshot.borrow_mut() = next.clone();
        self.bus.publish(DomainEvent::LauncherChanged(next));
    }
    pub fn launch(self: &Rc<Self>, id: Option<&str>) -> Result<()> {
        if self.island.get() != IslandState::Launcher || self.snapshot.borrow().launching {
            return Err(Error::InvalidArgs(
                "launcher is closed or already launching".into(),
            ));
        }
        let path = {
            let catalog = self.catalog.borrow();
            let app = if let Some(id) = id {
                catalog.apps.iter().find(|a| a.id == id)
            } else {
                self.matches
                    .borrow()
                    .get(self.selected.get())
                    .and_then(|&i| catalog.apps.get(i))
            };
            app.map(|a| a.path.clone())
                .ok_or_else(|| Error::InvalidArgs("no application selected".into()))?
        };
        let child = AppCatalog::launch(&path);
        let mut next = self.get();
        let mut child = match child {
            Ok(child) => child,
            Err(e) => {
                eprintln!("sonnetd: could not start gio: {e}");
                next.error = Some("Couldn't start gio. Check that GLib is installed.".into());
                self.publish(next);
                return Ok(());
            }
        };
        next.launching = true;
        next.error = None;
        self.publish(next);
        let generation = self.generation.get();
        let weak = Rc::downgrade(self);
        *self.task.borrow_mut() = Some(tokio::task::spawn_local(async move {
            let result = tokio::time::timeout(Duration::from_secs(5), child.wait()).await;
            if let Some(service) = weak.upgrade() {
                let mut next = service.get();
                next.launching = false;
                if service.generation.get() == generation {
                    match result {
                        Ok(Ok(status)) if status.success() => {
                            service.island.set(IslandState::Collapsed)
                        }
                        _ => {
                            next.error = Some(
                                "Couldn't open app. Check its desktop entry or terminal.".into(),
                            )
                        }
                    }
                }
                service.publish(next);
            }
        }));
        Ok(())
    }
}
impl Drop for LauncherService {
    fn drop(&mut self) {
        if let Some(task) = self.task.get_mut().take() {
            task.abort();
        }
    }
}
