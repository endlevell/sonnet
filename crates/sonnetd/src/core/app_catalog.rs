use super::fzf::{FzfMatcher, fold};
use std::{
    cmp::Reverse,
    collections::HashSet,
    env,
    ffi::OsStr,
    fs,
    io::Read,
    os::unix::fs::PermissionsExt,
    path::{Path, PathBuf},
};

/// Catalog metadata retained by the daemon; clients receive an ID rather than a command.
#[derive(Debug)]
pub(crate) struct Application {
    pub id: String,
    pub name: String,
    pub detail: String,
    pub icon: String,
    pub path: PathBuf,
    keywords: String,
    startup_wm_class: String,
    folded_name: String,
}

impl Application {
    fn relevance(&self, terms: &[Vec<char>], matcher: &mut FzfMatcher) -> Option<(usize, i32)> {
        let mut name_matches = 0;
        let mut total_score = 0;
        for term in terms {
            if let Some(score) = matcher.score(&self.name, term) {
                name_matches += 1;
                total_score += score;
            } else {
                total_score += [self.detail.as_str(), self.id.as_str()]
                    .into_iter()
                    .chain(self.keywords.split(';').map(str::trim))
                    .filter_map(|field| matcher.score(field, term))
                    .max()?;
            }
        }
        Some((name_matches, total_score))
    }
}

/// Discovers visible XDG applications; native GIO retains ownership of Exec/field-code handling.
pub struct AppCatalog {
    roots: Vec<PathBuf>,
    desktop: Vec<String>,
    locales: Vec<String>,
    pub(crate) apps: Vec<Application>,
}
impl AppCatalog {
    pub fn new() -> Self {
        let home = env::var_os("HOME").map(PathBuf::from).unwrap_or_default();
        let data = env::var_os("XDG_DATA_HOME")
            .map(PathBuf::from)
            .filter(|p| p.is_absolute())
            .unwrap_or_else(|| home.join(".local/share"));
        let roots = application_roots(&data, env::var_os("XDG_DATA_DIRS").as_deref());
        let locale = ["LC_ALL", "LC_MESSAGES", "LANG"]
            .iter()
            .find_map(|k| env::var(k).ok().filter(|v| !v.is_empty()))
            .unwrap_or_default();
        let language = locale.split(['.', '@']).next().unwrap_or("");
        let modifier = locale.split_once('@').map(|(_, m)| m);
        let short = language.split('_').next().unwrap_or("");
        let mut locales = Vec::new();
        if let Some(m) = modifier {
            locales.push(format!("{language}@{m}"));
        }
        locales.push(language.into());
        if let Some(m) = modifier {
            locales.push(format!("{short}@{m}"));
        }
        locales.push(short.into());
        Self {
            roots,
            desktop: env::var("XDG_CURRENT_DESKTOP")
                .unwrap_or_default()
                .split(':')
                .map(str::to_owned)
                .collect(),
            locales,
            apps: Vec::new(),
        }
    }
    pub fn refresh(&mut self) {
        self.apps.clear();
        let mut seen = HashSet::new();
        for root in &self.roots {
            let mut pending = vec![(root.clone(), 0)];
            while let Some((directory, depth)) = pending.pop() {
                let Ok(entries) = fs::read_dir(directory) else {
                    continue;
                };
                for entry in entries.flatten() {
                    if seen.len() >= 16_384 {
                        break;
                    }
                    let path = entry.path();
                    if path.is_dir() {
                        if depth < 8 && !entry.file_type().is_ok_and(|t| t.is_symlink()) {
                            pending.push((path, depth + 1));
                        }
                        continue;
                    }
                    if path.extension().is_none_or(|s| s != "desktop") {
                        continue;
                    }
                    let Ok(relative) = path.strip_prefix(root) else {
                        continue;
                    };
                    let Some(id) = relative.to_str().map(|s| s.replace('/', "-")) else {
                        continue;
                    };
                    // Higher-priority Hidden entries also mask system entries with the same ID.
                    if !seen.insert(id.clone()) {
                        continue;
                    }
                    let Ok(file) = fs::File::open(&path) else {
                        continue;
                    };
                    let mut text = String::new();
                    if file.take(65_537).read_to_string(&mut text).is_err() || text.len() > 65_536 {
                        continue;
                    }
                    if let Some(app) = self.parse(id, path, &text) {
                        self.apps.push(app);
                    }
                }
            }
        }
        self.apps
            .sort_by(|a, b| a.folded_name.cmp(&b.folded_name).then(a.id.cmp(&b.id)));
    }
    fn parse(&self, id: String, path: PathBuf, text: &str) -> Option<Application> {
        let mut inside = false;
        let mut values = std::collections::HashMap::new();
        for line in text.lines().map(str::trim) {
            if line.starts_with('[') {
                inside = line == "[Desktop Entry]";
                continue;
            }
            if !inside || line.starts_with('#') {
                continue;
            }
            if let Some((key, value)) = line.split_once('=') {
                values.insert(key.trim(), value.trim());
            }
        }
        let get = |key: &str| values.get(key).copied().unwrap_or("");
        if get("Type") != "Application" || get("Hidden") == "true" || get("NoDisplay") == "true" {
            return None;
        }
        let mut show = get("OnlyShowIn").is_empty();
        // Desktop names are considered in session order; the first explicit match wins.
        for desktop in self.desktop.iter().filter(|d| !d.is_empty()) {
            if get("OnlyShowIn").split(';').any(|v| v == desktop) {
                show = true;
                break;
            }
            if get("NotShowIn").split(';').any(|v| v == desktop) {
                show = false;
                break;
            }
        }
        if !show {
            return None;
        }
        if !get("TryExec").is_empty() && !executable(&unescape(get("TryExec"))) {
            return None;
        }
        if get("Exec").is_empty() && get("DBusActivatable") != "true" {
            return None;
        }
        let localized = |key: &str| {
            self.locales
                .iter()
                .find_map(|locale| values.get(format!("{key}[{locale}]").as_str()).copied())
                .unwrap_or_else(|| get(key))
        };
        let name = unescape(localized("Name"));
        if name.is_empty() || name.len() > 512 {
            return None;
        }
        let detail = unescape(localized("GenericName"));
        let icon = unescape(get("Icon"));
        if detail.len() > 512 || icon.len() > 4096 || id.len() > 512 {
            return None;
        }
        Some(Application {
            id,
            folded_name: name.to_lowercase(),
            name,
            detail,
            icon,
            path,
            keywords: unescape(localized("Keywords")),
            startup_wm_class: unescape(get("StartupWMClass")),
        })
    }
    pub(crate) fn launch(path: &Path) -> std::io::Result<tokio::process::Child> {
        // GIO owns desktop entry quoting, field codes, DBus activation and terminal launching.
        use std::process::Stdio;
        tokio::process::Command::new("gio")
            .arg("launch")
            .arg(path)
            .stdin(Stdio::null())
            .stdout(Stdio::null())
            .stderr(Stdio::null())
            .kill_on_drop(true)
            .spawn()
    }

