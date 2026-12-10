# Sonnet desktop setup

The installer uses the normal Hyprland login. It deploys a native Lua
configuration with Sonnet's island, dock, launcher, notifications, lock screen,
wallpaper and XDPH screen-share picker. The profile also supplies window and
workspace shortcuts, audio keys, and permissive monitor auto-detection.

## Prerequisites

Start with a working Void Linux Hyprland session supporting native Lua config.
Build from source with Rust 1.88+ and a C compiler for vendored Lua 5.4. Keep
the checkout in place after installing.

- **Renderer:** QuickShell 0.3.2+ on Qt 6.10+, with QtQuick, QtQuick.Effects,
  QtQuick.Timeline, Qt.labs.folderlistmodel, the Qt SVG image plugin, and the
  QuickShell Io, Wayland, Hyprland, and Widgets modules. Void packages
  QtQuick.Timeline as `qt6-quicktimeline`.
- **Installer and desktop tools:** Python 3, `hyprctl`, GLib's `gio` and
  `gdbus`, `awww`, `awww-daemon`, pywal (`wal`), `wl-paste`, `wl-copy`,
  `cliphist`, `grim`, `slurp`, and Kitty. Install JetBrainsMono Nerd Font
  Mono to match the bundled terminal profile's typography.
- **Session services:** a Wayland and D-Bus session, PipeWire with WirePlumber
  for audio, and `xdg-desktop-portal-hyprland` for screen sharing. GPU Screen
  Recorder is optional. Online weather uses `curl`.

Setup is per-user. Use XBPS or your usual package sources for missing dependencies.
Check the system with:

```sh
./integrations/hyprland/desktop session health
./integrations/hyprland/desktop setup preview
```

Have xdg-desktop-portal-hyprland available on the session bus. GPU Screen
Recorder is optional. See the [Recorder guide](RECORDER.md) for capture support
and permissions and the [Lock Screen guide](LOCK_SCREEN.md) for authenticating
and integrating automatic idle locking.

## Quick install

From a TTY with Hyprland closed, run:

```sh
curl -fsSL https://raw.githubusercontent.com/endlevell/sonnet/refs/heads/main/install.sh | bash
```

The command needs `curl`, `git`, and an interactive terminal. Choose
**Preview changes** to see which files Sonnet would replace, or choose
**Install Sonnet** to review the same changes and confirm the install.
Pressing Enter at the confirmation cancels.

After confirmation, the installer builds Sonnet, places the checkout in
`${XDG_DATA_HOME:-$HOME/.local/share}/sonnet/checkout`, and runs the standard
setup. That checkout contains the shell, assets, and tools used at login.
If setup stops after placing the checkout, continue from that directory using
the manual steps below.

## Manual install

Clone the repository and build it if needed.

```sh
git clone https://github.com/endlevell/sonnet.git
cd sonnet
cargo build --locked --release --bins
```
Run the installer from the checkout. It is best to deploy from a TTY with
Hyprland closed because a running compositor may reload changed config files.
Use the normal Hyprland login after installation. If your login explicitly
selects a different config file, point it at the installed `hyprland.lua`.
The manual setup command runs without prompts. Use `setup preview` to review
the takeover before running `setup install`.

```sh
./integrations/hyprland/desktop setup install
```

The installer validates the profile and saves the originals before updating
`hyprland.lua`, `xdph.conf`, and `config/sonnet-generated.lua`. It uses
`$XDG_CONFIG_HOME/hypr` (default `~/.config/hypr`), where XDPH also looks for
its configuration. The new profile supersedes the old compositor entrypoint, its modules,
autostart entries, and shortcuts. Other files stay on disk. Displays default to
their preferred mode at scale 1. Custom monitor layouts and window rules can be
added to the installed Lua profile.
Existing XDPH settings such as forced shared-memory capture are preserved.
Portal chooser windows and application windows marked modal open floating
and centered.

The profile uses the macOS 2.0.1 Xcursor theme at 24 px. Setup reuses an
existing copy at `~/.icons/macOS` or downloads and verifies the pinned release
from [apple_cursor](https://github.com/ful1e5/apple_cursor/releases/tag/v2.0.1).
Undo restores the previous Hyprland cursor settings through the original
config and leaves the installed theme available to other apps.

### Terminal and app colors

**Super+Enter** opens Kitty. Its profile uses a non-blinking beam cursor,
short cursor trails, an animated visual bell, and wallpaper-colored tabs.
Wallpaper changes update Kitty's included palette and reload Kitty windows
in the current Hyprland session.

Setup previews the app integrations it detects and writes palette files for
existing GTK, qt5ct/qt6ct, Vesktop, Foot, and tmux config folders. Helium uses
the GTK palette when its appearance is set to GTK. Vesktop uses its existing
system24 base if present. Existing app config files changed during setup
get a `.before-sonnet` copy. The Hyprland rollback leaves the app theme
files available. Restore those copies separately to revert app preferences.

After logging in, open **Super+C → System → System Health**. The same checks
are available with `desktop session health` and `desktop session health --json`.
The report includes check names, statuses, and suggested repairs. It omits raw
process output, personal paths, and user content.

**Super+C → Keybinds** lists active Hyprland shortcuts. Use the filter to
find a binding, then edit its shortcut or action, remove it, or restore the
original. New bindings accept combinations such as `SUPER + SHIFT + K`
and can run a command, switch workspaces, or open Sonnet tools. The editor
manages ordinary keyboard shortcuts in the default submap.

## Restore the previous setup

Run this from your Sonnet checkout. For quick installs, that directory is
`${XDG_DATA_HOME:-$HOME/.local/share}/sonnet/checkout`.

```sh
./integrations/hyprland/desktop setup undo
```

Log out and back in. The restore record includes original file modes and
symlink targets. If you edited a managed file after install, the undo command
saves its contents in a private JSON file and prints the location before
restoring the original. Sonnet preferences and data stay in their XDG
directories.
