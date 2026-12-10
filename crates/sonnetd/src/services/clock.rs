use crate::{
    Error, Result,
    config::SettingsStore,
    core::{ClockReading, DomainEvent, EventBus, IslandService, Service},
};
use std::{
    ffi::CStr,
    io,
    mem::MaybeUninit,
    os::fd::{AsRawFd, FromRawFd, OwnedFd},
    rc::Rc,
    time::{SystemTime, UNIX_EPOCH},
};
use tokio::{
    io::{Interest, unix::AsyncFd},
    sync::broadcast,
    task::JoinHandle,
};

#[derive(Clone, Copy, PartialEq, Eq)]
struct ClockFormat {
    use_24_hour: bool,
    show_seconds: bool,
    date: &'static CStr,
}

impl ClockFormat {
    fn read(settings: &SettingsStore) -> Self {
        Self {
            use_24_hour: settings.flag("clock.use24Hour", true),
            show_seconds: settings.flag("clock.showSeconds", false),
            date: settings.text("clock.dateFormat", "Short weekday", |value| match value {
                "Full weekday" => c"%A, %d %B",
                "ISO" => c"%F",
                "Day / month / year" => c"%d/%m/%Y",
                _ => c"%a, %d %B",
            }),
        }
    }
}

/// A realtime deadline aligned to the selected precision, resilient to clock changes.
pub struct ClockService {
    island: Rc<IslandService>,
    settings: Rc<SettingsStore>,
    bus: Rc<EventBus>,
    task: Option<JoinHandle<()>>,
}
impl ClockService {
    pub fn new(island: Rc<IslandService>, settings: Rc<SettingsStore>, bus: Rc<EventBus>) -> Self {
        Self {
            island,
            settings,
            bus,
            task: None,
        }
    }
}
impl Service for ClockService {
    fn start(&mut self) -> Result<()> {
        if self.task.is_some() {
            return Ok(());
        }
        let format = ClockFormat::read(&self.settings);
        let initial = read_clock(format)?;
        // SAFETY: valid clock/flag constants; success returns a fresh owned descriptor.
        let raw = unsafe {
            libc::timerfd_create(libc::CLOCK_REALTIME, libc::TFD_CLOEXEC | libc::TFD_NONBLOCK)
        };
        if raw < 0 {
            return Err(io::Error::last_os_error().into());
        }
        // SAFETY: raw is fresh and wrapped once; OwnedFd retains it until reactor teardown.
        let owned = unsafe { OwnedFd::from_raw_fd(raw) };
        // SAFETY: OwnedFd always returns the same valid descriptor throughout AsyncFd's lifetime.
        let fd = unsafe { AsyncFd::register_with_interest(owned, Interest::READABLE) }
            .map_err(|e| io::Error::other(e.to_string()))?;
        arm(&fd, format.show_seconds)?;
        self.island.update_clock(initial);
        let island = self.island.clone();
        let events = self.bus.subscribe();
        let settings = self.settings.clone();
        self.task = Some(tokio::task::spawn_local(async move {
            if let Err(e) = run(fd, island.clone(), settings, format, events).await {
                island.update_clock(ClockReading::default());
                eprintln!("sonnetd: clock stopped: {e}");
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
impl Drop for ClockService {
    fn drop(&mut self) {
        self.stop();
    }
}
fn seconds() -> Result<u64> {
    Ok(SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map_err(|e| Error::Config(e.to_string()))?
        .as_secs())
}
fn next_tick(now: u64, seconds: bool) -> Result<libc::time_t> {
    now.checked_add(if seconds { 1 } else { 60 - now % 60 })
        .and_then(|n| n.try_into().ok())
        .ok_or_else(|| Error::Config("clock is out of range".into()))
}
fn read_clock(format: ClockFormat) -> Result<ClockReading> {
    let now: libc::time_t = seconds()?
        .try_into()
        .map_err(|_| Error::Config("clock is out of range".into()))?;
    let mut tm = MaybeUninit::<libc::tm>::uninit();
    // SAFETY: this declaration matches the POSIX libc tzset signature on Linux.
    unsafe extern "C" {
        fn tzset();
    }
    // SAFETY: tzset has no pointer arguments; libc owns its synchronized timezone storage.
    unsafe {
        tzset();
    }
    // SAFETY: now is initialized, tm is writable for a full tm, and is read only after success.
    if unsafe { libc::localtime_r(&now, tm.as_mut_ptr()) }.is_null() {
        return Err(io::Error::last_os_error().into());
    }
    // SAFETY: localtime_r initialized every field on success.
    let tm = unsafe { tm.assume_init() };
    let mut date = [0 as libc::c_char; 64];
    // SAFETY: the buffer and format are valid and tm was initialized above; strftime bounds writes.
    let n = unsafe { libc::strftime(date.as_mut_ptr(), date.len(), format.date.as_ptr(), &tm) };
    if n == 0 {
        return Err(Error::Config("local date formatting failed".into()));
    }
    // SAFETY: a successful strftime terminates within the supplied buffer.
    let date = unsafe { CStr::from_ptr(date.as_ptr()) }
        .to_str()
        .map_err(|e| Error::Config(e.to_string()))?
        .to_owned();
    let hour = if format.use_24_hour {
        tm.tm_hour
    } else {
        (tm.tm_hour + 11) % 12 + 1
    };
    let mut time = format!("{hour:02}:{:02}", tm.tm_min);
    if format.show_seconds {
        use std::fmt::Write as _;
        let _ = write!(time, ":{:02}", tm.tm_sec);
    }
    if !format.use_24_hour {
        time.push_str(if tm.tm_hour < 12 { " AM" } else { " PM" });
    }
    Ok(ClockReading { time, date })
}
fn arm(fd: &AsyncFd<OwnedFd>, show_seconds: bool) -> Result<()> {
    let spec = libc::itimerspec {
        it_interval: libc::timespec {
            tv_sec: 0,
            tv_nsec: 0,
        },
        it_value: libc::timespec {
            tv_sec: next_tick(seconds()?, show_seconds)?,
            tv_nsec: 0,
        },
    };
    // SAFETY: fd is an owned timerfd, spec is initialized, and the optional old-value pointer is null.
    if unsafe {
        libc::timerfd_settime(
            fd.get_ref().as_raw_fd(),
            libc::TFD_TIMER_ABSTIME | libc::TFD_TIMER_CANCEL_ON_SET,
            &spec,
            std::ptr::null_mut(),
        )
    } < 0
    {
        return Err(io::Error::last_os_error().into());
    }
    Ok(())
}
async fn run(
    fd: AsyncFd<OwnedFd>,
    island: Rc<IslandService>,
    settings: Rc<SettingsStore>,
    mut format: ClockFormat,
    mut events: broadcast::Receiver<Rc<DomainEvent>>,
) -> Result<()> {
    loop {
        let mut ready = tokio::select! {
            ready = fd.readable() => ready?,
            event = events.recv() => {
                if matches!(event, Err(broadcast::error::RecvError::Lagged(_)))
                    || event.is_ok_and(|event| matches!(*event, DomainEvent::SettingsChanged(_)))
                {
                    let next = ClockFormat::read(&settings);
                    if next != format {
                        format = next;
                        island.update_clock(read_clock(format)?);
                        arm(&fd, format.show_seconds)?;
                    }
                }
                continue;
            }
        };
        let mut count = 0u64;
        let result = ready.try_io(|inner| {
            // SAFETY: count is writable for exactly eight bytes; this owned descriptor is a timerfd.
            let n = unsafe {
                libc::read(
                    inner.get_ref().as_raw_fd(),
                    (&mut count as *mut u64).cast(),
                    8,
                )
            };
            if n < 0 {
                let e = io::Error::last_os_error();
                if e.raw_os_error() == Some(libc::ECANCELED) {
                    Ok(())
                } else {
                    Err(e)
                }
            } else if n == 8 {
                Ok(())
            } else {
                Err(io::Error::new(
                    io::ErrorKind::UnexpectedEof,
                    "short timerfd read",
                ))
            }
        });
        match result {
            Err(_) => continue,
            Ok(result) => result?,
        };
        drop(ready);
        island.update_clock(read_clock(format)?);
        arm(&fd, format.show_seconds)?;
    }
}
#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn deadlines_align_without_a_second_tick() {
        assert_eq!(next_tick(0, false).unwrap(), 60);
        assert_eq!(next_tick(59, false).unwrap(), 60);
        assert_eq!(next_tick(60, false).unwrap(), 120);
        assert!(next_tick(u64::MAX, false).is_err());
    }
    #[test]
    fn local_clock_is_display_ready() {
        let settings = SettingsStore::new("unused.json".into(), Rc::new(EventBus::new()));
        let c = read_clock(ClockFormat::read(&settings)).unwrap();
        assert_eq!(c.time.len(), 5);
        assert_eq!(&c.time[2..3], ":");
        assert!(!c.date.is_empty());
    }
    #[tokio::test(flavor = "current_thread")]
    async fn native_timer_lifecycle_initializes_the_snapshot() {
        tokio::task::LocalSet::new()
            .run_until(async {
                let bus = Rc::new(EventBus::new());
                let island = Rc::new(IslandService::new(bus.clone()));
                let settings = Rc::new(SettingsStore::new("unused.json".into(), bus.clone()));
                let mut clock = ClockService::new(island.clone(), settings, bus);
                clock.start().unwrap();
                assert_ne!(island.glance()["clock"]["time"], "—:—");
                clock.stop();
                tokio::task::yield_now().await;
            })
            .await;
    }
}
