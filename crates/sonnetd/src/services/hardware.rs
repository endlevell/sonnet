use super::{backlight::Backlight, battery::read_battery};
use crate::{
    Result,
    core::{BatteryReading, DomainEvent, EventBus, IslandService, Service},
};
use std::{
    io,
    mem::size_of,
    os::fd::{AsRawFd, FromRawFd, OwnedFd},
    path::Path,
    rc::Rc,
};
use tokio::{
    io::{Interest, unix::AsyncFd},
    task::JoinHandle,
};

const POWER_SUPPLY: &str = "/sys/class/power_supply";

/// Routes kernel hardware changes to their battery and backlight consumers.
pub struct HardwareMonitor {
    island: Rc<IslandService>,
    backlight: Rc<Backlight>,
    bus: Rc<EventBus>,
    task: Option<JoinHandle<()>>,
}
impl HardwareMonitor {
    pub(crate) fn new(
        island: Rc<IslandService>,
        backlight: Rc<Backlight>,
        bus: Rc<EventBus>,
    ) -> Self {
        Self {
            island,
            backlight,
            bus,
            task: None,
        }
    }
}
impl Service for HardwareMonitor {
    fn start(&mut self) -> Result<()> {
        if self.task.is_some() {
            return Ok(());
        }
        // SAFETY: socket uses valid constants and returns a fresh descriptor or -1.
        let raw = unsafe {
            libc::socket(
                libc::AF_NETLINK,
                libc::SOCK_DGRAM | libc::SOCK_CLOEXEC | libc::SOCK_NONBLOCK,
                libc::NETLINK_KOBJECT_UEVENT,
            )
        };
        if raw < 0 {
            return Err(io::Error::last_os_error().into());
        }
        // SAFETY: the successful socket descriptor is wrapped once and retained until drop.
        let owned = unsafe { OwnedFd::from_raw_fd(raw) };
        // SAFETY: an all-zero sockaddr_nl is valid before setting its family and multicast group.
        let mut address: libc::sockaddr_nl = unsafe { std::mem::zeroed() };
        address.nl_family = libc::AF_NETLINK as u16;
        address.nl_groups = 1;
        // SAFETY: address has the correct layout and length for this owned netlink socket.
        if unsafe {
            libc::bind(
                owned.as_raw_fd(),
                (&address as *const libc::sockaddr_nl).cast(),
                size_of::<libc::sockaddr_nl>() as libc::socklen_t,
            )
        } < 0
        {
            return Err(io::Error::last_os_error().into());
        }
        // SAFETY: OwnedFd keeps the same descriptor open throughout AsyncFd's lifetime.
        let fd = unsafe { AsyncFd::register_with_interest(owned, Interest::READABLE) }
            .map_err(|e| io::Error::other(e.to_string()))?;
        // Subscribe before rereading to close the startup race.
        self.island
            .update_battery(read_battery(Path::new(POWER_SUPPLY)));
        let island = self.island.clone();
        let backlight = self.backlight.clone();
        let bus = self.bus.clone();
        self.task = Some(tokio::task::spawn_local(async move {
            if let Err(e) = run(fd, island.clone(), backlight, bus).await {
                island.update_battery(BatteryReading::default());
                eprintln!("sonnetd: hardware monitor stopped: {e}");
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
impl Drop for HardwareMonitor {
    fn drop(&mut self) {
        self.stop();
    }
}
fn hardware_event(port: u32, data: &[u8]) -> (bool, bool) {
    if port != 0 {
        return (false, false);
    }
    match data
        .split(|b| *b == 0)
        .find(|field| field.starts_with(b"SUBSYSTEM="))
    {
        Some(b"SUBSYSTEM=power_supply") => (true, false),
        Some(b"SUBSYSTEM=backlight") => (false, true),
        _ => (false, false),
    }
}

async fn run(
    fd: AsyncFd<OwnedFd>,
    island: Rc<IslandService>,
    backlight: Rc<Backlight>,
    bus: Rc<EventBus>,
) -> Result<()> {
    let mut brightness = backlight.level();
    let mut buffer = [0u8; 8192];
    loop {
        let mut ready = fd.readable().await?;
        let read = ready.try_io(|inner| {
            // SAFETY: initialized sockaddr_nl and length are writable; buffer is valid for its full size.
            let mut sender: libc::sockaddr_nl = unsafe { std::mem::zeroed() };
            let mut length = size_of::<libc::sockaddr_nl>() as libc::socklen_t;
            // SAFETY: all output pointers and lengths refer to live, correctly sized local storage.
            let n = unsafe {
                libc::recvfrom(
                    inner.get_ref().as_raw_fd(),
                    buffer.as_mut_ptr().cast(),
                    buffer.len(),
                    libc::MSG_TRUNC,
                    (&mut sender as *mut libc::sockaddr_nl).cast(),
                    &mut length,
                )
            };
            if n < 0 {
                let e = io::Error::last_os_error();
                if e.raw_os_error() == Some(libc::ENOBUFS) {
                    return Ok((true, true));
                }
                return Err(e);
            }
            if length as usize != size_of::<libc::sockaddr_nl>() || sender.nl_pid != 0 {
                return Ok((false, false));
            }
            if n as usize > buffer.len() {
                return Ok((true, true));
            }
            Ok(hardware_event(sender.nl_pid, &buffer[..n as usize]))
        });
        match read {
            Err(_) => continue,
            Ok(result) => {
                let (power_changed, backlight_changed) = result?;
                if power_changed {
                    island.update_battery(read_battery(Path::new(POWER_SUPPLY)));
                }
                if backlight_changed {
                    let next = backlight.level();
                    if let Some(level) = next
                        && brightness.is_some_and(|previous| level != previous)
                    {
                        bus.publish(DomainEvent::BrightnessChanged(level));
                    }
                    brightness = next;
                }
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn only_kernel_events_can_refresh_hardware() {
        let brightness = b"change@x\0SUBSYSTEM=backlight\0";
        assert_eq!(hardware_event(0, brightness), (false, true));
        assert_eq!(hardware_event(42, brightness), (false, false));
        assert_eq!(
            hardware_event(0, b"change@x\0SUBSYSTEM=power_supply\0"),
            (true, false)
        );
        assert_eq!(hardware_event(0, b"SUBSYSTEM=usb\0"), (false, false));
    }

    #[tokio::test(flavor = "current_thread")]
    async fn a_failed_monitor_keeps_battery_reading_unavailable() {
        tokio::task::LocalSet::new()
            .run_until(async {
                let bus = Rc::new(EventBus::new());
                let island = Rc::new(IslandService::new(bus.clone()));
                let mut monitor = HardwareMonitor::new(
                    island.clone(),
                    Rc::new(Backlight::new("/sys/class/backlight".into())),
                    bus,
                );
                if monitor.start().is_err() {
                    assert!(island.glance()["battery"]["percent"].is_null());
                }
                monitor.stop();
                tokio::task::yield_now().await;
            })
            .await;
    }
}
