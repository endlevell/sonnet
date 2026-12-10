use super::{capture_options::CaptureOptions, orphan};
use crate::{
    Error, Result,
    config::SettingsStore,
    core::{DomainEvent, EventBus},
};
use serde::Serialize;
use serde_json::{Value, json};
use std::{
    cell::RefCell,
    ffi::CStr,
    fs::{self, OpenOptions},
    io,
    mem::MaybeUninit,
    os::{fd::OwnedFd, unix::fs::OpenOptionsExt},
    path::{Path, PathBuf},
    rc::Rc,
};

/// Public recorder actions sent to the QuickShell controller.
#[derive(Debug, Clone, Copy, Serialize)]
#[serde(rename_all = "kebab-case")]
pub enum RecorderCommand {
    Toggle,
    Show,
    Hide,
    Start,
    Stop,
    Pause,
    Resume,
    Settings,
    Preview,
}

struct Recording {
    owner: u32,
    output: PathBuf,
    kms: Option<OwnedFd>,
}

/// Validates capture choices and owns recorder preferences, filenames, and recovery.
pub(crate) struct Recorder {
    store: Rc<SettingsStore>,
    bus: Rc<EventBus>,
    runtime: PathBuf,
    home: PathBuf,
    options: RefCell<Option<CaptureOptions>>,
    recording: RefCell<Option<Recording>>,
}

impl Recorder {
    pub fn new(
        store: Rc<SettingsStore>,
        bus: Rc<EventBus>,
        runtime: PathBuf,
        home: PathBuf,
    ) -> Self {
        Self {
            store,
            bus,
            runtime,
            home,
            options: RefCell::new(None),
            recording: RefCell::new(None),
        }
    }

    pub fn command(&self, command: RecorderCommand) -> Value {
        self.bus.publish(DomainEvent::RecorderRequested(command));
        json!({"requested":true})
    }

    pub fn monotonic(&self) -> Result<Value> {
        let mut time = MaybeUninit::<libc::timespec>::uninit();
        // SAFETY: clock_gettime writes a timespec into the supplied storage on success.
        if unsafe { libc::clock_gettime(libc::CLOCK_MONOTONIC, time.as_mut_ptr()) } != 0 {
            return Err(io::Error::last_os_error().into());
        }
        // SAFETY: clock_gettime succeeded and initialized time.
        let time = unsafe { time.assume_init() };
        Ok(json!(time.tv_sec * 1000 + time.tv_nsec / 1_000_000))
    }

    pub async fn capabilities(&self) -> Result<Value> {
        let options = CaptureOptions::probe().await?;
        let formats = options
            .codecs
            .iter()
            .map(|codec| (codec.clone(), json!(CaptureOptions::formats(codec))))
            .collect::<serde_json::Map<_, _>>();
        let value = json!({"choices":options, "formats":formats});
        *self.options.borrow_mut() = Some(options);
        Ok(value)
    }

    pub async fn recover(&self, owner: u32) -> Result<Value> {
        if orphan::stop_stale(&self.runtime, owner).await? {
            self.notice(
                "Recorder timed out",
                "An abandoned recorder was force-stopped after five seconds.",
            );
        }
        let job = {
            let mut recording = self.recording.borrow_mut();
            if recording
                .as_ref()
                .is_some_and(|job| job.owner == owner || !orphan::owner_alive(job.owner))
            {
                recording.take()
            } else {
                None
            }
        };
        if let Some(job) = job {
            self.release_kms(job.kms).await?;
            remove_empty(&job.output);
        }
        Ok(Value::Null)
    }

    pub fn track_kms(&self, owner: u32, pid: i32) {
        if let Some(job) = self.recording.borrow_mut().as_mut()
            && job.owner == owner
            && job.kms.is_none()
        {
            job.kms = orphan::kms_child(&self.runtime, owner, pid);
        }
    }

    async fn release_kms(&self, kms: Option<OwnedFd>) -> Result<()> {
        if let Some(kms) = kms
            && orphan::stop(kms, libc::SIGTERM).await?
        {
            self.notice(
                "Recorder timed out",
                "The recorder's KMS helper was force-stopped after five seconds.",
            );
        }
        Ok(())
    }