    pub(crate) fn for_window_class(&self, class: &str) -> Option<&Application> {
        if class.is_empty() {
            return None;
        }
        self.apps.iter().find(|app| {
            app.id
                .trim_end_matches(".desktop")
                .eq_ignore_ascii_case(class)
                || app.startup_wm_class.eq_ignore_ascii_case(class)
        })
    }

    pub(crate) fn matches(&self, query: &str) -> Vec<usize> {
        let terms: Vec<Vec<char>> = query
            .split_whitespace()
            .map(|term| term.chars().map(fold).collect())
            .collect();
        if terms.is_empty() {
            return (0..self.apps.len()).collect();
        }

        let mut matcher = FzfMatcher::default();
        let mut hits: Vec<_> = self
            .apps
            .iter()
            .enumerate()
            .filter_map(|(index, app)| {
                let (name_matches, score) = app.relevance(&terms, &mut matcher)?;
                Some((
                    Reverse(name_matches),
                    Reverse(score),
                    app.name.chars().count(),
                    index,
                ))
            })
            .collect();
        hits.sort_unstable();
        hits.into_iter().map(|(_, _, _, index)| index).collect()
    }
}

fn application_roots(data_home: &Path, data_dirs: Option<&OsStr>) -> Vec<PathBuf> {
    let mut roots = vec![data_home.join("applications")];
    if let Some(data_dirs) = data_dirs.filter(|dirs| !dirs.is_empty()) {
        roots.extend(
            env::split_paths(data_dirs)
                .filter(|root| root.is_absolute())
                .map(|root| root.join("applications")),
        );
    } else {
        // A daemon started outside the login session may not have run Flatpak's profile hook.
        roots.extend([
            data_home.join("flatpak/exports/share/applications"),
            PathBuf::from("/var/lib/flatpak/exports/share/applications"),
            PathBuf::from("/usr/local/share/applications"),
            PathBuf::from("/usr/share/applications"),
        ]);
    }
    roots
}
impl Default for AppCatalog {
    fn default() -> Self {
        Self::new()
    }
}
fn executable(name: &str) -> bool {
    let check = |p: &Path| {
        p.metadata()
            .is_ok_and(|m| m.is_file() && m.permissions().mode() & 0o111 != 0)
    };
    if Path::new(name).is_absolute() {
        return check(Path::new(name));
    }
    env::var_os("PATH").is_some_and(|paths| env::split_paths(&paths).any(|p| check(&p.join(name))))
}
fn unescape(value: &str) -> String {
    let mut output = String::with_capacity(value.len());
    let mut chars = value.chars();
    while let Some(c) = chars.next() {
        if c != '\\' {
            output.push(c);
            continue;
        }
        match chars.next() {
            Some('s') => output.push(' '),
            Some('n' | 'r' | 't') => output.push(' '),
            Some(c) => output.push(c),
            None => output.push('\\'),
        }
    }
    output
}
#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn flatpak_exports_are_discovered_without_a_login_environment() {
        let home = Path::new("/home/example/.local/share");
        let roots = application_roots(home, None);
        assert_eq!(
            roots,
            [
                home.join("applications"),
                home.join("flatpak/exports/share/applications"),
                "/var/lib/flatpak/exports/share/applications".into(),
                "/usr/local/share/applications".into(),
                "/usr/share/applications".into(),
            ]
        );
        assert_eq!(application_roots(home, Some(OsStr::new(""))), roots);
        assert_eq!(
            application_roots(home, Some(OsStr::new("relative:/custom:/usr/share"))),
            [
                home.join("applications"),
                "/custom/applications".into(),
                "/usr/share/applications".into(),
            ]
        );
    }
    #[test]
    fn filtering_localization_and_search() {
        let mut catalog = AppCatalog {
            roots: vec![],
            desktop: vec!["Hyprland".into(), "GNOME".into()],
            locales: vec!["id".into()],
            apps: vec![],
        };
        let text = "[Desktop Entry]\nType=Application\nName=Browser\nName[id]=Peramban\nExec=browser %U\nKeywords=web;internet;\nOnlyShowIn=Hyprland;\n[Desktop Action other]\nName=Wrong";
        let parse =
            |s: &str| catalog.parse("browser.desktop".into(), "/tmp/browser.desktop".into(), s);
        assert!(parse(&format!("{text}\n")).is_some());
        assert!(parse(&text.replace("Type=Application", "Type=Link")).is_none());
        assert!(parse(&text.replace("OnlyShowIn=Hyprland;", "OnlyShowIn=KDE;")).is_none());
        assert!(parse(&text.replace("Exec=browser %U", "Hidden=true")).is_none());
        assert!(parse(&text.replace("Exec=browser %U", "NoDisplay=true")).is_none());
        assert!(
            parse(&text.replace(
                "Exec=browser %U",
                "Exec=browser\nTryExec=/sonnet-test-missing-executable"
            ))
            .is_none()
        );
        assert!(
            parse(&text.replace(
                "OnlyShowIn=Hyprland;",
                "OnlyShowIn=Hyprland;\nNotShowIn=GNOME;"
            ))
            .is_some()
        );
        let app = parse(text).unwrap();
        assert_eq!(app.name, "Peramban");
        catalog.apps.push(app);
        assert_eq!(catalog.matches("WEB"), [0]);
        assert_eq!(catalog.matches("prmbn itnet"), [0]);
        assert!(catalog.matches("missing").is_empty());
    }

    #[test]
    fn fuzzy_terms_rank_names_then_fzf_scores_then_shorter_names() {
        let mut catalog = AppCatalog::new();
        for (id, name, keywords) in [
            ("a.desktop", "A Browser", "Code Editor;web;"),
            ("b.desktop", "Code Editor", "web;"),
            ("c.desktop", "Code", "web;"),
            ("d.desktop", "Color Diagram Editor", "web;"),
        ] {
            let entry = format!(
                "[Desktop Entry]\nType=Application\nName={name}\nExec=editor\nKeywords={keywords}"
            );
            catalog
                .apps
                .push(catalog.parse(id.into(), id.into(), &entry).unwrap());
        }
        assert_eq!(catalog.matches(" \t"), [0, 1, 2, 3]);
        assert_eq!(catalog.matches("code"), [2, 1, 3, 0]);
        assert_eq!(catalog.matches("CDE WEB"), [3, 1, 2, 0]);
        assert!(catalog.matches("EDOC").is_empty());
    }
}
