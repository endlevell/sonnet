use crate::{Error, Result};
use std::{
    fs,
    path::{Path, PathBuf},
    time::UNIX_EPOCH,
};

/// A trusted discovered image and its cache-versioned local preview URL.
pub(crate) struct WallpaperEntry {
    pub path: PathBuf,
    pub name: String,
    pub url: String,
}

/// Bounded discovery of wallpaper images; no watcher or background scan.
pub struct WallpaperCatalog {
    directory: PathBuf,
    pub(crate) files: Vec<WallpaperEntry>,
}
impl WallpaperCatalog {
    pub fn new(directory: PathBuf) -> Self {
        Self {
            directory,
            files: Vec::new(),
        }
    }
    pub fn refresh(&mut self) -> Result<()> {
        self.files.clear();
        fs::create_dir_all(&self.directory)?;
        let root = self.directory.canonicalize()?;
        let mut pending = vec![(root.clone(), 0)];
        let mut visited = 0;
        while let Some((directory, depth)) = pending.pop() {
            for entry in fs::read_dir(directory)? {
                let entry = entry?;
                visited += 1;
                if visited > 16_384 || self.files.len() >= 2048 {
                    break;
                }
                let path = entry.path();
                let kind = entry.file_type()?;
                if kind.is_dir() {
                    if depth < 8 {
                        pending.push((path, depth + 1));
                    }
                    continue;
                }
                let extension = path
                    .extension()
                    .and_then(|v| v.to_str())
                    .unwrap_or("")
                    .to_ascii_lowercase();
                if !matches!(extension.as_str(), "png" | "jpg" | "jpeg" | "webp") {
                    continue;
                }
                let Ok(path) = path.canonicalize() else {
                    continue;
                };
                if !path.starts_with(&root) || !path.is_file() {
                    continue;
                }
                let Some(raw) = path.to_str() else { continue };
                let Some(label) = entry
                    .path()
                    .file_name()
                    .and_then(|s| s.to_str())
                    .map(str::to_owned)
                else {
                    continue;
                };
                let name: String = label.chars().filter(|c| !c.is_control()).collect();
                let stamp = fs::metadata(&path)?
                    .modified()
                    .ok()
                    .and_then(|t| t.duration_since(UNIX_EPOCH).ok())
                    .map(|t| t.as_nanos())
                    .unwrap_or_default();
                let url = format!("{}?v={stamp}", file_url(raw));
                if url.len() > 8192 || name.len() > 512 {
                    continue;
                }
                self.files.push(WallpaperEntry { path, name, url });
            }
            if visited > 16_384 || self.files.len() >= 2048 {
                break;
            }
        }
        self.files.sort_by(|a, b| a.path.cmp(&b.path));
        Ok(())
    }
    pub(crate) fn validate(&self, index: usize) -> Result<PathBuf> {
        let file = self
            .files
            .get(index)
            .ok_or_else(|| Error::InvalidArgs("no wallpaper selected".into()))?;
        self.validate_path(&file.path)
    }

    pub(crate) fn validate_path(&self, path: &Path) -> Result<PathBuf> {
        let path = path.canonicalize()?;
        if !path.starts_with(self.directory.canonicalize()?) || !path.is_file() {
            return Err(Error::InvalidArgs(
                "wallpaper is no longer inside the wallpaper directory".into(),
            ));
        }
        Ok(path)
    }
}
pub(super) fn file_url(path: &str) -> String {
    use std::fmt::Write;
    let mut url = String::from("file://");
    for byte in path.bytes() {
        if byte.is_ascii_alphanumeric() || b"/-._~".contains(&byte) {
            url.push(byte as char);
        } else {
            let _ = write!(url, "%{byte:02X}");
        }
    }
    url
}
#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn urls_escape_filenames_without_becoming_commands() {
        assert_eq!(
            file_url("/tmp/a #?é.jpg"),
            "file:///tmp/a%20%23%3F%C3%A9.jpg"
        );
    }
}
