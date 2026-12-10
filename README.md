# Sonnet

## Install Sonnet as your Hyprland shell

Build Sonnet, then preview the takeover. The installer uses your existing
Hyprland login and requires native Lua support. It deploys Sonnet's startup,
shortcuts, and screen-share picker with a restore record for the affected files.

```sh
cargo build --release --bins
./integrations/hyprland/desktop session health
./integrations/hyprland/desktop setup preview
./integrations/hyprland/desktop setup install
```

Log out and back into Hyprland to start the full desktop. **Super+C → System**
contains the same health checks and a shareable report. For prerequisites,
configuration ownership, and rollback, see [Desktop setup](docs/SETUP.md).

A lightweight Hyprland shell built around one compact dynamic island. State, scripting,
and themes live in Rust; QML renders them. The island is 168 × 28 logical pixels at rest:
Tangerang weather on the left, time in the center, and a battery icon on the right.
The launcher opens to 320 pixels wide and the wallpaper picker opens to 640. **Super+S** morphs the island into a simple
Spotlight-like app launcher with up to three visible results and a height that fits the matches.
Type a name or an abbreviation such as `ffx` for Firefox, use Up/Down, and press
Enter; Escape or Super+S dismisses it. Successful launches retract the pill.
**Super+Shift+W** opens a smooth, wrapping wallpaper carousel in the same island.
Add PNG, JPEG or WebP images to **`~/Pictures/Wallpaper`**. Browse with Left/Right, the
wheel, or a horizontal drag. Each selection crossfades over open apps on every display,
with the island visible above it. Hovering a thumbnail also previews it. Press Enter
or click the centered thumbnail to apply, or press Escape to dismiss the preview.

**Super+X** expands the separate app dock. Search for an app and drag it into
the edge row to pin it. Drag pins to reorder them, or drag any app out of the
row to remove its dock icon. The Dock page in
Sonnet Settings controls placement, appearance, hover magnification, and auto-hide.

**Super+N** opens the Widget Editor in the island. Scroll the library and drag
a widget onto either display, or select its name to add it in a free spot.
Drag an existing widget to move it and use its bottom-right handle to resize.
**Done** keeps the saved layout on the desktop. The edit toolbar has **Undo**,
**Snap**, and **Clear** for that display.

Desktop notifications briefly widen the island into a 288 × 56 banner with a bell,
title, and up to two lines of text. Click the banner to dismiss it. Focus mode
keeps active notifications in Control Center and suppresses the banner.

Click the island or press **Super+T** to open Control Center for Wi-Fi, Bluetooth, Focus, Night
Light, display brightness, sound, and active notifications. See [Control center](docs/CONTROL_CENTER.md)
for provider support and shortcut setup.

**Super+Q** opens the island power menu with Lock, Log out, Reboot, and Shut down.
**Super+L** locks the screen directly.
Each action transitions to an inline confirmation with Cancel focused first. [Power menu](docs/POWER_MENU.md)

**Super+P** opens [Screenshot tools](docs/SCREENSHOTS.md) in the island. Drag an
area, select a window, or capture the focused display. Sonnet saves a PNG and
copies it to the clipboard. **Super+Shift+S** jumps straight to area
selection.

**Super+V** morphs the island into clipboard history. Choose **All**, **Text**,
or **Images** in the centered tabs. Browse with the arrow keys and click
an item or press Enter to copy it. Escape closes the picker. Image previews
appear inside their history items. The picker reads the session’s existing
cliphist store.

**Sonnet Lock** uses Hyprland's session-lock protocol and a local PAM profile.
Start with `sonnet ipc lock-preview`. See [Lock screen](docs/LOCK_SCREEN.md) for
the real lock command, hypridle setup, and motion tuning.

Requires Linux (inotify and Unix sockets), stable Rust 1.88+, a C compiler for vendored Lua 5.4,
QuickShell 0.3.2+ on Qt 6.10+, and its QtQuick, QtQuick.Effects, QtQuick.Timeline,
Quickshell.Io, Quickshell.Wayland, Quickshell.Hyprland,
Quickshell.Widgets and
Qt.labs.folderlistmodel modules, plus Qt's SVG image plugin for the supplied icons.
Void packages QtQuick.Timeline as `qt6-quicktimeline`.
Hyprland must already be running to load the actual panel.
pywal is optional until you want wallpaper-derived colors. `curl` is required only for online
weather. GLib's `gio` tool handles application activation; terminal apps need a terminal
configured for GIO. The daemon uses native Linux timerfd and power-supply uevents, without
a D-Bus helper or additional Rust dependency. Shortcut registration and popup dismissal use
native Hyprland protocols.

