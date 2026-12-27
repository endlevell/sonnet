# Architecture

Island v1. The daemon owns every domain decision. The only visual component is the compact
island. Its views include the launcher, clipboard history, wallpaper picker, Control Center, power menu,
and incoming notification banners.

```mermaid
flowchart LR
    CLI[sonnet CLI] <-->|versioned JSON lines| IPC[IpcServer / Connection]
    QML[QuickShell Daemon singleton] <-->|same Unix socket| IPC
    IPC --> Router
    Router --> Builtins[Daemon / Island / Theme / Launcher / Wallpaper handlers]
    Router --> Lua[Lua handlers]
    Builtins --> Core[Island / Theme / Launcher / Wallpaper services]
    Lua --> Core
    Watch[WalWatcher: inotify] --> Core
    Sources[Clock / Battery / Weather services] --> Core
    Core --> Bus[typed EventBus]
    Bus --> IPC
    Bus --> Runtime[LuaRuntime callbacks]
    QML --> Theme[Theme singleton]
```

The compact island click and Super+T both send `control.toggle`. The expanded
island opens on Control Center and handles page navigation locally in QML.
The left page renders the daemon clock and forecast, plus a local date
browser. Its focus timer uses a single monotonic deadline in the daemon.
Closing the dashboard unloads the visual countdown but keeps that deadline.
The right page uses QuickShell's existing MPRIS service. It reads the playback
position on player events and animates the visible progress from that sample.
The idle island uses the same media pane in a compact artwork-and-controls
layout while an MPRIS player is playing. This is a renderer-only state within
the daemon's collapsed mode. Other island panes keep priority. Both layouts
unload when their exit animations finish.

The expanded island fits the compact Media player and its bottom actions.
Opening Lyrics restores the shared expanded height and shows lyrics
above the player. The view follows the existing
playback position and opens a short-lived IPC connection so lyric lookups
cannot delay the shell's regular commands.
Queue shares the Media detail viewport. Its separate IPC connection
reads the selected player's optional TrackList and forwards track
selection through MPRIS.
Visualizer uses a dedicated IPC stream and a bounded, in-memory spectrum
analysis of the default output monitor. Closing the connection releases
capture. The shell receives only frequency levels.

The Island settings toggle gates workspace feedback before it queries
Hyprland. Turning it off also dismisses any active workspace indicator.

## Ownership and lifecycle

`sonnet-proto` contains versioned wire objects and serde definitions only. No daemon, transport,
filesystem or rendering logic is shared through it.

`Daemon` is the composition root. It constructs and injects services, handlers, a router,
connection accounting, Lua runtime, and watcher. Its reactor accepts clients, dispatches Lua
events, reaps client tasks and waits for shutdown. Both binaries run this library on Tokio
`current_thread` plus `LocalSet`. Application tasks use `Rc` and no worker pool.
`main.rs` only builds and runs the root object (or dispatches the CLI application).

`IpcServer` retains an exclusive nonblocking flock on `sonnet.lock`, checks for an existing
listener before removing a stale socket, refuses non-sockets and symlink lock files, and owns
socket cleanup. Cleanup checks the inode so it cannot remove a replacement socket. The retained
regular lock file is never unlinked, which avoids creating two independently lockable inodes.
After services start, the server writes its pid to that file to announce readiness to QML.
The only Unix socket is `sonnet.sock`.

`Connection` owns one read half, one write half, a subscription filter and an RAII accounting
lease. Its generic I/O halves allow the same loop to run on Tokio duplex streams in tests;
production uses UnixStream's owned halves without an extra split mutex. Every connection has
bounded input, a write deadline and bounded events. A slow consumer disconnects and must
resubscribe for a fresh snapshot. At most 64 clients and 64 registered targets are allowed.

`Router` stores `Rc<dyn Handler>`, releasing the registry borrow before invoking any handler.
This allows a running Lua method to register another target safely. Lua cannot replace built-ins
or silently overwrite existing registrations. Handler objects own their injected dependencies;
weak router references avoid Lua/router ownership cycles.

`IslandService` owns the presentation enum and the typed `GlanceState` snapshot. It publishes
only real changes, and owns toggle policy so QML forwards an intent rather than choosing the
next domain state. `GlanceState` carries display-ready clock, battery and weather records.
Subscribe includes this snapshot atomically; later changes arrive as `island.glance`.
`ThemeService` owns the last valid semantic palette and depends on `ThemeSource`. `WalSource`
loads at most 64 KiB and validates RGB colors before deriving roles. Surface elevations are
limited when a palette has little contrast headroom. `fg` and `fgDim` achieve at least 4.5:1,
and `fgFaint` and `accent` at least 3:1, on the base and every surface role. The decorative
border is not a text color. Semantic equality suppresses redundant palette broadcasts.