    pub async fn prepare(&self, owner: u32, screen: &str, region: Option<&str>) -> Result<Value> {
        let cached = self.options.borrow().clone();
        let choices = match cached {
            Some(choices) => choices,
            None => CaptureOptions::probe().await?,
        };
        if self.recording.borrow().is_some() {
            return Err(Error::InvalidArgs(
                "A Sonnet recording is already running or preparing".into(),
            ));
        }
        let target = self.pref("source", "");
        let source = if target == "region" {
            if !choices.region {
                return Err(Error::Config(
                    "Region capture is unavailable. Check that slurp is installed.".into(),
                ));
            }
            let region = region
                .filter(|r| valid_region(r))
                .ok_or_else(|| Error::InvalidArgs("Select a valid capture region first".into()))?;
            vec![
                "-w".into(),
                "region".into(),
                "-region".into(),
                region.into(),
            ]
        } else {
            let output = if target.is_empty() { screen } else { &target };
            let target = choices
                .monitors
                .iter()
                .find(|choice| choice.id == output)
                .ok_or_else(|| {
                    Error::Config(format!(
                        "GPU Screen Recorder cannot capture {output}. Choose a connected monitor."
                    ))
                })?;
            vec!["-w".into(), target.id.clone()]
        };

        let preferred_codec = self.pref("codec", "");
        let codec = choices
            .codecs
            .iter()
            .find(|codec| **codec == preferred_codec)
            .or_else(|| choices.codecs.first())
            .ok_or_else(|| Error::Config("No hardware video codec is available".into()))?;
        let formats = CaptureOptions::formats(codec);
        let preferred_format = self.pref("container", "mp4");
        let format = if formats.contains(&preferred_format.as_str()) {
            preferred_format.as_str()
        } else {
            formats[0]
        };
        let mut args = vec!["gpu-screen-recorder".to_string()];
        args.extend(source);
        args.extend([
            "-c".into(),
            format.into(),
            "-k".into(),
            codec.clone(),
            "-q".into(),
            self.pref("quality", "high"),
            "-f".into(),
            self.pref("fps", "60"),
            "-cursor".into(),
            if self.flag("cursor", true) {
                "yes".into()
            } else {
                "no".into()
            },
            "-fallback-cpu-encoding".into(),
            "no".into(),
        ]);
        let mut audio = Vec::<String>::new();
        if self.flag("systemAudio", false) {
            audio.push("default_output".into());
        }
        if self.flag("mic", false) {
            let mic = self.pref("microphone", "default_input");
            if mic != "default_input" && !choices.microphones.iter().any(|choice| choice.id == mic)
            {
                return Err(Error::Config(
                    "The selected microphone is disconnected. Choose an available microphone."
                        .into(),
                ));
            }
            audio.push(if mic == "default_input" {
                mic
            } else {
                format!("device:{mic}")
            });
        }
        if !audio.is_empty() {
            let codec = if format == "webm" {
                "opus".into()
            } else {
                self.pref("audioCodec", "aac")
            };
            args.extend(["-a".into(), audio.join("|"), "-ac".into(), codec]);
        }
        let output = self.reserve_output(format)?;
        args.extend(["-o".into(), output.to_string_lossy().into_owned()]);
        let reply = json!({"command": args, "path":output.to_string_lossy()});
        *self.recording.borrow_mut() = Some(Recording {
            owner,
            output,
            kms: None,
        });
        Ok(reply)
    }

    pub async fn finish(&self, owner: u32, success: bool, detail: &str) -> Result<Value> {
        let job = {
            let mut pending = self.recording.borrow_mut();
            if pending.as_ref().is_some_and(|job| job.owner == owner) {
                pending.take()
            } else {
                None
            }
        };
        if let Some(job) = job {
            self.release_kms(job.kms).await?;
            if success
                && job
                    .output
                    .metadata()
                    .is_ok_and(|metadata| metadata.len() > 0)
            {
                self.notice("Recording saved", &job.output.to_string_lossy());
                return Ok(json!({"saved":true}));
            }
            remove_empty(&job.output);
        }
        if !detail.is_empty() {
            self.notice("Recording failed", detail);
        } else if success {
            self.notice(
                "Recording failed",
                "GPU Screen Recorder did not write a video.",
            );
        }
        Ok(json!({"saved":false}))
    }

    fn notice(&self, title: &str, body: &str) {
        self.bus.publish(DomainEvent::Notification(
            json!({"title":title,"body":body.chars().take(480).collect::<String>()}),
        ));
    }

    fn pref(&self, name: &str, default: &str) -> String {
        self.store
            .text(&format!("recorder.{name}"), default, str::to_owned)
    }