```sh
cargo build --release --bins
export PATH="$PWD/target/release:$PATH"
sonnet daemon
```

In another terminal in the same desktop session:

```sh
SONNET_TRACE=1 qs -p shell/
sonnet status
sonnet --json theme get
sonnet island expanded
sonnet run examples/ipc_register.lua
sonnet ipc example hello 'Sonnet'
sonnet ipc example add 20 22
sonnet ipc list
sonnet run examples/hello.lua first second
sonnet reload
```

Bind Super+S in Hyprland (replace an existing launcher binding):

```lua
hl.bind("SUPER + S", hl.dsp.global("sonnet:launcher"), {
    description = "Sonnet island application launcher",
})
```

For older Hyprland configs: `bind = SUPER, S, global, sonnet:launcher`.
`sonnet ipc launcher toggle` is the CLI equivalent. See [launcher behavior and tests](docs/LAUNCHER.md).

Bind the wallpaper picker in the same Hyprland configuration:

```lua
hl.bind("SUPER + SHIFT + W", hl.dsp.global("sonnet:wallpaper"), {
    description = "Sonnet island wallpaper picker",
})
```

`sonnet ipc wallpaper toggle` is the CLI equivalent. Applying uses this desktop's existing
`~/.config/hypr/scripts/wallpaper/restore` entry point for randomized awww transitions and
synchronizes its generated pywal palette with Sonnet. The local configuration forwards
desktop actions to the per-feature helpers in [integrations/hyprland](integrations/hyprland).
See [wallpaper behavior, dependencies and tests](docs/WALLPAPER.md).

`XDG_RUNTIME_DIR` must be an existing directory owned by you with mode 0700; the socket is
`$XDG_RUNTIME_DIR/sonnet.sock` (0600). Do not run a second daemon instance.
`sonnetd` is also built as a standalone binary using the same library as `sonnet daemon`.
SIGINT and SIGTERM shut down the daemon, close clients, cancel Lua tasks and remove its socket.

For Hyprland login startup, launch `sonnet daemon` and `qs --no-duplicate --path <checkout>/shell`
with the session’s Wayland and D-Bus environment. Stop the owned daemon on logout so
the next session can bind the IPC socket. Sonnet serves `org.freedesktop.Notifications`
on the session bus. Hyprland startup lets Sonnet take over from Mako when Mako
holds the name on the same Wayland display. Apps such as `notify-send` then reach Sonnet.

Press **Super+Shift+M** for workspaces on the island’s display, MPRIS playback
controls, and tray items. Right-click a tray item to open its menu.

Select island or standalone banners in Settings → Notifications. Volume,
brightness, and Caps Lock use a bottom-center OSD on the island's display.
Settings → Control Center controls volume feedback. Set the weather city
and optional two-letter country code in Settings → Clock & Date.

Screen-sharing requests from XDPH open the island's Windows and Display picker.
Run `sonnet ipc picker preview` for a synthetic demo. [Portal setup and motion settings](docs/PICKER.md)

Notification banners and wallpaper selection steps play the supplied sounds
through PipeWire's `pw-play` with MP3 support.

The first daemon start creates `$XDG_CONFIG_HOME/sonnet/init.lua` (default
`~/.config/sonnet/init.lua`) without overwriting existing content. `sonnet reload` replaces
the Lua runtime and reruns this file; `sonnet run` adds code to the current shared runtime.
CLI script arguments remain strings and arrive as a single Lua table through `local args = ...`.

The theme source defaults to `~/.cache/wal/colors.json`, matching pywal 3.3. Set
`PYWAL_CACHE_DIR` to an absolute directory to relocate it. pywal 3.3 does not use
`XDG_CACHE_HOME` for this file. Run `wal -i /path/to/image` in the same environment;
`SONNET_TRACE=1` logs received events and the actual Theme.qml accent binding.
Missing palettes use daemon-side defaults; bad updates preserve the last valid palette.