`EventBus` broadcasts typed `Rc<DomainEvent>` objects to a bounded ring of 64 entries.
Conversion to protocol events happens at the transport boundary. There is no heartbeat or background polling. The clock's minute boundary is a scheduled
state change, rather than a second-by-second refresh. Other tasks sleep until real activity.

`WalWatcher` implements the `Service` lifecycle. It owns a nonblocking inotify descriptor
registered with the Tokio reactor. Native events arm a trailing 100 ms debounce; activity
extends the quiet period. It watches the containing directory, so atomic renames work. If
parents do not exist or are removed, it watches the closest existing ancestor and recovers
on directory events. Watch registration precedes a reload so startup cannot miss a change.
Invalid writes preserve the previous palette and produce a diagnostic.

`LuaRuntime` owns one sandbox, event listeners, instruction budget and task registry.
`ScriptRunner` executes bounded source received through IPC or the fixed startup file.
Reload cancels owned timers and children, removes Lua handlers/listeners and replaces the
sandbox before running init.lua. A failed init leaves the fresh sandbox available and returns
its error; script side effects are not transactional. No runtime locks or mutable globals
are used by application code. Details and limits are in [LUA_API.md](LUA_API.md).

`sonnet.exec` starts argv directly and is governed by the shared settings store. Existing
configurations leave enforcement disabled for compatibility. When `lua.execRequireAllowlist`
is enabled, only explicitly listed executable names or paths can start. Denials and lifecycle
events are written to the daemon log with the executable and process id, while arguments are
omitted because they may contain secrets.

## QML boundary

`core/Daemon.qml` is transport only: request framing, connection/subscription setup, snapshot
storage and event dispatch. It has no palette derivation or island rules. `Theme.qml` binds
semantic color roles to the daemon snapshot. `Tokens.qml` holds the grid, radii, type,
and island dimensions. `Motion.qml` holds spring defaults and content timing. The compact
profile is 168 × 28, with SF Pro Display at 13/11/10 px. Only Regular,
Medium and Semibold are used through system font resolution; the repository does not ship fonts.
QML `services/` remains empty; native data services belong to the daemon. `ui/` contains
DynamicIsland, ControlCenter, CloudIcon, BatteryIcon and AssetIcon, with typed presentation
properties and user-intent signals. AssetIcon reads the supplied monochrome SVGs from the
repository's sibling `assets/` directory through FileView, overrides their fill with a Theme
role, and gives the encoded SVG to Qt's native Image renderer at the fixed icon size. This
keeps the source assets unchanged and needs Qt SVG image support, with no tint shader or
layer cache. Reads occur on icon selection changes; recoloring occurs on palette changes. BatteryIcon
loads one supplied SVG for the nearest charge level, external power, or an unavailable
reading. The daemon reports charging and external power as separate states.

The shell has one PanelWindow, namespace `sonnet-island`, zero exclusive zone, and on-demand
keyboard focus. It appears only with a connected daemon, ready palette and non-hidden island
state. Each mode defines its own width token, and the widest sets the window capacity.
Window bounds stay fixed at the largest mode size; the pill resizes within them and its
rounded native input mask passes through all unused space. The visible top gap is 4 px,
accounting for both the panel margin and the island padding inside the window.
Separate native spring behaviors drive width, height, and radius, carrying velocity on retarget.
The preallocated window has transparent space for spring overshoot. A settled retraction
gives content a brief head start. The pane loaders use independent fade, scale, and blur
tracks and unload hidden content. The fixed-size content plane uses a round mask and
the active pane uses a small blur kernel only during animation. There are no frame
callbacks or retained effect layers in the idle shell. The daemon validates and persists
spring overrides and publishes only changes. See [MOTION.md](MOTION.md).
Launcher mode morphs the same silhouette to its own 320 px width; the status header crossfades to
the search surface. Its height fits the visible
result count (92/128/164 px for one/two/three rows, with a one-row empty state). The
height spring tracks target changes without snapping when a query retargets it.
Progress/errors add 20 px only when present. The spring's visible extent is bounded by the
minimum content height and fixed native capacity. Its content unloads on closing.
App rows are 36 px with 24 px icon tiles. The view reconciles the bounded result slice by
desktop ID so selection alone preserves the row items. A single spring-driven selection
surface carries the accent behind them. Retained rows use native spring displacement,
new rows fade and lift slightly, and removed rows fade in place. The view owns press
feedback and forwards activation intent after a short one-shot delay. The shared Motion
singleton binds the settings to daemon IPC overrides. A compact status line appears only
for launch progress or an error.
The fixed PanelWindow bounds every mode at 680 × 428 including padding and spring room. A native GlobalShortcut
registers `sonnet:launcher` for the compositor's Super+S binding. Launcher mode requests
exclusive keyboard focus; Escape/Super+S dismiss it, and normal
mode restores the existing on-demand behavior. The daemon's `LauncherService` owns search,
selection and launch state. `AppCatalog` reads bounded XDG metadata only on opening and
ranks queries in process with FZF V2 scoring, reusing matcher buffers across fields.
Activation passes a known catalog desktop-file path to the installed `gio launch` tool,
with direct argv, one pending handoff and a deadline. The renderer uses that pending state
to morph into a temporary indeterminate progress pill. No Exec parsing occurs in QML or Rust.
A daemon-issued launcher session marker resets the input and focus on each opening without
overwriting text during in-session updates. Result selection is exposed through accessibility
state and Qt 6.8+ announcements. Text selection uses the contrast-guarded foreground role.
Details and references are in [LAUNCHER.md](LAUNCHER.md).

