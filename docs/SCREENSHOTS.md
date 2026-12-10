# Screenshot tools

Press **Super+P** to open the capture pane in the island. Click a mode or use
Left/Right and Enter. Press **Super+Shift+S** to start dragging an area immediately.

- **Area** lets you drag a rectangular region across the desktop. The solid pywal cursor,
  corner marks, thirds grid, and dimensions follow the selection.
- **Window** highlights a single window under the pointer on the active workspace.
  Foreground windows stay dimmed where they overlap the selection. Click to capture
  the selected window directly through Hyprland, including its covered areas.
- **Fullscreen** captures the display that was focused when the menu opened.

The island stays visible during selection. To capture Control Center, Media,
or another open page, leave it open, press **Super+Shift+S**, and drag around
it. The direct shortcut preserves the page when you save or cancel.
Escape or right-click cancels selection. When a capture is confirmed, the
chooser retracts with the usual island motion. Capture waits for the compact
island to be presented and the selection overlay to close. Successful
captures in all three modes play the same shutter over the saved bounds.
At normal speed, the 510 ms sequence eases closed, pauses briefly, and
eases open. Reduced motion uses a 220 ms outline pulse.

PNG files go to `Screenshots` inside the XDG Pictures directory, or
`~/Pictures/Screenshots` as a fallback. Set an absolute `HYPR_SCREENSHOT_DIR`
in the Sonnet daemon's environment to choose a different folder. Sonnet also
copies the PNG with `wl-copy` when available. The file is saved even when the
clipboard is unavailable. The capture backend uses `grim` with native foreign
toplevel support for Window mode (tested with grim 1.5.0 and Hyprland 0.56.2).

For a native Hyprland Lua config, add the shortcut and disable compositor
animations on the Sonnet capture surfaces:

```lua
hl.bind("SUPER + P", hl.dsp.global("sonnet:capture"), { description = "Sonnet screenshot tools" })
hl.bind("SUPER + SHIFT + S", hl.dsp.global("sonnet:capture-area"), { description = "Capture area with Sonnet" })
hl.layer_rule({ match = { namespace = "^sonnet-(island|capture-(selection|shutter))$" }, no_anim = true })
```

The installed config uses Super+Alt+P for display profile cycling. You can also
open the chooser with `sonnet ipc capture toggle`.

The artwork uses Sonnet's pywal roles, existing springs, and SF Pro Display.
The camera shutter and timings are in [Motion.qml](../shell/core/Motion.qml).
Its playback follows `timeScale` and `SONNET_REDUCED_MOTION`.

API references for [Hyprland IPC](https://wiki.hypr.land/ipc/),
[QuickShell PanelWindow](https://quickshell.org/docs/v0.3.2/types/Quickshell/PanelWindow/),
and [HyprlandEvent](https://quickshell.org/docs/v0.3.2/types/Quickshell.Hyprland/HyprlandEvent/).
