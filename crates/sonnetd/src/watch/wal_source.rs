use crate::{
    Error, Result,
    core::{Palette, ThemeSource},
};
use serde_json::Value;
use std::{fs::File, io::Read, path::PathBuf};
/// Loads bounded pywal files; malformed updates preserve the last valid palette.
pub struct WalSource {
    path: PathBuf,
}
impl WalSource {
    pub fn new(path: PathBuf) -> Self {
        Self { path }
    }
    pub(crate) fn parse(bytes: &[u8]) -> Result<Palette> {
        if bytes.len() > 65_536 {
            return Err(Error::Config("pywal palette exceeds 64 KiB".into()));
        }
        let v: Value = serde_json::from_slice(bytes)?;
        let read = |v: &Value| -> Result<[u8; 3]> {
            let s = v
                .as_str()
                .filter(|s| {
                    s.len() == 7
                        && s.starts_with('#')
                        && s[1..].bytes().all(|b| b.is_ascii_hexdigit())
                })
                .ok_or_else(|| Error::Config("pywal colors must be #RRGGBB".into()))?;
            let mut color = [0; 3];
            for (i, c) in color.iter_mut().enumerate() {
                *c = u8::from_str_radix(&s[1 + i * 2..3 + i * 2], 16)
                    .map_err(|e| Error::Config(e.to_string()))?;
            }
            Ok(color)
        };
        let accent = read(&v["colors"]["color4"])?;
        let swatches = ["color4", "color5", "color2", "color1"]
            .map(|key| read(&v["colors"][key]).unwrap_or(accent));
        Ok(Palette::with_power_swatches(
            read(&v["special"]["background"])?,
            read(&v["special"]["foreground"])?,
            accent,
            swatches,
        ))
    }
}
impl ThemeSource for WalSource {
    fn load(&self) -> Result<Option<Palette>> {
        let f = match File::open(&self.path) {
            Ok(f) => f,
            Err(e) if e.kind() == std::io::ErrorKind::NotFound => return Ok(None),
            Err(e) => return Err(e.into()),
        };
        let mut bytes = Vec::new();
        f.take(65_537).read_to_end(&mut bytes)?;
        Self::parse(&bytes).map(Some)
    }
}