Control-center mode uses the same window and spring silhouette. A lazy QML pane renders
the daemon snapshot and sends setting and dismissal intents. The daemon's
`ControlCenter` owns state, serializes actions, and delegates bounded desktop calls to
`DesktopControls`. The network tile uses the preferred kernel default route and the
interface transport, with NetworkManager supplying device and Wi-Fi details.
The radio detail pane uses the same snapshot and serialized task. It reads
NetworkManager access points or BlueZ devices only while open, and shares
the island transitions and radio toggles. Closing the pane releases its data.
Provider reads run concurrently on the existing single-thread runtime
when the panel opens or a user action completes. The native `sonnet:control-center`
shortcut toggles the mode. See [Control center](CONTROL_CENTER.md).
The GameMode provider queries and registers Sonnet's PID directly on the session
bus. Feral GameMode expires that request when the process exits.
The audio mixer loads as a Control Center detail pane. The daemon reads bounded
playback and output snapshots and applies validated changes with `pactl`.
While the pane is open, QuickShell subscribes to audio change events and
coalesces them into snapshot requests. Closing it stops the subscription.
One animated progress value drives the crossfade and travel of both panes.
The mixer stays mounted through the return transition and releases its audio
subscription as soon as it closes.

The daemon receives standard desktop notifications on the session D-Bus. A bounded
channel forwards requests from zbus to reactor-owned state. The service retains up to
50 recent notifications in memory and sleeps until the next expiry. Expiring a
notification sends the D-Bus close signal while retaining the card for
Control Center. Transient notifications are removed at expiry.
Banners use the island loader by default, with open menus taking priority.
The standalone presentation mounts a temporary layer-shell window and
shares the notification record and dismiss action.
QuickShell starts a short-lived PipeWire player for a displayed banner or a
wallpaper selection step. Playback uses local assets and needs no idle player.
Control Center renders cards for the two most recent notifications and owns the Focus toggle
over the same service. QuickShell reconciles the visible rows by notification ID so it can
animate arrivals, removals, and changes in position independently of provider updates.
The History button loads a grouped view inside Control Center. The daemon groups
by desktop entry when supplied and by app name otherwise, with the most recently
active group first. Transient alerts stay out of History. The view requests a
snapshot when opened and after notification changes, and unloads when closed.
Dismissal removes individual entries and Clear all removes the current session's
history. History ends when the daemon exits.
Active notifications can expose app-defined actions. Sonnet emits the standard
D-Bus action signal and retires non-resident actions after the first invocation.
Client timeouts still apply. For actionable notifications that use the server's
default timeout, the banner fades on schedule and the actions remain available
until used, dismissed, or withdrawn. Lua can send plain-text local notifications.
At Hyprland startup, the session helper can inherit the compositor's D-Bus
address. It releases a matching Mako owner only after Sonnet queues for the
name, using a stable process handle and checking the owner's Wayland socket.

