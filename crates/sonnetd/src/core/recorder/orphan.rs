use std::{
    fs, io,
    os::fd::{AsRawFd, FromRawFd, OwnedFd},
    path::Path,
    time::Duration,
};
use tokio::{io::unix::AsyncFd, time::timeout};

pub(super) async fn stop_stale(runtime: &Path, owner: u32) -> io::Result<bool> {
    let tag = format!("SONNET_RECORDER_RUNTIME={}", runtime.display());
    let mut forced = false;
    for entry in fs::read_dir("/proc")?.flatten() {
        let Ok(pid) = entry.file_name().to_string_lossy().parse::<i32>() else {
            continue;
        };
        let path = entry.path();
        let Ok(fd) = pidfd(pid) else { continue };
        if !is_stale(&path, &tag, owner) {
            continue;
        }
        forced |= stop(fd, libc::SIGINT).await?;
    }
    Ok(forced)
}

// Keep an fd to the exact KMS child so it can be stopped after the recorder is reparented.
pub(super) fn kms_child(runtime: &Path, owner: u32, pid: i32) -> Option<OwnedFd> {
    let path = std::path::PathBuf::from(format!("/proc/{pid}"));
    let expected = format!("SONNET_RECORDER_OWNER={owner}");
    let tag = format!("SONNET_RECORDER_RUNTIME={}", runtime.display());
    let env = String::from_utf8(fs::read(path.join("environ")).ok()?).ok()?;
    let exe = fs::read_link(path.join("exe")).ok()?;
    if exe.file_name()?.to_str()? != "gpu-screen-recorder"
        || !env.split('\0').any(|value| value == expected)
        || !env.split('\0').any(|value| value == tag)
    {
        return None;
    }

    let children = fs::read_to_string(path.join(format!("task/{pid}/children"))).ok()?;
    for child in children.split_ascii_whitespace() {
        let Ok(child) = child.parse::<i32>() else {
            continue;
        };
        let Ok(fd) = pidfd(child) else { continue };
        let Ok(command) = fs::read(format!("/proc/{child}/cmdline")) else {
            continue;
        };
        let binary = command.split(|byte| *byte == 0).next().unwrap_or_default();
        if binary.rsplit(|byte| *byte == b'/').next() == Some(b"gsr-kms-server") {
            return Some(fd);
        }
    }
    None
}

fn pidfd(pid: i32) -> io::Result<OwnedFd> {
    // SAFETY: pidfd_open accepts a PID and zero flags and returns a new fd on success.
    let raw = unsafe { libc::syscall(libc::SYS_pidfd_open, pid, 0) } as i32;
    if raw < 0 {
        return Err(io::Error::last_os_error());
    }
    // SAFETY: the kernel returned a fresh pidfd, now owned by this scope.
    Ok(unsafe { OwnedFd::from_raw_fd(raw) })
}

pub(super) async fn stop(fd: OwnedFd, signal: i32) -> io::Result<bool> {
    // SAFETY: OwnedFd retains the same descriptor until AsyncFd drops it.
    let wait = unsafe { AsyncFd::register_with_interest(fd, tokio::io::Interest::READABLE) }
        .map_err(|error| io::Error::other(error.to_string()))?;
    send_signal(&wait, signal)?;
    match timeout(Duration::from_secs(5), wait.readable()).await {
        Ok(result) => {
            let _ = result?;
            Ok(false)
        }
        Err(_) => {
            send_signal(&wait, libc::SIGKILL)?;
            Ok(true)
        }
    }
}

fn is_stale(path: &Path, tag: &str, current: u32) -> bool {
    let Ok(exe) = fs::read_link(path.join("exe")) else {
        return false;
    };
    if exe.file_name().and_then(|name| name.to_str()) != Some("gpu-screen-recorder") {
        return false;
    }
    let Ok(env) = fs::read(path.join("environ")) else {
        return false;
    };
    let env = String::from_utf8_lossy(&env);
    if !env.split('\0').any(|value| value == tag) {
        return false;
    }
    let owner = env
        .split('\0')
        .find_map(|value| value.strip_prefix("SONNET_RECORDER_OWNER="))
        .and_then(|value| value.parse::<u32>().ok());
    match owner {
        Some(owner) if owner != current => !owner_alive(owner),
        _ => true,
    }
}

fn send_signal(fd: &AsyncFd<OwnedFd>, signal: i32) -> io::Result<()> {
    // SAFETY: the pidfd identifies only the verified recorder. No siginfo or flags are needed.
    let result = unsafe {
        libc::syscall(
            libc::SYS_pidfd_send_signal,
            fd.as_raw_fd(),
            signal,
            std::ptr::null::<libc::siginfo_t>(),
            0,
        )
    };
    if result == 0 {
        return Ok(());
    }
    let error = io::Error::last_os_error();
    if error.raw_os_error() == Some(libc::ESRCH) {
        Ok(())
    } else {
        Err(error)
    }
}

pub(super) fn owner_alive(owner: u32) -> bool {
    fs::read_to_string(format!("/proc/{owner}/stat"))
        .ok()
        .and_then(|stat| {
            stat.rsplit_once(") ")
                .map(|(_, rest)| rest.starts_with(['R', 'S', 'D', 'T', 't', 'I']))
        })
        .unwrap_or(false)
}