    fn flag(&self, name: &str, default: bool) -> bool {
        self.store.flag(&format!("recorder.{name}"), default)
    }

    fn reserve_output(&self, format: &str) -> Result<PathBuf> {
        let directory = self.pref("directory", "~/Videos/Recordings");
        let directory = if let Some(relative) = directory.strip_prefix("~/") {
            self.home.join(relative)
        } else {
            PathBuf::from(directory)
        };
        if !directory.is_absolute() || directory.to_str().is_none() {
            return Err(Error::Config(
                "The recording folder must be an absolute UTF-8 path or start with ~/".into(),
            ));
        }
        let name = filename(&self.pref("filename", "recording-YYYY-MM-DD_HH-MM-SS"))?;
        fs::create_dir_all(&directory)
            .map_err(|error| Error::Config(format!("{}: {error}", directory.display())))?;
        for number in 0..1000 {
            let stem = if number == 0 {
                name.clone()
            } else {
                format!("{name}-{number}")
            };
            let path = directory.join(format!("{stem}.{format}"));
            match OpenOptions::new()
                .write(true)
                .create_new(true)
                .mode(0o600)
                .open(&path)
            {
                Ok(_) => return Ok(path),
                Err(error) if error.kind() == io::ErrorKind::AlreadyExists => {}
                Err(error) => return Err(Error::Config(format!("{}: {error}", path.display()))),
            }
        }
        Err(Error::Config(
            "Could not reserve a unique recording filename".into(),
        ))
    }
}

fn remove_empty(path: &Path) {
    if fs::symlink_metadata(path).is_ok_and(|meta| meta.is_file() && meta.len() == 0) {
        let _ = fs::remove_file(path);
    }
}

fn filename(template: &str) -> Result<String> {
    if template.is_empty() || template.starts_with('.') || template.contains(['/', '\\']) {
        return Err(Error::InvalidArgs(
            "The recording template must be a filename without a path".into(),
        ));
    }
    // SAFETY: time accepts a null output pointer, and localtime_r writes to the supplied tm.
    let now = unsafe { libc::time(std::ptr::null_mut()) };
    let mut tm = MaybeUninit::<libc::tm>::uninit();
    // SAFETY: now is initialized and tm points to writable storage.
    if unsafe { libc::localtime_r(&now, tm.as_mut_ptr()) }.is_null() {
        return Err(io::Error::last_os_error().into());
    }
    // SAFETY: localtime_r initialized tm. strftime bounds writes to the supplied buffer.
    let tm = unsafe { tm.assume_init() };
    let mut date = [0; 32];
    let format = c"%Y-%m-%d_%H-%M-%S";
    // SAFETY: date is writable and format and tm are valid.
    if unsafe { libc::strftime(date.as_mut_ptr(), date.len(), format.as_ptr(), &tm) } == 0 {
        return Err(Error::Config(
            "Could not format the recording timestamp".into(),
        ));
    }
    // SAFETY: successful strftime NUL-terminated date.
    let date = unsafe { CStr::from_ptr(date.as_ptr()) }.to_string_lossy();
    if date.len() != 19 || !date.is_ascii() {
        return Err(Error::Config("Unexpected recording timestamp".into()));
    }
    Ok(template
        .replace("YYYY", &date[..4])
        .replace("MM", &date[5..7])
        .replace("DD", &date[8..10])
        .replace("HH", &date[11..13])
        .replace("mm", &date[14..16])
        .replace("SS", &date[17..19]))
}

fn valid_region(region: &str) -> bool {
    let mut fields = region.split('+');
    let Some((width, height)) = fields.next().and_then(|size| size.split_once('x')) else {
        return false;
    };
    [width, height]
        .iter()
        .all(|n| n.parse::<u32>().is_ok_and(|n| (2..=16384).contains(&n)))
        && fields.next().is_some_and(|x| x.parse::<i32>().is_ok())
        && fields.next().is_some_and(|y| y.parse::<i32>().is_ok())
        && fields.next().is_none()
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn capture_region_is_geometry_only() {
        assert!(valid_region("1920x1080+-1920+0"));
        assert!(!valid_region("1920x1080+0+0|portal"));
        assert!(!valid_region("0x1080+0+0"));
        assert!(filename("../overwrite").is_err());
        assert_eq!(filename("recording-YYYY-MM-DD_HH-MM-SS").unwrap().len(), 29);
    }
}
