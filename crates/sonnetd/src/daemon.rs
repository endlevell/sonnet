use crate::{
    Result,
    config::{HyprlandSettings, HyprlandSettingsWorker, Paths, SettingsPersistence, SettingsStore},
    core::{
        AppCatalog, CaptureService, ClipboardService, ControlCenter, EventBus, IslandService,
        LauncherService, MotionService, Notifications, Picker, PowerMenu, Recorder, Service,
        ThemeService, WallpaperApplier, WallpaperCatalog, WallpaperService,
    },
    ipc::{
        ClientStats, Connection, IpcServer, Router,
        builtin::{
            CaptureHandler, ClipboardHandler, ControlHandler, DaemonHandler, DockHandler,
            FocusHandler, IslandHandler, LauncherHandler, LockHandler, LyricsHandler,
            MediaQueueHandler, MotionHandler, NotificationHandler, OnboardingHandler,
            OverviewHandler, PickerHandler, PowerHandler, RecorderHandler, SettingsHandler,
            ThemeHandler, VisualizerHandler, WallpaperHandler,
        },
    },
    lua::{LuaRuntime, ScriptRunner},
    services::{
        Backlight, ClipboardCapture, ClockService, DesktopControls, HardwareMonitor,
        WeatherService, run_notification_bus,
    },
    watch::{WalSource, WalWatcher},
};
use std::{future::Future, rc::Rc};
use tokio::task::JoinSet;
/// Composition root: wires owned services and drives the single-threaded reactor.
pub struct Daemon {
    server: IpcServer,
    router: Rc<Router>,
    bus: Rc<EventBus>,
    picker: Rc<Picker>,
    stats: Rc<ClientStats>,
    watcher: WalWatcher,
    scripts: Rc<ScriptRunner>,
    data_services: Vec<Box<dyn Service>>,
    launcher: Rc<LauncherService>,
    wallpaper: Rc<WallpaperService>,
    control: Rc<ControlCenter>,
    notifications: Rc<Notifications>,
    clipboard: Rc<ClipboardService>,
}
impl Daemon {
    pub fn new(paths: Paths) -> Result<Self> {
        let server = IpcServer::new(paths.socket.clone())?;
        paths.generate_defaults()?;
        let bus = Rc::new(EventBus::new());
        let settings = Rc::new(SettingsStore::new(
            paths.config.join("settings.json"),
            bus.clone(),
        ));
        let hyprland = Rc::new(HyprlandSettings::new(
            paths.hypr_config,
            settings.clone(),
            bus.clone(),
        ));
        let island = Rc::new(IslandService::new(bus.clone()));
        let launcher = Rc::new(LauncherService::new(
            AppCatalog::new(),
            island.clone(),
            bus.clone(),
            settings.clone(),
        ));
        let theme = Rc::new(ThemeService::new(
            Box::new(WalSource::new(paths.wal.clone())),
            bus.clone(),
        ));
        if let Err(e) = theme.reload() {
            eprintln!("sonnetd: keeping default palette: {e}");
        }
        let router = Rc::new(Router::new());
        let stats = Rc::new(ClientStats::default());
        router.register(
            "dock",
            Rc::new(DockHandler::new(
                launcher.clone(),
                settings.clone(),
                bus.clone(),
            )),
        )?;
        router.register(
            "overview",
            Rc::new(OverviewHandler::new(
                island.clone(),
                settings.clone(),
                paths.runtime.clone(),
            )),
        )?;
        let power = Rc::new(PowerMenu::new(island.clone(), bus.clone()));
        router.register("power", Rc::new(PowerHandler::new(power, stats.clone())))?;
        router.register(
            "capture",
            Rc::new(CaptureHandler::new(Rc::new(CaptureService::new(
                island.clone(),
                bus.clone(),
                paths.home.clone(),
            )))),
        )?;
        router.register(
            "recorder",
            Rc::new(RecorderHandler::new(
                Rc::new(Recorder::new(
                    settings.clone(),
                    bus.clone(),
                    paths.runtime.clone(),
                    paths.home.clone(),
                )),
                stats.clone(),
            )),
        )?;
        let clipboard = Rc::new(ClipboardService::new(
            paths.clipboard_history,
            paths.runtime,
            island.clone(),
            settings.clone(),
        ));
        router.register(
            "clipboard",
            Rc::new(ClipboardHandler::new(clipboard.clone())),
        )?;
        let notifications = Rc::new(Notifications::new(bus.clone(), settings.clone()));
        router.register("focus", Rc::new(FocusHandler::new(notifications.clone())))?;
        router.register(
            "notification",
            Rc::new(NotificationHandler::new(notifications.clone())),
        )?;
        let backlight = Rc::new(Backlight::new("/sys/class/backlight".into()));
        let control = Rc::new(ControlCenter::new(
            DesktopControls::new(backlight.clone()),
            notifications.clone(),
            island.clone(),
            bus.clone(),
        ));
        router.register(
            "control",
            Rc::new(ControlHandler::new(control.clone(), backlight.clone())),
        )?;
        router.register(
            "settings",
            Rc::new(SettingsHandler::new(
                settings.clone(),
                bus.clone(),
                hyprland.clone(),
            )),
        )?;
        router.register(
            "visualizer",
            Rc::new(VisualizerHandler::new(settings.clone())),
        )?;
        router.register(
            "onboarding",
            Rc::new(OnboardingHandler::new(settings.clone(), bus.clone())),
        )?;
        let motion = Rc::new(MotionService::new(settings.clone()));
        router.register("motion", Rc::new(MotionHandler::new(motion.clone())))?;
        let wallpaper = Rc::new(WallpaperService::new(
            WallpaperCatalog::new(paths.wallpaper_directory),
            WallpaperApplier::new(
                paths.wallpaper_helper,
                paths.wallpaper_palette,
                paths.wal.clone(),
                theme.clone(),
            ),
            paths.wallpaper_saved,
            island.clone(),
            bus.clone(),
        ));
        router.register(
            "wallpaper",
            Rc::new(WallpaperHandler::new(wallpaper.clone())),
        )?;
        router.register(
            "lock",
            Rc::new(LockHandler::new(bus.clone(), stats.clone())),
        )?;
        let runtime = LuaRuntime::new(
            island.clone(),
            theme.clone(),
            bus.clone(),
            Rc::downgrade(&router),
            settings.clone(),
        )?;
        let scripts = Rc::new(ScriptRunner::new(runtime, paths.config.join("init.lua")));
        router.register("island", Rc::new(IslandHandler::new(island.clone())))?;
        router.register("launcher", Rc::new(LauncherHandler::new(launcher.clone())))?;
        router.register("lyrics", Rc::new(LyricsHandler))?;
        router.register("queue", Rc::new(MediaQueueHandler))?;
        router.register("theme", Rc::new(ThemeHandler::new(theme.clone())))?;
        router.register(
            "daemon",
            Rc::new(DaemonHandler::new(
                Rc::downgrade(&router),
                stats.clone(),
                island.clone(),
                theme.clone(),
                motion,
                scripts.clone(),
            )),
        )?;
        let picker = Rc::new(Picker::new(bus.clone(), island.clone()));
        router.register(
            "picker",
            Rc::new(PickerHandler::new(picker.clone(), stats.clone())),
        )?;
        let watcher = WalWatcher::new(paths.wal, theme);
        let mut data_services: Vec<Box<dyn Service>> = vec![
            Box::new(SettingsPersistence::new(settings.clone())),
            Box::new(HyprlandSettingsWorker::new(hyprland)),
            Box::new(ClockService::new(
                island.clone(),
                settings.clone(),
                bus.clone(),
            )),
            Box::new(HardwareMonitor::new(island.clone(), backlight, bus.clone())),
            Box::new(WeatherService::new(island, bus.clone(), settings.clone())),
        ];
        if let Some(root) = std::env::var_os("SONNET_DESKTOP_ROOT")
            .map(std::path::PathBuf::from)
            .filter(|path| path.is_absolute())
        {
            data_services.push(Box::new(ClipboardCapture::new(
                root.join("integrations/hyprland/desktop"),
                settings,
                bus.clone(),
            )));
        }
        Ok(Self {
            server,
            router,
            bus,
            picker,
            stats,
            watcher,
            scripts,
            data_services,
            launcher,
            wallpaper,
            control,
            notifications,
            clipboard,
        })
    }
    pub async fn run(self) -> Result<()> {
        let mut terminate =
            tokio::signal::unix::signal(tokio::signal::unix::SignalKind::terminate())?;
        self.run_until(async move {
            tokio::select! {_=tokio::signal::ctrl_c()=>{},_=terminate.recv()=>{}}
        })
        .await
    }
    pub async fn run_until(mut self, shutdown: impl Future<Output = ()>) -> Result<()> {
        self.watcher.start()?;
        for service in &mut self.data_services {
            if let Err(e) = service.start() {
                eprintln!("sonnetd: island data service: {e}");
            }
        }
        let mut events = self.bus.subscribe();
        let notification_task =
            tokio::task::spawn_local(run_notification_bus(self.notifications.clone()));
        if let Err(e) = self.scripts.reload() {
            eprintln!("sonnetd: startup Lua error: {e}");
        }
        self.server.announce()?;
        let mut clients = JoinSet::new();
        tokio::pin!(shutdown);
        loop {
            tokio::select! {
                _=&mut shutdown=>break,
                stream=self.server.accept()=>{
                    let stream=stream?;
                    if clients.len()>=64 {drop(stream);continue;}
                    let (read, write) = stream.into_split();
                    let connection=Connection::new(read,write,self.router.clone(),self.bus.clone(),self.stats.clone());
                    clients.spawn_local(async move {if let Err(e)=connection.run().await {eprintln!("sonnetd: client disconnected: {e}");}});
                }
                event=events.recv()=>match event {
                    Ok(e)=>{
                        if matches!(&*e, crate::core::DomainEvent::IslandChanged(_)) {
                            self.picker.mode_changed();
                        }
                        self.launcher.handle_event(&e);
                        self.wallpaper.handle_event(&e);
                        self.control.handle_event(&e);
                        self.notifications.handle_event(&e);
                        self.clipboard.handle_event(&e);
                        self.scripts.dispatch(&e);
                    }
                    Err(e)=>eprintln!("sonnetd: Lua event stream: {e}"),
                },
                Some(result)=clients.join_next(),if !clients.is_empty()=>{if let Err(e)=result {eprintln!("sonnetd: client task: {e}");}}
            }
        }
        notification_task.abort();
        let _ = notification_task.await;
        self.watcher.stop();
        for service in &mut self.data_services {
            service.stop();
        }
        clients.abort_all();
        while clients.join_next().await.is_some() {}
        Ok(())
    }
}
