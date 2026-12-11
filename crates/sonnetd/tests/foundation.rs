use serde_json::{Value, json};
use sonnet_proto::{Event, Outcome, Request, Response};
use sonnetd::{
    core::{
        DomainEvent, EventBus, IslandService, IslandState, MotionService, Service, ThemeService,
    },
    ipc::{
        ClientStats, Connection, Router,
        builtin::{DaemonHandler, IslandHandler, ThemeHandler},
    },
    lua::{LuaRuntime, ScriptRunner},
    watch::{WalSource, WalWatcher},
};
use std::{
    fs,
    path::PathBuf,
    rc::Rc,
    time::{Duration, SystemTime, UNIX_EPOCH},
};
use tokio::io::{AsyncBufReadExt, AsyncWriteExt, BufReader, DuplexStream, ReadHalf, WriteHalf};

struct Fixture {
    directory: PathBuf,
    bus: Rc<EventBus>,
    island: Rc<IslandService>,
    theme: Rc<ThemeService>,
    router: Rc<Router>,
    stats: Rc<ClientStats>,
    scripts: Rc<ScriptRunner>,
}
impl Fixture {
    fn new() -> Self {
        let nonce = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .unwrap()
            .as_nanos();
        let directory =
            std::env::temp_dir().join(format!("sonnet-test-{}-{nonce}", std::process::id()));
        fs::create_dir(&directory).unwrap();
        fs::write(directory.join("init.lua"), "return 'loaded'").unwrap();
        let bus = Rc::new(EventBus::new());
        let island = Rc::new(IslandService::new(bus.clone()));
        let theme = Rc::new(ThemeService::new(
            Box::new(WalSource::new(directory.join("wal/colors.json"))),
            bus.clone(),
        ));
        let router = Rc::new(Router::new());
        let stats = Rc::new(ClientStats::default());
        let runtime = LuaRuntime::new(
            island.clone(),
            theme.clone(),
            bus.clone(),
            Rc::downgrade(&router),
            Rc::new(sonnetd::config::SettingsStore::new(
                directory.join("settings.json"),
                bus.clone(),
            )),
        )
        .unwrap();
        let scripts = Rc::new(ScriptRunner::new(runtime, directory.join("init.lua")));
        router
            .register("island", Rc::new(IslandHandler::new(island.clone())))
            .unwrap();
        router
            .register("theme", Rc::new(ThemeHandler::new(theme.clone())))
            .unwrap();
        router
            .register(
                "daemon",
                Rc::new(DaemonHandler::new(
                    Rc::downgrade(&router),
                    stats.clone(),
                    island.clone(),
                    theme.clone(),
                    Rc::new(MotionService::new(Rc::new(
                        sonnetd::config::SettingsStore::new(
                            directory.join("settings.json"),
                            bus.clone(),
                        ),
                    ))),
                    scripts.clone(),
                )),
            )
            .unwrap();
        Self {
            directory,
            bus,
            island,
            theme,
            router,
            stats,
            scripts,
        }
    }
    fn connect(
        &self,
    ) -> (
        BufReader<ReadHalf<DuplexStream>>,
        WriteHalf<DuplexStream>,
        tokio::task::JoinHandle<sonnetd::Result<()>>,
    ) {
        let (client, server) = tokio::io::duplex(131_072);
        let (read, write) = tokio::io::split(server);
        let connection = Connection::new(
            read,
            write,
            self.router.clone(),
            self.bus.clone(),
            self.stats.clone(),
        );
        let task = tokio::task::spawn_local(connection.run());
        let (read, write) = tokio::io::split(client);
        (BufReader::new(read), write, task)
    }
    fn run(&self, source: &str) -> sonnetd::Result<Value> {
        self.scripts.run(source, "@test.lua", &json!([]))
    }
    fn wal(&self, bg: &str) {
        fs::create_dir_all(self.directory.join("wal")).unwrap();
        let temporary = self.directory.join("wal/next.json");
        fs::write(&temporary,json!({"special":{"background":bg,"foreground":"#eeeeee"},"colors":{"color4":"#88aaff"}}).to_string()).unwrap();
        fs::rename(temporary, self.directory.join("wal/colors.json")).unwrap();
    }
}
impl Drop for Fixture {
    fn drop(&mut self) {
        let _ = fs::remove_dir_all(&self.directory);
    }
}
async fn send(write: &mut WriteHalf<DuplexStream>, request: Request) {
    let mut bytes = serde_json::to_vec(&request).unwrap();
    bytes.push(b'\n');
    write.write_all(&bytes).await.unwrap();
}
async fn line(reader: &mut BufReader<ReadHalf<DuplexStream>>) -> String {
    let mut line = String::new();
    tokio::time::timeout(Duration::from_secs(2), reader.read_line(&mut line))
        .await
        .unwrap()
        .unwrap();
    line
}
fn success(response: &str) -> Value {
    match serde_json::from_str::<Response>(response).unwrap().outcome {
        Outcome::Success { result } => result,
        Outcome::Failure { error } => panic!("{}: {}", error.code, error.message),
    }
}

