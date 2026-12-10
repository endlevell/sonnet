# Power menu

Press Super+Q to open or close the island power menu. Four borderless tiles use the supplied
icons and Sonnet's live pywal palette. The menu enters and retracts with the shared island
springs and follows `SONNET_REDUCED_MOTION`.

Hover over a tile or use Left and Right to move focus. The arrows wrap at the ends.
The highlight fades between four pywal-derived fills. Each mix preserves the live
palette's character and keeps the label readable. Tab also moves focus, and Space
or Enter selects the focused button. Each action opens a confirmation inside the
island with Cancel focused first. The tiles recede while the prompt heading and buttons
fade and rise into place. The confirm button becomes available after the entrance settles.
Cancel or Escape reverses the transition. Escape from the tile view closes the menu.

| Action | Native provider |
|---|---|
| Lock | Sonnet’s Wayland session lock and PAM prompt |
| Log out | The current Hyprland session via `hyprctl dispatch` |
| Reboot and Shut down | `loginctl` with the current session's elogind permissions |

The daemon runs the provider only after the corresponding action is authorized in the
current menu. Provider failures appear inside the island. The CLI toggle is
`sonnet ipc power toggle`.

## Hyprland binding

Bind the menu to Super+Q. Super+L locks directly.

```lua
hl.bind("SUPER + Q", hl.dsp.global("sonnet:power-menu"), {
    description = "Sonnet island power menu",
})
```

Hyprlang installations use `bind = SUPER, Q, global, sonnet:power-menu`.

## Verification

`python3 tests/power_check.py --measure` runs a private daemon and QuickShell with
simulated Hyprland and elogind commands. It verifies that confirming Lock
requests Sonnet’s native locker.
