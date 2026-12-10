use serde::Serialize;

/// Bounded, display-ready launcher state; only three application rows cross the socket.
#[derive(Clone, Debug, Default, PartialEq, Serialize)]
pub struct LauncherSnapshot {
    pub session: u64,
    pub query: String,
    pub items: Vec<LauncherItem>,
    pub selected: Option<usize>,
    pub total: usize,
    pub error: Option<String>,
    pub launching: bool,
}

/// Presentation metadata for a catalog entry; commands never cross the renderer boundary.
#[derive(Clone, Debug, PartialEq, Serialize)]
pub struct LauncherItem {
    pub id: String,
    pub name: String,
    pub detail: String,
    pub icon: String,
}