The desktop pane reads workspaces, MPRIS players, and status notifier items
through QuickShell's native models. It is loaded on demand. Super+K opens the
standalone tray mode using the island's normal shape and content transitions.
The tray shows registered StatusNotifierItems as a horizontal carousel of
icons, names, and app descriptions. The island fits up to four visible apps,
with the remaining items available by scrolling. Both tray views render app-exported
DBusMenu entries in a shared themed pane. It forwards actions to QuickShell,
preserves menu states and submenus, and releases menu handles on close.
When a monitor's active workspace changes, the idle island briefly shows a group of up to three
workspaces from that monitor. The active workspace gets a pill. The workspace
change event and the on-demand compositor query use IDs across monitors with
identical workspace names.
The markers reuse the island's pane transition and unload after a one-shot
timer. Open tools and notifications take precedence. The OSD receives
volume and mute changes from QuickShell's PipeWire sink, backlight changes
from the daemon's shared kernel hardware listener, and Caps Lock state from
Hyprland on key release, when XKB has settled the lock state. Rapid toggles
update the visible pill and extend its display time. A one-shot timer retracts and
unloads the input-transparent OSD. The pill uses the island's surface and
spring parameters.

Power-menu mode uses the same window and lazy content loader. The daemon's `PowerMenu`
owns pending confirmations and runs one typed native action at a time. The island's
transition revision invalidates a prompt as soon as its menu closes. It also prevents
late command completion from closing a newer island view. QML renders the snapshot
from `power.changed` and sends selection, confirmation, or cancellation intents.
The action tiles fade and scale into the confirmation, with separate motion for the
title and buttons. Cancel receives focus first, and Confirm waits for the entrance to settle.
See [Power menu](POWER_MENU.md).

Wallpaper mode uses its own 640 px width and the same springs, with a 112 px body (100 px when
empty). Clicking the centered thumbnail or pressing Enter applies. An error can add 24 px.
`WallpaperCatalog` scans the
fixed pictures directory only on opening, with bounded
depth/count, canonical containment and percent-encoded image URLs. `WallpaperService` owns
the existing IPC filename filter, selection, circular movement, an unwrapped animation coordinate and session identity. It
publishes at most five preview records per change. `WallpaperHandler` accepts selection
intents for the open picker. The service serializes the external helper and retains the
latest pending path, which it revalidates before applying. A previous completion cannot
close a newer picker session.

`WallpaperApplier` directly invokes the Hyprland awww and pywal helper with a validated
catalog path. A deadline and owned process group bound its lifetime. After success, it checks
the generated palette's wallpaper identity, validates the exact bytes, atomically publishes
them to Sonnet's pywal source and reloads `ThemeService`. The watcher suppresses any duplicate
palette event. Partial-success errors remain explicit. This adapter depends on the installed
custom helper. On this host it also publishes the palette through GTK, Qt, and local
app theme interfaces on confirmation. Toolkit notifications and app file watchers
handle repainting. The adapter runs only on an applied wallpaper.

`WallpaperPicker.qml` renders that snapshot and forwards keyboard, wheel, click and drag
intent. It uses at most five asynchronously decoded, fixed-size image previews inside native
`ClippingRectangle`s. Overlapping carousel slots retain their loaded thumbnails through a
selection change. Selection and hover drive one input-transparent preview overlay per display.
Once the preview on the island's display is mapped, the island moves above it in Hyprland's
overlay layer while keeping its surface size and position. Each renderer retains the last
decoded image while the next loads and crossfades the images. Closing the picker fades
out its preview, exposing the native awww transition after a confirmed pick. Ordering,
wrapping and applying remain daemon-owned.
Hidden content unloads; no scan watcher, autoplay or idle timer is added.
The `sonnet:wallpaper` shortcut requests exclusive keyboard focus while open. The daemon
collapses the picker and broadcasts `island.wallpaper-picked` when it accepts a pick.
QML creates a temporary overlay on the island's output. The overlay's input mask follows
the animated silhouette; the ordinary panel keeps its native size and position. A single
Qt Quick Timeline playhead drives the silhouette, travel, stroke, and ripples. The geometry
continues through repeat picks during a fall and retargets from the current pose after impact.
The overlay and island share the live palette, including during the checkmark.
Provider completion updates the wallpaper snapshot independently.
See [WALLPAPER.md](WALLPAPER.md) for the external pipeline and verified native APIs.

Hidden windows and `SONNET_REDUCED_MOTION=1` disable spatial animation. `SONNET_TRACE=1`
enables transport diagnostics and logs the actual Theme.qml accent binding.

Reconnection is filesystem-driven: Qt's FolderListModel notices initial lock-file creation,
and FileView watches readiness writes on the retained lock file. Closing an established
stream triggers one immediate attempt; failed attempts wait for a filesystem announcement.
There is no retry timer. Native filesystem monitoring must be enabled in Qt.
Actual reconnect behavior remains a host acceptance check in this sandbox.