#[tokio::test(flavor = "current_thread")]
async fn connection_snapshot_events_counts_and_partial_frames() {
    tokio::task::LocalSet::new()
        .run_until(async {
            let f = Fixture::new();
            let (mut read, mut write, task) = f.connect();
            send(
                &mut write,
                Request::new(
                    1,
                    "daemon",
                    "subscribe",
                    vec![json!({"events":["island.changed"],"client":"qml"})],
                ),
            )
            .await;
            let snapshot = success(&line(&mut read).await);
            assert_eq!(snapshot["island"], "collapsed");
            assert_eq!(snapshot["glance"]["weather"]["location"], "Tangerang");
            assert_eq!(f.stats.qml_clients(), 1);
            // A push can interrupt a partial read without losing already received bytes.
            write.write_all(b"{\"version\":1,\"id\":2,").await.unwrap();
            tokio::task::yield_now().await;
            f.island.set(IslandState::ControlCenter);
            let event: Event = serde_json::from_str(&line(&mut read).await).unwrap();
            assert_eq!(event.event, "island.changed");
            assert_eq!(event.data, "control-center");
            write
                .write_all(b"\"target\":\"island\",\"fn\":\"get\",\"args\":[]}\n")
                .await
                .unwrap();
            assert_eq!(success(&line(&mut read).await), "control-center");
            // Invalid subscription must leave the previous subscription intact.
            send(
                &mut write,
                Request::new(3, "daemon", "subscribe", vec![json!({"events":[7]})]),
            )
            .await;
            let bad: Response = serde_json::from_str(&line(&mut read).await).unwrap();
            assert!(matches!(bad.outcome, Outcome::Failure { .. }));
            assert_eq!(f.stats.qml_clients(), 1);
            send(&mut write, Request::new(4, "island", "toggle", vec![])).await;
            assert_eq!(success(&line(&mut read).await), "collapsed");
            let toggled: Event = serde_json::from_str(&line(&mut read).await).unwrap();
            assert_eq!(toggled.event, "island.changed");
            assert_eq!(toggled.data, "collapsed");
            drop(read);
            drop(write);
            task.await.unwrap().unwrap();
            assert_eq!(f.stats.clients(), 0);
            assert_eq!(f.stats.qml_clients(), 0);
        })
        .await;
}

#[tokio::test(flavor = "current_thread")]
async fn malformed_version_and_oversize_frames_are_contained() {
    tokio::task::LocalSet::new()
        .run_until(async {
            let f = Fixture::new();
            let (mut read, mut write, task) = f.connect();
            write.write_all(b"garbage\n").await.unwrap();
            let bad: Response = serde_json::from_str(&line(&mut read).await).unwrap();
            assert_eq!(bad.id, 0);
            let mut request = Request::new(9, "island", "get", vec![]);
            request.version = 99;
            send(&mut write, request).await;
            let bad: Response = serde_json::from_str(&line(&mut read).await).unwrap();
            assert!(
                matches!(bad.outcome,Outcome::Failure {error} if error.code=="unsupported_version")
            );
            send(&mut write, Request::new(10, "island", "get", vec![])).await;
            assert_eq!(success(&line(&mut read).await), "collapsed");
            write.write_all(&vec![b'x'; 65_537]).await.unwrap();
            assert!(task.await.unwrap().is_err());
            assert_eq!(f.stats.clients(), 0);
        })
        .await;
}

#[tokio::test(flavor = "current_thread")]
async fn lua_registration_errors_sandbox_and_reload() {
    tokio::task::LocalSet::new().run_until(async {
        let f=Fixture::new();
        assert_eq!(f.run(include_str!("../../../examples/ipc_register.lua")).unwrap(),"Registered example: hello, add, state");
        assert_eq!(f.router.call("example","add",&[json!(2),json!(3)]).unwrap(),5);
        assert!(f.router.list().as_array().unwrap().iter().any(|v|v["target"]=="example" && v["origin"]=="lua"));
        assert_eq!(f.run("return os == nil and io == nil and debug == nil and package == nil and load == nil and dofile == nil and loadfile == nil and coroutine == nil and pcall == nil and xpcall == nil").unwrap(),true);
        let error=f.run("local function fail() error('contained') end; fail()").unwrap_err().to_string();
        assert!(error.contains("stack traceback"));assert!(error.contains("test.lua"));
        assert!(f.run("while true do end").unwrap_err().to_string().contains("instruction budget"));
        assert!(f.run("return string.rep('x', 16000000)").is_err());
        assert_eq!(f.run("return 42").unwrap(),42);
        assert!(f.run("sonnet.ipc.register('daemon', {hijack=function() end})").is_err());
        assert!(f.run("local t={};t.self=t;return t").is_err());
        assert_eq!(f.scripts.reload().unwrap(),"loaded");
        assert!(f.router.call("example","add",&[]).is_err());
        assert_eq!(f.router.list().as_array().unwrap().len(),3);
    }).await;
}

