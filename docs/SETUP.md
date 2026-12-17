# Sonnet desktop setup

The installer uses the normal Hyprland login. It deploys a native Lua
configuration with Sonnet's island, dock, launcher, notifications, lock screen,
wallpaper and XDPH screen-share picker. The profile also supplies window and
workspace shortcuts, audio keys, and permissive monitor auto-detection.

## Prerequisites

Sonnet needs Hyprland with native Lua config support, Rust 1.88+, and a C
compiler for vendored Lua 5.4. The quick installer detects Arch-based, Void,
Debian/Ubuntu-based, Fedora, and openSUSE systems. Keep the checkout in place
after installing.

- **Renderer:** QuickShell 0.3.2+ on Qt 6.10+, with QtQuick, QtQuick.Effects,
  QtQuick.Timeline, Qt.labs.folderlistmodel, the Qt SVG image plugin, and the
  QuickShell Io, Wayland, Hyprland, and Widgets modules. Void packages
  QtQuick.Timeline as `qt6-quicktimeline`.
- **Installer and desktop tools:** Python 3, `hyprctl`, GLib's `gio` and
  `gdbus`, `awww`, `awww-daemon`, pywal (`wal`), `wl-paste`, `wl-copy`,
  `cliphist`, `grim`, `slurp`, and Kitty. Install JetBrainsMono Nerd Font
  Mono to match the bundled terminal profile's typography.
- **Session services:** a Wayland and D-Bus session, a graphical polkit agent
  such as `polkit-gnome`, PipeWire with WirePlumber for audio, and
  `xdg-desktop-portal-hyprland` for screen sharing. GPU Screen Recorder is
  optional. Online weather uses `curl`.

The desktop profile is installed per-user. Manual setup and other distributions
require installing dependencies through your usual package sources.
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

Run this from a terminal inside Hyprland or from a TTY:

```sh
curl -fsSL https://raw.githubusercontent.com/endlevell/sonnet/refs/heads/main/install.sh | bash
```

The installer defaults to the `v0.1.0-preview.2` source tag and prints the
selected commit. The release includes a source archive and SHA-256 checksum.
System Health shows the version reported by the installed CLI.

For an offline source checkout, download the source archive and `SHA256SUMS`
from the [preview release](https://github.com/endlevell/sonnet/releases/tag/v0.1.0-preview.2)
into the same directory. Run `sha256sum -c SHA256SUMS` before extracting it.
Dependency installation and the first Cargo build may still require network access.

To try the development branch, pass `--dev`.

```sh
curl -fsSL https://raw.githubusercontent.com/endlevell/sonnet/refs/heads/main/install.sh | bash -s -- --dev
```

The command needs `curl`, Bash, and an interactive terminal. To install packages,
use a desktop account with `sudo` or `doas` access.

- **Install Sonnet** lists missing packages before invoking the package manager.
  On Arch this includes a full pacman upgrade if repository packages are needed.
  When `wal` is missing, the installer shows the AUR recipe for `python-pywal16`
  and asks before building it as your user and installing the resulting package.
  On Void it uses XBPS. Hyprland and its portal must already be installed if
  your configured Void repositories do not provide them.
- For Debian and Ubuntu derivatives, Fedora, and openSUSE, the installer uses
  APT, DNF, or Zypper respectively. The preflight needs current repository
  metadata and compatible packages: Hyprland 0.56+, QuickShell 0.3.2+, and Qt
  6.10+. Older releases can lack these versions, including Debian stable with
  older backports. The installer keeps your existing repository configuration.
  It can build a pinned awww release with Rust 1.89+ and install a verified
  Pywal16 wheel inside the checkout when those tools are unavailable.
- On NixOS and image-based Fedora systems, provision dependencies through the
  system configuration or image layer before running the installer. The
  installer checks the tools already available on these systems.
- **Preview changes** needs Git and Python 3. It displays the proposed profile
  changes without installing packages or editing your configuration.

After checking packages, the installer previews the profile changes and requests
confirmation before building Sonnet. Pressing Enter at a confirmation cancels.
Packages already installed through the package manager remain installed if you
cancel the profile step. GPU Screen Recorder is optional and stays a separate
install.

After confirmation, the installer builds Sonnet, places the checkout in
`${XDG_DATA_HOME:-$HOME/.local/share}/sonnet/checkout`, and runs the standard
setup. That checkout contains the shell, assets, and tools used at login.
Setup links the built CLI at `~/.local/bin/sonnet` and keeps any existing entry
at that path. With `~/.local/bin` on your PATH, you can run `sonnet` from any
directory. Setup undo removes the link it created if it still points at that
install's binary.
If setup stops after placing the checkout, continue from that directory using
the manual steps below.

## Manual install

Clone the repository and build it if needed.

```sh
git clone https://github.com/endlevell/sonnet.git
cd sonnet
cargo build --locked --release --bins
```
Run the installer from the checkout. When Hyprland is running, setup reloads
the configuration and starts Sonnet in the current session. If your login
explicitly selects a different config file, point it at the installed
`hyprland.lua`.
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
get a `.before-sonnet` copy. Installs with the extended restore record also
restore application preferences on undo. Generated palette files remain
available. Older installs can use their `.before-sonnet` copies to restore
app preferences.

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

Run undo from a terminal or TTY. A live Hyprland session reloads the restored
configuration automatically. The
restore record includes original file modes and
symlink targets. If you edited a managed file after install, the undo command
saves its contents in a private JSON file and prints the location before
restoring the original. Sonnet preferences and data stay in their XDG
directories.
