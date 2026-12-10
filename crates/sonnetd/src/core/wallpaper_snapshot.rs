use serde::Serialize;

/// A bounded carousel window with an unwrapped coordinate for seamless navigation.
#[derive(Debug, Clone, PartialEq, Serialize)]
pub struct WallpaperSnapshot {
    pub session: u64,
    pub position: i64,
    pub query: String,
    pub selected: Option<usize>,
    pub total: usize,
    pub name: String,
    pub directory: String,
    pub items: Vec<WallpaperPreview>,
    pub applying: bool,
    pub applying_url: Option<String>,
    pub error: Option<String>,
}
impl Default for WallpaperSnapshot {
    fn default() -> Self {
        Self {
            session: 0,
            position: 0,
            query: String::new(),
            selected: None,
            total: 0,
            name: String::new(),
            directory: "~/Pictures/Wallpaper".into(),
            items: Vec::new(),
            applying: false,
            applying_url: None,
            error: None,
        }
    }
}
/// One nearby image; only five small metadata objects are sent regardless of library size.
#[derive(Debug, Clone, PartialEq, Serialize)]
pub struct WallpaperPreview {
    pub id: usize,
    pub offset: i32,
    pub name: String,
    pub url: String,
}
