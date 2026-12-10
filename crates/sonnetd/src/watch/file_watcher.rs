use crate::{Error, Result, core::Service};
use std::{
    ffi::{CString, OsString},
    io,
    os::{
        fd::{AsRawFd, FromRawFd, OwnedFd},
        unix::ffi::{OsStrExt, OsStringExt},
    },
    path::{Path, PathBuf},
    rc::Rc,
    time::Duration,
};
use tokio::{io::unix::AsyncFd, task::JoinHandle};
/// Watches a path through replacements and missing ancestor directories.
pub(crate) struct FileWatcher {
    path: PathBuf,
    changed: Rc<dyn Fn()>,
    task: Option<JoinHandle<()>>,
}
impl FileWatcher {
    pub fn new(path: PathBuf, changed: Rc<dyn Fn()>) -> Self {
        Self {
            path,
            changed,
            task: None,
        }
    }
}
impl Service for FileWatcher {
    fn start(&mut self) -> Result<()> {
        if self.task.is_some() {
            return Ok(());
        }
        // SAFETY: inotify_init1 takes only validated flags and returns a fresh descriptor.
        let raw = unsafe { libc::inotify_init1(libc::IN_NONBLOCK | libc::IN_CLOEXEC) };
        if raw < 0 {
            return Err(io::Error::last_os_error().into());
        }
        // SAFETY: raw is a fresh owned fd returned successfully above, wrapped exactly once.
        let owned = unsafe { OwnedFd::from_raw_fd(raw) };
        // SAFETY: OwnedFd keeps the same descriptor open until AsyncFd drops it.
        let fd = unsafe { AsyncFd::register_with_interest(owned, tokio::io::Interest::READABLE) }
            .map_err(|e| io::Error::other(e.to_string()))?;
        let (watch, name) = arm(&fd, &self.path)?;
        // Watch before rereading so startup cannot miss a palette replacement.
        (self.changed)();
        let path = self.path.clone();
        let changed = self.changed.clone();
        self.task = Some(tokio::task::spawn_local(async move {
            if let Err(e) = watch_loop(fd, watch, name, path, changed).await {
                eprintln!("sonnetd: file watch stopped: {e}");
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
impl Drop for FileWatcher {
    fn drop(&mut self) {
        self.stop();
    }
}
fn arm(fd: &AsyncFd<OwnedFd>, path: &Path) -> Result<(i32, OsString)> {
    let mut directory = path
        .parent()
        .ok_or_else(|| Error::Config("watched path has no parent".into()))?;
    let mut name = path
        .file_name()
        .ok_or_else(|| Error::Config("watched path has no filename".into()))?
        .to_owned();
    while !directory.is_dir() {
        name = directory
            .file_name()
            .ok_or_else(|| Error::Config("no existing watched path ancestor".into()))?
            .to_owned();
        directory = directory
            .parent()
            .ok_or_else(|| Error::Config("no watched path ancestor".into()))?;
    }
    let directory =
        CString::new(directory.as_os_str().as_bytes()).map_err(|e| Error::Config(e.to_string()))?;
    let mask = libc::IN_CLOSE_WRITE
        | libc::IN_MOVED_TO
        | libc::IN_MOVED_FROM
        | libc::IN_CREATE
        | libc::IN_DELETE
        | libc::IN_DELETE_SELF
        | libc::IN_MOVE_SELF
        | libc::IN_ATTRIB;
    // SAFETY: fd is valid and directory is a live NUL-terminated byte string.
    let watch =
        unsafe { libc::inotify_add_watch(fd.get_ref().as_raw_fd(), directory.as_ptr(), mask) };
    if watch < 0 {
        return Err(io::Error::last_os_error().into());
    }
    Ok((watch, name))
}
async fn watch_loop(
    fd: AsyncFd<OwnedFd>,
    mut watch: i32,
    mut name: OsString,
    path: PathBuf,
    changed: Rc<dyn Fn()>,
) -> Result<()> {
    let mut buffer = [0u8; 8192];
    let mut deadline = None;
    loop {
        let mut ready = tokio::select! {
            ready = fd.readable() => ready?,
            _ = async {
                match deadline {
                    Some(at) => tokio::time::sleep_until(at).await,
                    None => std::future::pending().await,
                }
            } => {
                deadline = None;
                let (next, next_name) = arm(&fd, &path)?;
                if next != watch {
                    // SAFETY: this removes only the old watch on our owned descriptor.
                    unsafe { libc::inotify_rm_watch(fd.get_ref().as_raw_fd(), watch) };
                }
                watch = next;
                name = next_name;
                changed();
                continue;
            }
        };
        let read = ready.try_io(|inner| {
            // SAFETY: buffer is writable for its full length, and fd remains owned by AsyncFd.
            let n = unsafe {
                libc::read(
                    inner.get_ref().as_raw_fd(),
                    buffer.as_mut_ptr().cast(),
                    buffer.len(),
                )
            };
            if n < 0 {
                Err(io::Error::last_os_error())
            } else {
                Ok(n as usize)
            }
        });
        let n = match read {
            Ok(n) => n?,
            Err(_) => continue,
        };
        let mut offset = 0;
        let mut relevant = false;
        let header = std::mem::size_of::<libc::inotify_event>();
        while offset + header <= n {
            // SAFETY: header bytes are in the initialized read range; unaligned read avoids alignment assumptions.
            let event = unsafe {
                std::ptr::read_unaligned(buffer.as_ptr().add(offset).cast::<libc::inotify_event>())
            };
            let end = offset + header + event.len as usize;
            if end > n {
                return Err(Error::Config("truncated inotify event".into()));
            }
            let bytes = &buffer[offset + header..end];
            let len = bytes.iter().position(|b| *b == 0).unwrap_or(bytes.len());
            if event.mask & libc::IN_Q_OVERFLOW != 0
                || (event.wd == watch
                    && (len == 0 || OsString::from_vec(bytes[..len].to_vec()) == name))
            {
                relevant = true;
            }
            offset = end;
        }
        drop(ready);
        if relevant {
            // Repeated writes extend the quiet period; there is no idle timer.
            deadline = Some(tokio::time::Instant::now() + Duration::from_millis(100));
        }
    }
}
