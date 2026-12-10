# Wallpaper picker

Super+Shift+W morphs the existing island into a 640 × 112 logical-pixel carousel, keeping
SF Pro Display and the live pywal palette. The default directory is **`~/Pictures/Wallpaper`**
(singular). It is created on first opening. Add PNG, JPG/JPEG or WebP files, then reopen to
rescan. An empty directory produces a compact 100 px message instead of an empty carousel.

- Left/Right, mouse wheel, horizontal trackpad scrolling, or a horizontal drag browse and preview each selection.
- Hover a thumbnail to preview it without moving the selection.
- Clicking a side thumbnail centers that image. Click the centered thumbnail or press Enter to apply. The confirmation sound plays as the checkmark starts drawing.
- Escape or Super+Shift+W closes. Picking an image closes the carousel immediately.

Navigation wraps in both directions. A signed, unwrapped animation coordinate preserves
continuous spring travel through the final/first image boundary. There is no autoplay.
Each display fades in the first decoded preview over open apps and crossfades between images.
The island stays above the preview on its display and remains the only interactive part
of Sonnet's overlay. Closing fades out the preview and reveals the desktop again.
Reduced motion (`SONNET_REDUCED_MOTION=1`) snaps carousel and preview changes.
Only applying an image changes the saved wallpaper and regenerates the palette.
The picker shows thumbnails with accessible image names. A discovery or provider error
can add a 24 px message when the picker is open. Reopening selects the saved current
image when it belongs to the catalog. The helper applies one image at a time. A pick
made while it runs replaces any pending pick. Confirming an image fades the preview
away to reveal the native wallpaper transition behind open apps.