Typography uses **SF Pro Display** throughout (13 px clock, 11 px readings, 10 px metadata).
Install Regular, Medium and Semibold from
[Apple’s official SF Pro package](https://developer.apple.com/fonts/) as user fonts; font
binaries are not redistributed in this repository. Verify the family with
`fc-match 'SF Pro Display'`. Restart QuickShell after installing fonts if it has cached its
font database.

The cloud and battery icons come from the supplied `assets/` SVGs and follow the pywal
palette. Keep `assets/` next to `shell/` when copying the configuration. The battery shows
its charge level, the plugged-in bolt, or the unavailable alert as appropriate.

The island appears when the daemon is connected and its palette is ready. `sonnet island
expanded`, `collapsed`, and `hidden` remain available; `sonnet ipc island toggle` toggles in
the daemon, and `sonnet ipc island glance` returns the display snapshot. Keyboard Space/Enter
and accessible press actions toggle the island. `SONNET_REDUCED_MOTION=1 qs -p shell/` skips
spatial motion. The transparent window has a rounded input mask matching the current pill,
so the rest of its fixed bounds passes input through to the desktop.
Use `sonnet ipc motion set '{"widthSpring":3.8}'` to tune the spring live.
[Motion settings and defaults](docs/MOTION.md)

The clock is local 24-hour time and wakes at minute boundaries, including after realtime
clock changes or resume. The battery is the first primary system battery in sysfs; machines
without a readable battery show an unavailable state. Battery changes use kernel events.
Weather is fixed to **Tangerang, Celsius** for this slice, as requested. It uses
[Open-Meteo](https://open-meteo.com/) current conditions and geocoding (GeoNames-backed).
Weather loads at startup and refreshes on expansion when the ten-minute cache expires;
a failed request can retry on a later expansion after 30 seconds. No background HTTP polling
runs. Offline weather shows `—°`. Location selection and additional island modules remain
later work.

`--json` is a global flag **before** the command. IPC arguments are JSON when parseable,
otherwise strings. To force the string `42`, pass `'"42"'`. Exit codes: 0 success,
1 daemon/script/transport failure, 2 invalid CLI syntax. Completions support bash, zsh, and fish:

```sh
sonnet completions bash > /tmp/sonnet.bash
source /tmp/sonnet.bash
```

With the daemon running, completions include IPC methods and registered Lua
targets. Top-level commands and built-in target names are available offline.

```sh
sonnet --json subscribe island.changed theme.changed
```

The first line contains the subscription snapshot. Following lines contain
matching events. Run `sonnet subscribe` with no filters to follow all events.

```sh
cargo test
cargo clippy --all-targets -- -D warnings
cargo fmt --check
python3 tests/qml_check.py
python3 tests/island_check.py --measure
python3 tests/wallpaper_check.py
# In the Hyprland session, for real image rendering and idle measurements:
python3 tests/wallpaper_check.py --native --measure
# On an unrestricted host; starts isolated test processes and records idle resources:
python3 tests/acceptance.py --qml --wal-image /path/to/image
```

The acceptance runner isolates Sonnet configuration, pywal cache, runtime, state and data directories.
Its pywal invocation skips wallpaper changes, terminals, TTY and application reloads. Omitting
`--qml` tests the real socket and Lua/CLI paths without a compositor. Omitting `--wal-image`
uses a palette file fixture. The manual release benchmark is ignored by ordinary cargo test:

```sh
cargo test --release --test foundation release_profile_workload -- --ignored --nocapture
```

See [architecture](docs/ARCHITECTURE.md), [protocol](docs/PROTOCOL.md),
[Lua API](docs/LUA_API.md), and [measurements and verification limits](docs/PERF.md).

## Screen recording

Press **Super+Z** to open the recorder island. Hover over an active recording
to hide, pause, resume, or stop it. Use `sonnet ipc recorder preview` to try
the animation and controls with a fake recording. The recorder needs
GPU Screen Recorder, and region selection uses `slurp`. See the
[recorder guide](docs/RECORDER.md) for preferences, tuning, and capture behavior.

## Settings

Press **Super+C** to open Settings. Use **Ctrl+F** to search across pages,
**Tab** to focus controls, arrow keys to adjust sliders, and **Escape** to
close the panel. Double-click a slider to restore its default. On the Island
page, enable **Respect zone** to reserve the collapsed island's space above
tiled windows.

The daemon stores preferences in `${XDG_CONFIG_HOME:-~/.config}/sonnet/settings.json`.
The file uses flat keys such as `"island.width"` and `"motion.timeScale"`. Hand edits
are applied live. Run `sonnet ipc settings schema` to list supported values and ranges.

For a native Hyprland Lua setup, place the following in
`~/.config/hypr/config/sonnet-generated.lua` when setting up the integration.

```lua
-- Managed by Sonnet Settings.
-- settings: {}
hl.config({})
hl.unbind("SUPER + C")
hl.bind("SUPER + C", hl.dsp.global("sonnet:settings"), { description = "Open Sonnet settings" })
```

Append `require("config.sonnet-generated")` to `hyprland.lua` after the usual
configuration and keybindings. Keep a backup of that file before adding the include.
The generated module takes over Super+C. Restart Sonnet’s daemon inside the compositor
session after adding the include.
