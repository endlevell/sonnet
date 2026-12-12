.pragma library

const pages = [
    { id: "island", title: "Island", icon: "island", detail: "Shape and size of the island and notch." },
    { id: "clock", title: "Clock & Date", icon: "clock_date", detail: "Choose how time and date appear on the shell." },
    { id: "appearance", title: "Appearance", icon: "appearance", detail: "Set your wallpaper, typography, and spacing.", hideHero: true },
    { id: "motion", title: "Motion", icon: "animation", detail: "Tune the shell’s springs and transitions." },
    { id: "desktop", title: "Desktop", icon: "desktop", detail: "Configure workspaces, desktop widgets, and the visualizer." },
    { id: "launcher", title: "Launcher", icon: "launcher", detail: "Adjust search and the space used by results." },
    { id: "dock", title: "Dock", icon: "dock", detail: "Pin apps and choose where the dock appears." },
    { id: "notification", title: "Notifications", icon: "notifications", detail: "Choose how messages appear in the island." },
    { id: "control", title: "Control Center", icon: "control_center", detail: "Adjust the panel and its notification previews." },
    { id: "lock", title: "Lock Screen", icon: "lockscreen", detail: "Tune the liquid glass clock and password pill." },
    { id: "hyprland", title: "Hyprland", icon: "hyprland", detail: "Set window, effects, and input preferences." },
    { id: "keybinds", title: "Keybinds", icon: "keybinds", detail: "Find and edit Hyprland shortcuts." },
    { id: "system", title: "System", icon: "system", detail: "Manage the shell and its configuration." }
];

const wallpaper = { key: "wallpaper.choose", kind: "link", label: "Wallpaper", group: "" };
const workspaceIndicator = "island.workspaceIndicator";
const system = [
    { key: "system.version", kind: "version", label: "Sonnet version", group: "About" },
    { key: "system.openConfig", kind: "button", label: "Configuration folder", button: "Open folder", group: "About" },
    { key: "system.onboarding", kind: "button", label: "First-run setup", button: "Replay onboarding", group: "Shell" },
    { key: "system.reload", kind: "button", label: "Reload shell", button: "Reload", group: "Shell" },
    { key: "system.restart", kind: "button", label: "Restart shell", button: "Restart", group: "Shell" },
    { key: "system.reset", kind: "button", label: "Reset all settings", button: "Reset…", group: "Shell" }
];

const lock = {
    "Clock & backdrop": ["lockClockSize", "backdropDim", "backdropBlur"],
    "Liquid glass": ["refractionStrength", "glassThickness", "highlightStrength", "rimWidth", "tintAlpha",
        "saturationBoost", "brightnessBoost", "shadowStrength", "lockRefractionSourceBlur",
        "lockGlassTint", "lockGlassShadow", "lockGlassOpacity", "lockGlassRim"],
    "Password pill": ["lockPillWidth", "lockPillHeight", "lockPillBottom", "lockDotSize", "lockDotGap"]
};

const descriptions = {
    "clipboard.enabled": "Turn off capture and hide saved entries until you re-enable it.",
    "clipboard.ignorePattern": "Optional regular expression. Matching text stays out of history.",
    "weather.enabled": "Allow Sonnet to look up your configured city and fetch its forecast.",
    "weather.city": "Enter a city name to refresh the island’s weather.",
    "weather.country": "Optional two-letter country code, such as ID or US.",
    "island.output": "Drag the island onto a monitor, or select a monitor directly.",
    "island.respectZone": "Reserve space above tiled windows for the collapsed island.",
    "island.workspaceIndicator": "Show workspace dots in the island when switching workspaces.",
    "island.notch": "Join the top edge of the pill to the screen.",
    "appearance.wallpaperAccent": "Use the accent color from your current wallpaper.",
    "clock.showSeconds": "Updates the visible shell clock once per second.",
    "notification.timeout": "Used when an app leaves its timeout unspecified.",
    "visualizer.output": "Use the Dynamic Island’s monitor, or choose a specific display.",
    "visualizer.mirror": "For the Bars style, grow each band from the middle.",
    "visualizer.peakHold": "Show peak caps in Bars and Radial styles.",
    "widgets.lyricsStyle": "Choose alternating word colors, a featured active line, or a softly staggered layout.",
    "hyprland.animations": "Controls Hyprland’s window and workspace animations.",
    "hyprland.keyboardLayout": "XKB layout codes, such as us or us,de. Press Enter to apply.",
    "system.reset": "Restore Sonnet defaults and clear its Hyprland overrides."
};

function forPage(page, controls) {
    if (page === "system") return system.concat(controls.filter(control => control.key.startsWith("clipboard.")));
    if (page === "motion") {
        const order = ["Island", "Launcher", "Wallpaper", "Lock screen", "Recorder", "Share picker", "Dock", "Onboarding", "Other"];
        const rows = controls.filter(control => control.key.startsWith("motion."));
        return order.reduce((ordered, name) => ordered.concat(rows.filter(control => control.group === name)), []);
    }
    if (page === "lock") {
        const rows = [];
        for (const title of Object.keys(lock)) {
            for (const name of lock[title]) {
                const spec = controls.find(control => control.key === "motion." + name);
                if (spec) rows.push(Object.assign({}, spec, { group: title }));
            }
        }
        return rows.concat(controls.filter(control => control.key.startsWith("lock.")));
    }
    if (page === "desktop") {
        const overview = controls.filter(control => control.key.startsWith("overview.") || control.key === workspaceIndicator)
            .map(control => Object.assign({}, control, { group: "Workspace Overview" }));
        const visualizer = controls.filter(control => control.key.startsWith("visualizer."))
            .map(control => Object.assign({}, control, { group: "Desktop Visualizer · " + control.group }));
        const smoothing = controls.filter(control => control.key.startsWith("motion.desktopSpectrum"))
            .map(control => Object.assign({}, control, { group: "Desktop Visualizer · Smoothing" }));
        const widgets = controls.filter(control => control.key === "widgets.lyricsStyle");
        return overview.concat(widgets, visualizer, smoothing);
    }
    const rows = controls.filter(control => control.key.startsWith(page + ".")
        && control.kind !== "internal" && control.key !== workspaceIndicator);
    if (page === "dock") return rows.concat({
        key: "dock.resetPinned", kind: "button", label: "Reset pinned apps", button: "Reset…", group: "Icons"
    });
    if (page === "clock") return rows.concat(controls.filter(control => control.key.startsWith("weather.")));
    return page === "appearance" ? [wallpaper].concat(rows) : rows;
}

function groups(page, controls, query, entries) {
    const visible = [];
    const candidates = query ? entries : entries.filter(entry => entry.id === page);
    for (const entry of candidates) {
        const matches = new Map();
        for (const spec of forPage(entry.id, controls)) {
            if (query && ![spec.label, spec.key, spec.group, entry.title, descriptions[spec.key] ?? ""]
                    .some(value => value.toLowerCase().includes(query))) continue;
            const isDisplay = spec.kind === "output";
            const description = descriptions[spec.key] ?? "";
            const name = isDisplay ? spec.group : query ? entry.title : entry.id === "island" ? "" : spec.group;
            if (!matches.has(name)) {
                const section = { title: name, description: isDisplay ? description : "",
                    rows: [], resettable: !query && entry.id === "motion" };
                visible.push(section);
                matches.set(name, section);
            }
            matches.get(name).rows.push(Object.assign({}, spec, { description: isDisplay ? "" : description }));
        }
    }
    return visible;
}
