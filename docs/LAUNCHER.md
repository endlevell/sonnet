# Island launcher

Super+S morphs the existing top island into a 320 px wide application search surface
with its own width token. The height fits its visible results: 92 px for one app,
128 px for two, and 164 px for three. The empty state uses the one-row height.
Progress or errors add 20 px only when present.
Height changes use the island's native spring, retain continuity when typing reverses the
target, and become immediate with reduced motion. The launcher uses up to 184 px of the
fixed native window's content height. The input mask follows only the visible pill.
The compact state is 168 × 28 with a 4 px top gap. The visual system is inherited from
the existing island: SF Pro Display, daemon-derived pywal roles, shared grid/radii, and
native spring motion. This extends the existing surface; it introduces no replacement
visual identity.

The reference-inspired layout uses a 40 px search header, 12 px search text, 11 px app
names, and 10 px descriptions/status, all in SF Pro Display. Each 36 px row has a 24 px
icon tile with a 16 px icon. A slim accent marker and a raised surface indicate selection.
Launch progress and errors appear only when relevant.

A single raised highlight and its accent glide together on Up/Down. The spring retargets
in flight as selection changes. Rows keep their identity by desktop ID across result
updates. Retained rows spring only when they change slots. New rows fade in over 120 ms
with a 4 px lift and up to 24 ms of stagger. Removed rows become non-interactive and fade
in place over 80 ms. The clipped viewport fits three slots.

The selected icon tile springs to 1.04×. Enter or a click briefly compresses the row to
0.98× before forwarding activation. Reduced motion applies row and height updates
immediately. Live overrides are documented in [MOTION.md](MOTION.md).

Type to search installed applications by localized name, generic name, keyword or desktop
ID. FZF V2 scores letters in order even when they are separated, so `cde` finds Code Editor.
Each space-separated term must match a field. Ranking favors more terms matched in the
app name, then the combined fuzzy score, then shorter names and alphabetical order.
Search is case-insensitive. With an empty query, apps are listed alphabetically.
Up to three rows are visible at once. Up/Down navigates the complete result set, Enter or a click
opens an app, and Escape or Super+S dismisses the launcher. A successful
launch retracts it. Failure leaves a readable error in place. Each opening refreshes the
catalog and starts with an empty query. There is no usage history or disk-backed ranking.

The search field takes keyboard focus on opening. The normal island and desktop regain
their usual focus behavior on dismissal. Reduced motion disables spatial interpolation.
The loader discards launcher content after retraction. The native input mask follows the
visible silhouette; no full-screen overlay is added.

## Ownership

`AppCatalog` reads XDG application directories in precedence order, respects Hidden,
NoDisplay, OnlyShowIn/NotShowIn and TryExec, and bounds desktop files to 64 KiB. It considers
at most 16,384 desktop IDs and eight directory levels. `LauncherService` owns matching,
selection, snapshots and activation. QML renders at most three rows and forwards input.

Hyprland session starts and shell restarts fill missing XDG data paths from the
active compositor. A directly started daemon with an unset or empty
`XDG_DATA_DIRS` also searches the standard user and system Flatpak exports.
An explicit `XDG_DATA_DIRS` keeps its configured search order.

Activation accepts a known desktop ID, never a shell command or arbitrary path. GLib's
installed `gio launch` handles Exec quoting, field codes, working directories, D-Bus
activation and terminal requests. Terminal apps require a terminal configured for GIO.
One launch handoff may be pending; its child is reaped and has a five-second deadline.
A late completion cannot dismiss a newer launcher session.
An accepted handoff morphs the island into a compact progress rail. The rounded
segment stays within the track throughout the sweep. It indicates launch activity.
Reduced motion uses a still segment.

Catalog scans happen only on opening. The daemon runs an in-process Rust port of
FZF's scoring, with its greedy fallback for unusually long fields. Native app icons
use the current Qt icon theme; a themed vector
fallback covers missing icons. The search and fallback vectors are local assets.

## Shortcut setup

With current Hyprland Lua configuration:

```lua
hl.bind("SUPER + S", hl.dsp.global("sonnet:launcher"), {
    description = "Sonnet island application launcher",
})
```

Older Hyprland configurations use `bind = SUPER, S, global, sonnet:launcher`.
Replace an existing binding for the same key combination. Sonnet registers the native
global shortcut while QuickShell is running. The CLI equivalent is
`sonnet ipc launcher toggle`; `sonnet island launcher` also opens this mode.

## Verification

`python3 tests/launcher_check.py --measure` runs the real daemon, RPC and QML renderer with
private XDG fixtures. It checks desktop overrides/filtering, typed and fuzzy queries, three-row
navigation, the shared highlight and stable row identities, row displacement and exit,
press feedback and canceled activation, live overrides, zero/one/two/three-result heights,
in-flight resizing reversal, reduced-motion
resizing, error spacing, fixed native capacity, invalid requests, fallback icons, native GIO argument quoting, automatic
collapse, fresh displayed query/focus for settled and rapid reopen, accessible selection,
and loader teardown. Screenshots use explicitly synthetic apps. Text selection uses the
existing foreground/background pair with at least 4.5:1 contrast. Selected result/error
changes are announced through Qt accessibility; native screen-reader speech was not tested.
The live desktop proof separately exercised the registered global shortcut, actual focused
keyboard input, Up/Down/Enter, a temporary harmless desktop-file launch, Escape and rapid
reopening.

References: [desktop entries](https://specifications.freedesktop.org/desktop-entry/latest/recognized-keys.html),
[Hyprland shortcuts](https://wiki.hypr.land/configuring/core/binds/globals/),
[GlobalShortcut](https://quickshell.org/docs/v0.3.2/types/Quickshell.Hyprland/GlobalShortcut/),
[keyboard focus](https://quickshell.org/docs/v0.3.2/types/Quickshell.Wayland/WlrKeyboardFocus/),
[IconImage](https://quickshell.org/docs/v0.3.2/types/Quickshell.Widgets/IconImage/),
[FZF v0.75.0 scoring](https://github.com/junegunn/fzf/blob/v0.75.0/src/algo/algo.go).