#[tokio::test(flavor = "current_thread")]
async fn timers_events_exec_notify_and_cancellation() {
    tokio::task::LocalSet::new().run_until(async {
        let f=Fixture::new();let mut events=f.bus.subscribe();
        f.run("sonnet.on('island.changed', function(s) sonnet.notify{state=s} end); sonnet.timer(1,function() sonnet.island.set('expanded') end)").unwrap();
        let event=tokio::time::timeout(Duration::from_secs(1),events.recv()).await.unwrap().unwrap();
        f.scripts.dispatch(&event);
        assert!(matches!(&*events.recv().await.unwrap(),DomainEvent::Notification(v) if v["state"]=="control-center"));
        f.run("sonnet.timer(1,function() error('timer failure') end)").unwrap();
        assert!(matches!(&*tokio::time::timeout(Duration::from_secs(1),events.recv()).await.unwrap().unwrap(),DomainEvent::LuaError(s) if s.contains("timer failure") && s.contains("stack traceback")));
        f.run("sonnet.interval(1,function() sonnet.notify{tick=true} end)").unwrap();
        tokio::time::timeout(Duration::from_secs(1),events.recv()).await.unwrap().unwrap();
        f.scripts.reload().unwrap();
        while events.try_recv().is_ok() {}
        assert!(tokio::time::timeout(Duration::from_millis(20),events.recv()).await.is_err());
        f.run("sonnet.exec('/bin/true', {})").unwrap();
        assert!(matches!(&*tokio::time::timeout(Duration::from_secs(1),events.recv()).await.unwrap().unwrap(),DomainEvent::ExecExited {code:Some(0),..}));
    }).await;
}

#[tokio::test(flavor = "current_thread")]
async fn wal_missing_directories_atomic_replacement_change_only_and_invalid_preservation() {
    tokio::task::LocalSet::new()
        .run_until(async {
            let f = Fixture::new();
            let mut events = f.bus.subscribe();
            let mut watcher = WalWatcher::new(f.directory.join("wal/colors.json"), f.theme.clone());
            watcher.start().unwrap();
            f.wal("#112233");
            assert!(matches!(
                &*tokio::time::timeout(Duration::from_secs(2), events.recv())
                    .await
                    .unwrap()
                    .unwrap(),
                DomainEvent::ThemeChanged(_)
            ));
            let previous = f.theme.get();
            f.wal("#112233");
            assert!(
                tokio::time::timeout(Duration::from_millis(250), events.recv())
                    .await
                    .is_err()
            );
            fs::write(f.directory.join("wal/colors.json"), "bad JSON").unwrap();
            assert!(
                tokio::time::timeout(Duration::from_millis(250), events.recv())
                    .await
                    .is_err()
            );
            assert_eq!(f.theme.get(), previous);
            fs::remove_dir_all(f.directory.join("wal")).unwrap();
            tokio::time::sleep(Duration::from_millis(150)).await;
            f.wal("#334455");
            assert!(matches!(
                &*tokio::time::timeout(Duration::from_secs(2), events.recv())
                    .await
                    .unwrap()
                    .unwrap(),
                DomainEvent::ThemeChanged(_)
            ));
            watcher.stop();
        })
        .await;
}

#[test]
#[ignore = "manual z versus 3 release-profile comparison"]
fn release_profile_workload() {
    let f = Fixture::new();
    f.run(include_str!("../../../examples/ipc_register.lua"))
        .unwrap();
    let request = Request::new(1, "example", "add", vec![json!(21), json!(21)]);
    let mut samples = Vec::with_capacity(5);
    for _ in 0..5 {
        let begin = std::time::Instant::now();
        for _ in 0..10_000 {
            let bytes = serde_json::to_vec(std::hint::black_box(&request)).unwrap();
            let decoded: Request = serde_json::from_slice(&bytes).unwrap();
            let result = f
                .router
                .call(&decoded.target, &decoded.function, &decoded.args)
                .unwrap();
            let bytes = serde_json::to_vec(&Response::success(decoded.id, result)).unwrap();
            std::hint::black_box(serde_json::from_slice::<Response>(&bytes).unwrap());
        }
        samples.push(begin.elapsed().as_nanos() / 10_000);
    }
    samples.sort();
    println!(
        "PROFILE_BENCH median_ns_per_call={} samples={samples:?}",
        samples[2]
    );
}
