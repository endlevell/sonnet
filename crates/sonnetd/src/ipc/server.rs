use crate::{Error, Result};
use std::{
    fs::{self, File, OpenOptions},
    io::{Seek, SeekFrom, Write},
    os::{
        fd::AsRawFd,
        unix::fs::{FileTypeExt, MetadataExt, OpenOptionsExt, PermissionsExt},
    },
    path::PathBuf,
};
use tokio::net::{UnixListener, UnixStream};
/// Owns socket and lifetime lock, preventing stale-socket removal races.
pub struct IpcServer {
    listener: UnixListener,
    path: PathBuf,
    identity: (u64, u64),
    _lock: File,
}
impl IpcServer {
    pub fn new(path: PathBuf) -> Result<Self> {
        let lock = OpenOptions::new()
            .read(true)
            .write(true)
            .create(true)
            .truncate(false)
            .mode(0o600)
            .custom_flags(libc::O_NOFOLLOW | libc::O_CLOEXEC)
            .open(path.with_extension("lock"))?;
        if !lock.metadata()?.is_file() {
            return Err(Error::Config("sonnet.lock must be a regular file".into()));
        }
        // SAFETY: flock operates on the valid, owned descriptor, without memory access.
        if unsafe { libc::flock(lock.as_raw_fd(), libc::LOCK_EX | libc::LOCK_NB) } != 0 {
            return Err(Error::Config(
                "Sonnet is already running (socket lock held)".into(),
            ));
        }
        match fs::symlink_metadata(&path) {
            Ok(meta) => {
                if !meta.file_type().is_socket() {
                    return Err(Error::Config(
                        "refusing to replace a non-socket at sonnet.sock".into(),
                    ));
                }
                match std::os::unix::net::UnixStream::connect(&path) {
                    Ok(_) => {
                        return Err(Error::Config(
                            "a daemon is already listening at sonnet.sock".into(),
                        ));
                    }
                    Err(e) if e.kind() == std::io::ErrorKind::ConnectionRefused => {
                        fs::remove_file(&path)?
                    }
                    Err(e) => return Err(e.into()),
                }
            }
            Err(e) if e.kind() == std::io::ErrorKind::NotFound => {}
            Err(e) => return Err(e.into()),
        }
        let listener = UnixListener::bind(&path)?;
        fs::set_permissions(&path, fs::Permissions::from_mode(0o600))?;
        let meta = fs::symlink_metadata(&path)?;
        Ok(Self {
            listener,
            path,
            identity: (meta.dev(), meta.ino()),
            _lock: lock,
        })
    }
    pub fn announce(&mut self) -> Result<()> {
        self._lock.set_len(0)?;
        self._lock.seek(SeekFrom::Start(0))?;
        writeln!(self._lock, "{}", std::process::id())?;
        self._lock.flush()?;
        Ok(())
    }
    pub async fn accept(&self) -> Result<UnixStream> {
        Ok(self.listener.accept().await?.0)
    }
}
impl Drop for IpcServer {
    fn drop(&mut self) {
        if let Ok(meta) = fs::symlink_metadata(&self.path)
            && (meta.dev(), meta.ino()) == self.identity
        {
            let _ = fs::remove_file(&self.path);
        }
    }
}
