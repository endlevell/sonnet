use crate::{
    Result,
    config::SettingsStore,
    core::{DomainEvent, EventBus, Service},
};
use std::{
    path::{Path, PathBuf},
    process::Stdio,
    rc::Rc,
};
use tokio::{
    process::{Child, Command},
    task::JoinHandle,
};

/// Owns the managed session's clipboard watchers and applies capture limits before storage.
pub(crate) struct ClipboardCapture {
    helper: PathBuf,
    settings: Rc<SettingsStore>,
    bus: Rc<EventBus>,
    task: Option<JoinHandle<()>>,
}

impl ClipboardCapture {
    pub fn new(helper: PathBuf, settings: Rc<SettingsStore>, bus: Rc<EventBus>) -> Self {
        Self {
            helper,
            settings,
            bus,
            task: None,
        }
    }
}

impl Service for ClipboardCapture {
    fn start(&mut self) -> Result<()> {
        if self.task.is_some() {
            return Ok(());
        }
        let mut events = self.bus.subscribe();
        let helper = self.helper.clone();
        let settings = self.settings.clone();
        self.task = Some(tokio::task::spawn_local(async move {
            let mut applied = None;
            let mut watchers = None;
            loop {
                let policy = settings.flag("clipboard.enabled", true).then(|| {
                    (
                        settings.number("clipboard.maxItems", 750),
                        settings.number("clipboard.maxItemMiB", 32) * 1024 * 1024,
                        settings.text("clipboard.ignorePattern", "", str::to_owned),
                    )
                });
                if policy != applied {
                    if let Some((mut text, mut image)) = watchers.take() {
                        stop(&mut text, &mut image).await;
                    }
                    if let Some((count, bytes, pattern)) = &policy {
                        match start_watchers(&helper, *count, *bytes, pattern) {
                            Ok(children) => watchers = Some(children),
                            Err(error) => eprintln!("sonnetd: clipboard capture: {error}"),
                        }
                    }
                    applied = policy;
                    continue;
                }
                loop {
                    match events.recv().await {
                        Ok(event) if matches!(&*event, DomainEvent::SettingsChanged(_)) => break,
                        Err(tokio::sync::broadcast::error::RecvError::Lagged(_)) => break,
                        Err(tokio::sync::broadcast::error::RecvError::Closed) => return,
                        _ => (),
                    }
                }
            }
        }));
        Ok(())
    }

    fn stop(&mut self) {
        if let Some(task) = self.task.take() {
            task.abort();
        }
    }
}

impl Drop for ClipboardCapture {
    fn drop(&mut self) {
        self.stop();
    }
}

fn start_watchers(
    helper: &Path,
    count: u64,
    bytes: u64,
    pattern: &str,
) -> std::io::Result<(Child, Child)> {
    let start = |kind| {
        let mut command = Command::new("wl-paste");
        let parent = std::process::id();
        // SAFETY: the child hook only makes async-signal-safe syscalls before exec.
        unsafe {
            command.pre_exec(move || {
                if libc::prctl(libc::PR_SET_PDEATHSIG, libc::SIGKILL, 0, 0, 0) < 0 {
                    return Err(std::io::Error::last_os_error());
                }
                if libc::getppid() as u32 != parent {
                    return Err(std::io::ErrorKind::Interrupted.into());
                }
                Ok(())
            });
        }
        command
            .process_group(0)
            .args(["--type", kind, "--watch"])
            .arg(helper)
            .args([
                "clipboard",
                "store",
                kind,
                &count.to_string(),
                &bytes.to_string(),
                pattern,
            ])
            .stdin(Stdio::null())
            .stdout(Stdio::null())
            .kill_on_drop(true)
            .spawn()
    };
    Ok((start("text")?, start("image")?))
}

async fn stop(text: &mut Child, image: &mut Child) {
    for child in [&mut *text, &mut *image] {
        if let Some(pid) = child.id() {
            // SAFETY: each unreaped child leads a dedicated process group created above.
            unsafe { libc::kill(-(pid as i32), libc::SIGKILL) };
        }
    }
    let _ = tokio::join!(text.wait(), image.wait());
}