An accepted pick plays a 2.4-second drop, impact with two ripples, checkmark,
and return on the island's display. The island and the animated checkmark use
the new pywal palette as soon as it is published. The gesture runs on a fixed
timeline.
Reduced motion keeps the gesture at the top of the display and uses crossfades.
Run `sonnet ipc island wallpaper-success` to preview the gesture by itself.
See [MOTION.md](MOTION.md#wallpaper-pick-gesture).

## Desktop integration

The shell registers the native shortcut `sonnet:wallpaper`. This desktop's binding lives in
`~/.config/hypr/features/sonnet/bindings.lua`:

```lua
hl.bind("SUPER + SHIFT + W", hl.dsp.global("sonnet:wallpaper"), {
    description = "Sonnet island wallpaper picker",
})
```

`sonnet ipc wallpaper toggle` or `sonnet island wallpaper` opens from the CLI.
`sonnet ipc wallpaper get` returns the current snapshot. See [PROTOCOL.md](PROTOCOL.md).

Application deliberately reuses the installed Hyprland wallpaper pipeline:

| Path | Purpose |
|---|---|
| `$HYPR_CONFIG_ROOT/scripts/wallpaper/restore` | Compatibility entry point into Sonnet; default config root `$XDG_CONFIG_HOME/hypr` or `~/.config/hypr` |
| `integrations/hyprland/wallpaper/` | Wallpaper and transition implementation in the Sonnet checkout |
| `$XDG_STATE_HOME/hypr/wallpaper` | Saved current image; default `~/.local/state/hypr/wallpaper` |
| `$XDG_CACHE_HOME/hypr/pywal/colors/colors.json` | Helper-generated palette; default cache `~/.cache` |
| `$PYWAL_CACHE_DIR/colors.json` | Sonnet's palette source; default `~/.cache/wal/colors.json` |

The installed helper uses `awww-daemon` and `awww` in the same Wayland session as Sonnet.
Hyprland startup restores the saved image without a transition. Each confirmed change
reveals the new wallpaper with an expanding circle from the center of each display at
60 FPS over 1.6 seconds. Setting
`SONNET_REDUCED_MOTION=1` in the daemon's environment makes applies immediate.
The helper also extracts pywal colors and refreshes desktop themes.
The login startup helper continues to wallpaper restore if an earlier service fails.

The daemon revalidates catalog containment and invokes `bash <helper> <image>` with direct
argv. It accepts no client-supplied path or command. A 120-second deadline bounds the child;
cancellation kills its owned process group. After helper success, Sonnet verifies that the
palette identifies the selected image, validates its exact bytes, and atomically publishes
them to the configured Sonnet source. Theme updates remain change-only. A palette-sync
failure explicitly says the wallpaper was set but colors could not be synchronized; it
does not pretend to roll back the external desktop action.

## Live application colors

The installed Hyprland helper publishes the palette after setting the wallpaper
and before refreshing the compositor and app themes.
It switches named GTK 3 and GTK 4 themes through GSettings and XSettings. Helium follows
its GTK theme setting. It updates qt5ct and qt6ct color schemes, Vesktop’s enabled
System24 stylesheet, and the Foot and tmux themes. Already-open apps that listen for
their toolkit’s theme updates repaint in place. Applications with a separate theme
or a cached stylesheet handle appearance themselves.

This also applies when the Hyprland helper is called directly. Carousel previews
only display the image. They leave the current app palette alone.

## Resource bounds

Discovery runs only on opening: at most eight subdirectory levels, 16,384 entries and 2,048
images. External symlinks are excluded; unusual/non-UTF-8 or oversized URLs are skipped.
The socket carries at most five neighbor records, never image bytes or the full catalog.
QML requests 152 × 92 thumbnails and keeps the decoded cards whose slots remain visible
as the carousel moves. It uses asynchronous native decoding and rounded native clipping
and unloads the picker after closing. The island keeps its native surface size and position
as the separate fullscreen overlays appear and disappear. No file polling, background scan
or idle animation runs.

## Verification

```sh
cargo test --offline
cargo clippy --offline --all-targets -- -D warnings
cargo fmt --check
cargo build --release --bins --offline
python3 tests/wallpaper_check.py
# In the real Wayland session:
python3 tests/wallpaper_check.py --native --measure
```

The isolated harness exercises the real daemon/socket/QML with private HOME/XDG paths,
synthetic images and a controlled helper. It covers filtering through IPC, escaped filenames, bounded
previews, empty/single cases, selection-driven previews, image crossfades, wrap motion, reduced motion, explicit apply, palette bridging,
invalid palette preservation, errors, busy/late completions and descendant cleanup.
Native checks also cover Enter activation, acceptance-time animation and closure,
the checkmark breath, impact ripples, palette handoff, repeated triggers, reduced motion,
and quarter-speed playback.
`--native` captures actual RHI-rendered images. This host's software backend loads the images
but cannot render `ClippingRectangle` correctly, so offscreen state tests are not visual proof.

Live Hyprland checks verified that arrow navigation updates the preview over open apps on two outputs,
with intermediate crossfade frames. Escape restored the original pixels, and the saved wallpaper
and pywal palette remained byte-identical. At rest the production island layer is 680 × 428 including
padding and spring room, with a 4 px visible top gap. The apply pipeline was verified through the isolated helper. Resource measurements
and their scope are in [PERF.md](PERF.md). Screen-reader announcements are implemented through
Qt accessibility but actual speech output was not independently tested.

Verified native references: [GlobalShortcut](https://quickshell.org/docs/v0.3.2/types/Quickshell.Hyprland/GlobalShortcut/),
[WlrLayershell](https://quickshell.org/docs/v0.3.2/types/Quickshell.Wayland/WlrLayershell/),
[ClippingRectangle](https://quickshell.org/docs/v0.3.2/types/Quickshell.Widgets/ClippingRectangle/),
[Image](https://doc.qt.io/qt-6/qml-qtquick-image.html),
[SpringAnimation](https://doc.qt.io/qt-6/qml-qtquick-springanimation.html),
[DragHandler](https://doc.qt.io/qt-6/qml-qtquick-draghandler.html) and
[WheelHandler](https://doc.qt.io/qt-6/qml-qtquick-wheelhandler.html).
Qt here clears drag translation before deactivation; the picker retains the last active
displacement in its input handler rather than relying on release-time translation.

Wallpaper apply refreshes Hyprland with `hyprctl reload config-only` so the
palette update keeps the outputs running. For native Lua configs, let
QuickShell own the preview and gesture fades:

```lua
hl.layer_rule({ match = { namespace = "^sonnet-wallpaper-(preview|pick)$" }, no_anim = true })
```
