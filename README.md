<h1 align="center">Sonnet</h1>

<p align="center"><strong>A lightweight Hyprland desktop shell built around a Dynamic Island.</strong></p>

<p align="center">
  <a href="https://hypr.land/"><img alt="Hyprland with native Lua" src="https://img.shields.io/badge/Hyprland-native%20Lua-237889?style=flat-square"></a>
  <a href="https://quickshell.org/"><img alt="QuickShell 0.3.2 or newer" src="https://img.shields.io/badge/QuickShell-0.3.2%2B-664CA0?style=flat-square"></a>
  <a href="https://www.rust-lang.org/"><img alt="Rust 1.88 or newer" src="https://img.shields.io/badge/Rust-1.88%2B-A64C2F?style=flat-square"></a>
</p>

<p align="center">
  <a href="#features">Features</a> ·
  <a href="#installation">Install</a> ·
  <a href="#shortcuts">Shortcuts</a> ·
  <a href="#documentation">Documentation</a>
</p>

The island shows the time, weather, and battery at a glance, then expands into
the launcher, media controls, and other desktop tools as you need them.
Wallpaper-derived colors carry across the desktop, from the dock to the lock screen.

<p align="center">
  <img src="docs/images/control-center.png" width="360" alt="Sonnet’s expanded Control Center showing network and Bluetooth controls, sliders for brightness and sound, and a sample notification">
</p>

## Features

| Area | What you can do |
| --- | --- |
| **Launch and organize** | Fuzzy app search, a drag-to-pin dock, and a workspace overview that lets you move windows between workspaces. |
| **Control your session** | Wi-Fi and Bluetooth controls, a per-app audio mixer, notification banners, and on-screen feedback for volume, brightness, and Caps Lock. |
| **Make it yours** | Live settings, a wallpaper carousel with pywal colors, and a widget editor for clocks, system stats, synchronized lyrics, and audio visualizers. |
| **Capture and share** | Area, window, and display screenshots, a GPU screen recorder, a portal screen-share picker, and clipboard history with image previews. |
| **Lock and resume** | A PAM-authenticated lock screen using the Wayland session-lock protocol, with a preview mode for testing its appearance. |

## Installation

Sonnet's full desktop setup has been tested on **Void Linux** with native Lua
Hyprland. You'll need **Rust 1.88+**, a C compiler, and **QuickShell 0.3.2+** on
**Qt 6.10+**. See the [setup guide](docs/SETUP.md#prerequisites) for the Qt modules
and desktop tools.

```sh
git clone https://github.com/endlevell/sonnet.git
cd sonnet
cargo build --release --bins
./integrations/hyprland/desktop session health
./integrations/hyprland/desktop setup preview
```

After reviewing the preview, run the installer from a TTY with Hyprland closed.

```sh
./integrations/hyprland/desktop setup install
```

Setup backs up the affected Hyprland files and installs Sonnet's startup,
shortcuts, and screen-share integration for your usual Hyprland login.
Keep the checkout in place and log back in to start Sonnet.
Open **Super+C → System → System Health** to check the running services.
To restore your previous setup, use [`setup undo`](docs/SETUP.md#restore-the-previous-setup).

## Shortcuts

These are the defaults installed by the Sonnet profile.

| Shortcut | Action |
| --- | --- |
| <kbd>Super</kbd> + <kbd>S</kbd> | App launcher |
| <kbd>Super</kbd> + <kbd>T</kbd> | Expanded island with Control Center, dashboard, and media |
| <kbd>Super</kbd> + <kbd>C</kbd> | Settings |
| <kbd>Super</kbd> + <kbd>Shift</kbd> + <kbd>W</kbd> | Wallpaper picker |
| <kbd>Super</kbd> + <kbd>W</kbd> | Workspace overview |
| <kbd>Super</kbd> + <kbd>X</kbd> | Dock editor |
| <kbd>Super</kbd> + <kbd>N</kbd> | Desktop widget editor |
| <kbd>Super</kbd> + <kbd>V</kbd> | Clipboard history |
| <kbd>Super</kbd> + <kbd>P</kbd> / <kbd>Super</kbd> + <kbd>Shift</kbd> + <kbd>S</kbd> | Screenshot chooser / direct area capture |
| <kbd>Super</kbd> + <kbd>Z</kbd> | Screen recorder |
| <kbd>Super</kbd> + <kbd>Q</kbd> / <kbd>Super</kbd> + <kbd>L</kbd> | Power menu / lock screen |

## Configuration

Use **Super+C** to open Settings and **Ctrl+F** to find a preference. Settings
are stored in `$XDG_CONFIG_HOME/sonnet/settings.json` (usually
`~/.config/sonnet/settings.json`) and can be edited live. Put wallpapers in
`~/Pictures/Wallpaper` and set your weather location under **Clock & Date**.

```sh
./target/release/sonnet status
./target/release/sonnet ipc settings schema
./target/release/sonnet ipc lock-preview
```

## Documentation

| Guide | Covers |
| --- | --- |
| [Desktop setup](docs/SETUP.md) | Requirements, install, diagnostics, and rollback |
| [Launcher](docs/LAUNCHER.md) · [Control Center](docs/CONTROL_CENTER.md) · [Wallpaper](docs/WALLPAPER.md) | Daily controls and their integrations |
| [Screenshots](docs/SCREENSHOTS.md) · [Recorder](docs/RECORDER.md) · [Screen sharing](docs/PICKER.md) | Capture tools, permissions, and preview commands |
| [Lock screen](docs/LOCK_SCREEN.md) · [Power menu](docs/POWER_MENU.md) · [Motion](docs/MOTION.md) | Session actions, idle locking, and animation settings |
| [Architecture](docs/ARCHITECTURE.md) · [IPC protocol](docs/PROTOCOL.md) · [Lua API](docs/LUA_API.md) · [Performance](docs/PERF.md) | Internals, scripting, and benchmarks |

## Development

Sonnet uses a Rust daemon for desktop state and Lua scripting, a CLI for local
IPC, and a QuickShell QML renderer. Keep `assets/` beside `shell/` so the
renderer can resolve its icons and sounds.

```sh
cargo fmt --check
cargo clippy --workspace --all-targets -- -D warnings
cargo test --workspace
python3 tests/qml_check.py
```