QuickShell APIs were checked against the official 0.3.2 references:
[Socket](https://quickshell.org/docs/v0.3.2/types/Quickshell.Io/Socket/),
[DataStream](https://quickshell.org/docs/v0.3.2/types/Quickshell.Io/DataStream/),
[SplitParser](https://quickshell.org/docs/v0.3.2/types/Quickshell.Io/SplitParser/),
[DataStreamParser](https://quickshell.org/docs/v0.3.2/types/Quickshell.Io/DataStreamParser/),
[FileView](https://quickshell.org/docs/v0.3.2/types/Quickshell.Io/FileView/),
[PanelWindow](https://quickshell.org/docs/v0.3.2/types/Quickshell/PanelWindow/),
[QsWindow](https://quickshell.org/docs/v0.3.2/types/Quickshell/QsWindow/),
[WlrLayershell](https://quickshell.org/docs/v0.3.2/types/Quickshell.Wayland/WlrLayershell/),
and [Quickshell](https://quickshell.org/docs/v0.3.2/types/Quickshell/Quickshell/).
[FolderListModel](https://doc.qt.io/qt-6/qml-qt-labs-folderlistmodel-folderlistmodel.html)
is a Qt module; its labs API is not guaranteed stable across Qt releases. The local harness
loads these singleton types with the installed QuickShell/Qt. The MCP heuristic validator
reported no errors, but misidentified custom properties, inherited signals and attached
properties as warnings; the official references and real QML parser were used for those.

## Dependency decisions

Every direct external crate has default features disabled. Cargo.lock pins the verified graph.

| Crate | Reason |
|---|---|
| serde | Shared requests/responses and typed domain serialization |
| serde_json | JSON wire values and pywal palette decoding |
| thiserror | Typed library errors without a general-purpose error framework |
| tokio | One reactor for Unix IPC, inotify readiness, signals, explicit timers and child exits |
| mlua | Requested vendored Lua 5.4, panic containment and memory/instruction hooks |
| zbus | Native session D-Bus notification service using the existing Tokio reactor with default features disabled |
| libc | Small native inotify/flock/uid boundary; avoids a watcher crate or watcher thread |

The CLI has no argument-parsing framework. The daemon uses native inotify for palette changes. The small,
fixed CLI grammar is owned by command objects. Bash, Zsh and Fish use the same
candidate resolver and discover connected targets through `daemon.list`.
The CLI can stream daemon snapshots and events for inspection. Requests on
each socket stay ordered while event pushes can pass a deferred request.
JSON/Lua conversion is
bounded and rejects cycles. `panic=unwind` preserves mlua's Rust panic containment; aborting
would bypass that boundary. LTO, one codegen unit and stripping remain enabled. Profile
selection is based on the measured comparison in [PERF.md](PERF.md).

## Island data services

All three implement the existing `Service` lifecycle and are injected into the composition root.
They add no Rust dependencies. Source failures leave the island usable with unavailable data.

- `ClockService` formats local time/date through libc. One absolute CLOCK_REALTIME timerfd
  is armed for the next minute, with cancellation on realtime clock changes. This also
  handles resume without monotonic-clock drift. No per-second ticker is used.
- `BatteryService` reads the first system battery from `/sys/class/power_supply`, excluding
  device batteries. It subscribes to NETLINK_KOBJECT_UEVENT group 1, accepts only kernel
  sender port 0 and power_supply messages, and resynchronizes after receive overflow.
  Invalid or missing capacity stays unavailable, rather than becoming zero percent.
- `WeatherService` resolves Tangerang once with Open-Meteo geocoding and fetches current
  temperature/WMO conditions in Celsius. HTTPS uses the installed curl executable with its
  user configuration disabled, bounded output, connection/total timeouts, and kill-on-drop.
  A transient child is cheaper here than adding a permanent HTTP/TLS crate graph. Fetches
  occur at startup and on expansion after cache expiry (10 min success, 30 s failure).
  The task waits for typed island events; no periodic weather timer or worker process runs.
  There is no location selector or configurable provider in this slice.

Native references: [Linux power-supply class](https://docs.kernel.org/power/power_supply_class.html),
[timerfd](https://man7.org/linux/man-pages/man2/timerfd_create.2.html),
[netlink](https://man7.org/linux/man-pages/man7/netlink.7.html),
[Open-Meteo forecast](https://open-meteo.com/en/docs) and
[geocoding](https://open-meteo.com/en/docs/geocoding-api),
[Qt SpringAnimation](https://doc.qt.io/qt-6/qml-qtquick-springanimation.html),
[Image](https://doc.qt.io/qt-6/qml-qtquick-image.html), and
[Region](https://quickshell.org/docs/v0.3.2/types/Quickshell/Region/).
The normal per-minute clock update is an expected wakeup; no zero-wakeup claim spans a clock
boundary. Real Wayland input masking/focus, live battery events and HTTP still need the host
acceptance checks described in PERF.md.

## Lock screen

The daemon routes confirmed power-menu locks and IPC lock and preview
requests through the event bus. Super+L invokes the same locker directly
through Hyprland’s global shortcut. The
[shell lock module](../shell/ui/lock) owns its renderer states and the
Wayland and PAM boundaries. It acquires an opaque session surface on
each output before starting the visual transition. A shared logical
timeline drives the scenes, which reuse the island surface and compact
header. The glass clock keeps a lightly blurred wallpaper texture separate
from the displayed backdrop blur and caches the shaded glyphs. At the
minute boundary, only changed glyphs crossfade. The password indicator
animates a row of fixed dot slots from the local input count. QuickShell holds
authentication locally and consumes a PAM success grant only after the return
frame. A separate layer-shell preview runs the visuals without opening a PAM
context or session lock. Only the test preview schedules a rotating backdrop.
[Setup and tuning](LOCK_SCREEN.md)

## Screenshot tools

`CaptureService` owns capture requests and serializes file writes. Its
Hyprland backend returns window geometry and stable foreign-toplevel IDs after filtering against
the active and special workspace on each monitor. QuickShell owns pointer
selection and shutter feedback. Direct area capture waits for the selection
overlay to close and keeps the current island mode. Area and fullscreen
captures made from the chooser also wait for a compact island frame.
The backend checks that capture overlays have cleared and uses grim's native
window export for Window mode. The resulting file is committed atomically and copied through
Wayland without putting PNG bytes on Sonnet IPC. [Screenshot tools](SCREENSHOTS.md)

## Clipboard history

In the managed Hyprland session the daemon owns separate text and image
`wl-paste --watch` children, including images offered alongside text. The
children stop when clipboard history is disabled. The capture helper checks
Wayland sensitivity markers, item size, and the optional text filter before
passing data to cliphist, which enforces the entry count on writes.
`ClipboardService` reads that store on demand and restores entries to the
Wayland clipboard using their original bytes. Listing, decoding, and restoring
use bounded subprocess calls. The handler sends clipboard data only in direct
IPC replies. Visible image rows request individual previews as needed.
The daemon bounds their combined size and keeps them in owner-only runtime
files. It releases previews when their rows recycle or the island closes.
Qt’s ListView owns scrolling, selection movement, and row reuse.

The wallpaper apply pipeline reloads Hyprland configuration without reloading
outputs. QuickShell owns the wallpaper preview fade and the pick gesture.
Each confirmed navigation step plays the navigation click through PipeWire.
Its PCM clip includes silence around the transient so isolated playback has
time to start and drain.

## Settings

Super+C opens a lazy-loaded QuickShell panel on the focused output. Section metadata
and values come from the daemon. Reusable rows, switches, sliders, selectors, and
font fields render that schema. The QML Settings singleton exposes live values to
Tokens, Theme, and Motion. The sidebar uses one spring-driven selection highlight.
QuickShell keeps the window fixed while state transitions animate the panel's
opacity, scale, and offset. Reopening can interrupt the close transition. Page
transitions retain the outgoing page while it fades and slides away. Reduced
motion uses fades. The panel and its focus handlers are destroyed after closing.

The Island display picker maps connected outputs using QuickShell's logical
screen geometry. It saves the selected output name through the settings daemon.
The shell creates one island surface on that output. When the saved output
disconnects, the island uses the first connected display and returns when the
saved output reconnects. The reservation follows the island surface.

The Island page's Respect zone toggle uses the panel's explicit Wayland exclusive
zone. It defaults to off. Enabling it reserves the collapsed pill and top gap
without changing workspace geometry as the island expands.

The daemon validates flat typed keys in `settings.json`, broadcasts changed values
immediately, and debounces atomic writes. It watches the containing directory with
inotify, including atomic editor replacements. A valid hand edit wins over a pending
write. Unknown keys survive subsequent writes, and invalid JSON leaves the previous
settings active. Clock seconds are opt-in and use a second-aligned deadline only
when selected. The default clock remains minute-aligned.

Hyprland options are generated from allowlisted, validated values. The daemon
validates live Lua updates with `hyprctl configerrors` before saving new overrides.
Removing an override reloads native Lua configuration so it restores the value
from the handwritten config. Failed applications restore the last working generated
file and report the compositor error to the panel.

## Recorder island

The recorder has its own top-centered `sonnet-recorder` overlay layer with no
keyboard interactivity or reserved space. `IslandGeometry` publishes the main
island frame to the lock and recorder modules. Both islands use `IslandSurface`
for the pywal background. The recorder masks pointer input to its visible card
and unloads the layer completely after it retracts.

The recorder handler probes GPU Screen Recorder and validates preferences in the
daemon. It builds an argument vector and reserves a private, unique destination.
The QuickShell controller owns the directly launched capture process. It tracks
visibility separately from recording, reads the daemon's monotonic clock only
while the timer is visible or at pause and resume, and reports exit details back
to the daemon. Tagged recorder processes left by a previous renderer are
interrupted on startup. On KMS, the daemon retains a pidfd for the helper once
GPU Screen Recorder reports that it connected, so the helper can also be cleaned
up after a renderer crash.

The recorder opens with a short drop from the main island's lower edge, then
expands around its top center using the Dynamic Island's width, height, and
radius springs. Dismissal fades the controls during the spring back into the drop, then
reverses the path at a faster rate. The drop and wallpaper confirmation share their
stretch-and-squash track. The layer size stays fixed, and the shared content
fade and rounded mask run during spring transitions.
See [Recorder island](RECORDER.md) for commands and motion defaults.

### Screen-sharing picker

The portal wrapper runs the Sonnet CLI as a child of XDPH. The CLI keeps
one connection open while the daemon owns the active prompt, parses the
portal's window list, enriches names and icons from the launcher catalog,
and validates the user's choice. The connection lifetime controls dismissal.
A renderer acknowledgment separates the fallback deadline from the user's
decision time.

QuickShell mounts the picker through the shared island pane. Its silhouette
uses the same springs as clipboard, wallpaper, and Control Center. Toplevel
addresses map portal entries to Wayland
handles for still screenshots. Delegates downsample screenshots and retain
the result for the lifetime of a prompt. Closed prompts release the images.

### Workspace overview

The overview is capped at 1,380 logical pixels and 72% of the output width.
Window titles use the same pywal tooltip style as Settings.
The overview uses the ordinary island width, height, and radius behaviors,
the shared content pane, and the existing input mask. The native island
surface has room for the overview grid. On open, Sonnet uses the focused
display and keeps that output through retraction.

QuickShell listens to Hyprland events only while the overview pane is open.
The daemon batches the monitor, workspace, and window geometry queries and
uses the launcher catalog for app icons. The first configured number of
regular workspaces on that monitor is always shown. Occupied workspaces
beyond that count are included. The pane uses static toplevel frames and
releases their textures on close. Downscaled PNGs in the private runtime
directory supply initial previews on the next open. They are pruned when
the corresponding windows close and removed on daemon shutdown.

### Saved connections

Control Center reads NetworkManager profiles by UUID and BlueZ pairings by
device address. Daemon snapshots include available networks and Bluetooth
devices as well as saved connections that may be out of range. The panels
request discovery and mutations through the existing `control.radio` target.
Commands run on demand with deadlines and output limits. Sonnet holds no
separate store of profiles, Bluetooth pairings, or passwords.

### Battery and power

The Battery & Power detail pane loads when the user selects the Control Center
battery badge. It uses the existing hardware monitor and the island glance
snapshot for charge, health, cycles and estimated time. Linux power supply
readings keep energy and charge units separate. Estimates follow hardware
events and do not introduce a timer. Control Center reads the available and
active profiles with the bounded `powerprofilesctl list` command, validates
selection against the provider's list, and refreshes confirmed state after
each change. The power menu retains its confirmation flow.

### Installed Hyprland desktop

The setup helper stages a native Lua profile and verifies it with Hyprland
before deployment. The profile starts the existing session helper in the
normal Hyprland login and selects Sonnet's XDPH picker. A user-owned restore
record contains the exact previous files or symlinks. System Health invokes
the session helper on demand and presents a fixed set of status messages and
recovery steps, without exposing the underlying command output.

Setup seeds the desktop's app palettes from the current pywal cache, then
the wallpaper helper publishes updates to the matching app configs. Kitty
keeps its appearance settings and generated colors in separate includes.
Palette updates reload Kitty windows belonging to the current compositor.

The Keybinds page reads the compositor's active binding list on demand.
Shortcut edits share the generated Hyprland settings file and are checked
after reload. A failed reload restores the previous file and settings.

### Desktop widgets

Widget Editor uses the island's existing shape and content transitions. The
scrollable library scales the actual widget components at their default
desktop size. Desktop cards and drag previews render the same components at
their saved dimensions. Weather, Calendar, System Monitor, Memory, Music
Player, and Visualizer use Sonnet's display and body fonts over the island's
pywal background. Each combines its own wallpaper swatch with responsive
layouts and Material 3 Expressive-inspired shapes. Weather changes, calendar
rollovers, system readings, and media state drive short animations using the
shared motion settings. The widget visualizer draws centered bars from the
existing shared spectrum. Reduced motion removes the travel and shape changes.
The transparent clock renders its digits at the card's actual
dimensions to keep them sharp. A Bottom-layer surface per used output keeps
the cards behind applications in both modes. In edit mode, the canvas takes
pointer input at exposed widget bounds and requests keyboard focus on demand.
A pointer-transparent drag surface renders the lifted widget above the
library. A masked Overlay surface keeps the toolbar accessible and stays
mounted until its retract finishes.

The daemon validates placements and persists them through the settings store.
The widget follows the pointer during a drag. A short release animation
settles the preview into the snapped bounds, then hands off to the saved widget.
The clock and weather reuse the island snapshot. System load and memory sample
only when entering the editor or when a displayed reading needs the next
clock-minute update. The desktop visualizers share one spectrum connection
while media is playing.

The transparent Lyrics widget shares the media page's view and playback timing.
Choose Karaoke, Spotlight, or Cascade under Settings → Desktop → Widgets.
Karaoke alternates wallpaper colors word by word. Spotlight emphasizes the
active line with an accent marker and a short underline on the current word.
Cascade indents alternate lines and softens the word lift. The three styles use
Nunito Black, the shared karaoke wipe, and softly faded edge lines. The widget
shelf, drag preview, and desktop copies share a single lookup and playback
position.
The font is distributed with its SIL Open Font License under
`shell/ui/widgets/fonts/`.

The Desktop Visualizer uses a click-through Background layer with an empty
input region and ignores reserved screen space. The generated Hyprland rule
places it above the wallpaper. Its fixed surface follows the island's monitor
by default and supports an explicit output selection. It hides when a
fullscreen window covers that output. A single spectrum
subscription serves the desktop visualizer, widget previews, and the media
page. A paused or silent visualizer stops updating its scene graph. The audio
monitor remains subscribed during silence so system audio can wake it.

### App dock

The dock has its own masked Top-layer window on the island's configured
output, with a 760 × 460 logical-pixel footprint for the bottom edge and
a transposed footprint for the sides. The footprint is capped by the output.
`IslandBehavior`, `IslandRetraction`, and `IslandPane` also drive the
dynamic island. The dock uses those types for the same springs, delayed
settled retract, and lazy content choreography. Only the inner shape
changes size during an expand or retract.

The daemon's dock target uses the launcher's XDG catalog, fuzzy matcher, and
GIO activation. Hyprland events trigger debounced client snapshots for
running apps and most-recent focus. Pinned desktop entry IDs are kept in
order in the shared settings store. A drag retains the source delegate
and moves a separate icon proxy. The layout layer opens an insertion gap,
and the drop updates the shared pinned order. Stable app IDs keep the same tile
alive while its position springs to the new slot. The pointer handler commits
either a drop or a click on release, so reordering leaves the workspace and
app grid in place. A click launches or focuses the app immediately and lifts
a temporary icon proxy above the clipped row. Reduced motion skips the hop.
The daemon keeps mixed
running and pinned placement for the session, and only pin order persists.
The renderer unloads the dock
surface when disabled or locked, and unloads the app grid after retract.
Optional auto-hide uses the same shape springs and a one-shot pointer-exit delay. Dragging an app out clears
its pin if present and saves its ID in `dock.hidden`. This keeps the app
out of the running row across restarts. Pinning it again clears the saved
removal.

## First-run onboarding

The settings store atomically claims a missing settings file before QML
can open the intro. Existing files gain a completed marker while preserving
other keys. The onboarding renderer mounts one fixed Overlay surface per
output and releases them on dismissal. A shared stage progress drives the
character's flight and a single signed-distance reveal on the island's
output. The real island stays mapped for geometry. The shader is prepared
behind the blackout during landing, and the landed silhouette fades over
the real island as the reveal begins. The setup controls write through Settings, and the
shortcut sheet queries the same live Hyprland bindings as the Keybinds page.
See [onboarding and motion tuning](ONBOARDING.md).
