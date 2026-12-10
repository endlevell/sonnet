use super::{DomainEvent, EventBus};
use crate::Result;
use serde::Serialize;
use serde_json::{Value, json};
use std::{cell::RefCell, rc::Rc};

/// Semantic colors consumed directly by the renderer.
#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct Palette {
    bg: String,
    surface: String,
    surface_raised: String,
    surface_highest: String,
    fg: String,
    fg_dim: String,
    fg_faint: String,
    accent: String,
    border: String,
    power_highlights: [String; 4],
    wallpaper_swatches: [String; 4],
}
impl Palette {
    pub fn new(bg: [u8; 3], fg: [u8; 3], accent: [u8; 3]) -> Self {
        Self::with_power_swatches(bg, fg, accent, [accent; 4])
    }
    pub(crate) fn with_power_swatches(
        bg: [u8; 3],
        fg: [u8; 3],
        accent: [u8; 3],
        swatches: [[u8; 3]; 4],
    ) -> Self {
        let fg = guard(fg, bg, 7.0);
        let surface = surface_color(bg, fg, 4);
        let raised = surface_color(bg, fg, 8);
        let highest = surface_color(bg, fg, 12);
        let backdrops = [bg, surface, raised, highest];
        // A small tint keeps action colors distinguishable on muted pywal palettes.
        let action_tints = [
            [78, 128, 180],
            [154, 108, 182],
            [190, 142, 64],
            [180, 76, 99],
        ];
        let power_highlights = std::array::from_fn(|i| {
            let color = mix(swatches[i], action_tints[i], 0.22);
            hex(guard_on(mix(surface, color, 0.48), &[fg], 4.5, surface))
        });
        Self {
            bg: hex(bg),
            surface: hex(surface),
            surface_raised: hex(raised),
            surface_highest: hex(highest),
            fg: hex(fg),
            fg_dim: hex(guard_on(mix(bg, fg, 0.65), &backdrops, 4.5, fg)),
            fg_faint: hex(guard_on(mix(bg, fg, 0.45), &backdrops, 3.0, fg)),
            accent: hex(guard_on(accent, &backdrops, 3.0, fg)),
            border: hex(mix(bg, fg, 0.22)),
            power_highlights,
            wallpaper_swatches: swatches.map(hex),
        }
    }
    pub fn value(&self) -> Value {
        json!(self)
    }
}
impl Default for Palette {
    fn default() -> Self {
        Self::new([18, 18, 22], [235, 235, 240], [135, 175, 225])
    }
}
fn hex(c: [u8; 3]) -> String {
    format!("#{:02x}{:02x}{:02x}", c[0], c[1], c[2])
}
fn mix(a: [u8; 3], b: [u8; 3], t: f64) -> [u8; 3] {
    std::array::from_fn(|i| (f64::from(a[i]) * (1.0 - t) + f64::from(b[i]) * t).round() as u8)
}
fn luminance(c: [u8; 3]) -> f64 {
    let linear = c.map(|v| {
        let s = f64::from(v) / 255.0;
        if s <= 0.04045 {
            s / 12.92
        } else {
            ((s + 0.055) / 1.055).powf(2.4)
        }
    });
    linear[0] * 0.2126 + linear[1] * 0.7152 + linear[2] * 0.0722
}
fn contrast(a: [u8; 3], b: [u8; 3]) -> f64 {
    let a = luminance(a);
    let b = luminance(b);
    (a.max(b) + 0.05) / (a.min(b) + 0.05)
}
fn guard(fg: [u8; 3], bg: [u8; 3], ratio: f64) -> [u8; 3] {
    if contrast(fg, bg) >= ratio {
        return fg;
    }
    let end = if contrast([0; 3], bg) > contrast([255; 3], bg) {
        [0; 3]
    } else {
        [255; 3]
    };
    guard_on(fg, &[bg], ratio, end)
}
fn guard_on(fg: [u8; 3], backgrounds: &[[u8; 3]], ratio: f64, end: [u8; 3]) -> [u8; 3] {
    for i in 0..=100 {
        let color = mix(fg, end, f64::from(i) / 100.0);
        if backgrounds.iter().all(|bg| contrast(color, *bg) >= ratio) {
            return color;
        }
    }
    end
}
fn surface_color(bg: [u8; 3], fg: [u8; 3], percent: u8) -> [u8; 3] {
    // Midtone palettes have little contrast headroom; preserve legibility on every surface.
    for step in (0..=percent).rev() {
        let color = mix(bg, fg, f64::from(step) / 100.0);
        if contrast(fg, color) >= 4.5 {
            return color;
        }
    }
    bg
}
/// A palette provider; filesystem details stay outside the domain service.
pub trait ThemeSource {
    fn load(&self) -> Result<Option<Palette>>;
}
/// Owns the last valid palette and publishes only semantic changes.
pub struct ThemeService {
    palette: RefCell<Palette>,
    source: Box<dyn ThemeSource>,
    bus: Rc<EventBus>,
}
impl ThemeService {
    pub fn new(source: Box<dyn ThemeSource>, bus: Rc<EventBus>) -> Self {
        Self {
            palette: RefCell::new(Palette::default()),
            source,
            bus,
        }
    }
    pub fn get(&self) -> Value {
        self.palette.borrow().value()
    }
    pub fn reload(&self) -> Result<bool> {
        let Some(palette) = self.source.load()? else {
            return Ok(false);
        };
        if *self.palette.borrow() == palette {
            return Ok(false);
        }
        *self.palette.borrow_mut() = palette.clone();
        self.bus.publish(DomainEvent::ThemeChanged(palette));
        Ok(true)
    }
}
#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn contrast_guard_handles_light_dark_and_low_contrast() {
        for bg in [[0; 3], [255; 3], [127; 3], [220, 210, 200], [15, 25, 35]] {
            let p = Palette::new(bg, bg, bg);
            let decode = |s: &str| {
                std::array::from_fn(|i| u8::from_str_radix(&s[1 + i * 2..3 + i * 2], 16).unwrap())
            };
            for backdrop in [&p.bg, &p.surface, &p.surface_raised, &p.surface_highest] {
                assert!(
                    contrast(decode(&p.fg), decode(backdrop)) >= 4.5,
                    "fg on {backdrop}"
                );
                assert!(
                    contrast(decode(&p.fg_dim), decode(backdrop)) >= 4.5,
                    "fgDim on {backdrop}"
                );
                assert!(
                    contrast(decode(&p.fg_faint), decode(backdrop)) >= 3.0,
                    "fgFaint on {backdrop}"
                );
                assert!(
                    contrast(decode(&p.accent), decode(backdrop)) >= 3.0,
                    "accent on {backdrop}"
                );
            }
            for highlight in &p.power_highlights {
                assert!(contrast(decode(&p.fg), decode(highlight)) >= 4.5);
            }
        }
    }
}
