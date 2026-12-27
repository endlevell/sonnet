# Sonnet protocol v1

Transport: `$XDG_RUNTIME_DIR/sonnet.sock`, Unix stream, UTF-8 JSON, one object per newline.
The runtime directory must be owned by the current user and private (0700); socket mode is 0600.
A retained advisory lock prevents two daemons from removing each other's socket.
The regular `sonnet.lock` file is written after startup so QML can reconnect on a native
filesystem event without a retry timer. It is retained on shutdown to preserve lock identity.
Each frame is at most 65,536 bytes including newline. Oversize frames and lagging subscribers
are disconnected. Writers have a five-second deadline. No heartbeat or polling is used.

Request: `{"version":1,"id":1,"target":"island","fn":"set","args":["control-center"]}`.
IDs are unsigned 64-bit integers. Args is an array; positional CLI values are parsed as JSON
when possible, otherwise strings. Versions other than 1 receive `unsupported_version`.
Response: `{"version":1,"id":1,"result":"control-center"}` or
`{"version":1,"id":1,"error":{"code":"invalid_args","message":"..."}}`.
A successful null is `"result":null`. Malformed JSON receives id 0 and `invalid_request`.
Other codes include `unknown_target`, `unknown_function`, `lua_error`, `internal` and
`response_too_large`. An oversized reply gets a correlated error and the
connection stays open. Oversized pushes still require reconnection.

Event: `{"version":1,"event":"island.changed","data":"control-center"}`.
Subscribe with `daemon.subscribe`, args `[{"events":["*"],"client":"qml"}]`.
`client` is optional; `qml` marks the connection for status reporting. Subscriptions replace
previous filters; an empty list unsubscribes. A successful subscription returns an atomic
`{"island":"collapsed","theme":{...},"glance":{...},"motion":{}}` snapshot before any queued events. Filters are
exact event names or `*`. There is no replay; reconnect and subscribe to resynchronize.
Queues hold 64 events. At most 64 clients connect concurrently. A connection
processes calls in order and continues delivering subscription events while a
deferred action runs. Clients should dispatch responses by ID and pushes by
event name.

`sonnet --json subscribe [event ...]` prints the initial snapshot as
`{"snapshot":{...}}`, then the original event objects as individual lines.
Omitting filters requests all events. Ctrl+C ends the stream. The CLI exits
with an error on disconnect so a caller can reconnect and receive a fresh
snapshot.

| Target | Functions | Arguments/result |
|---|---|---|
| daemon | status | [] → version, clients, qml_clients |
| daemon | list | [] → target names, origin, function names |
| daemon | subscribe | [options] → snapshot; handled per connection |
| daemon | run | [source, name, script_args] → Lua return value |
| daemon | reload | [] → rerun config/init.lua in a fresh runtime |
| island | get, set, toggle, glance, wallpaper-success, widgets, widget-stats, tray | `widgets` toggles Widget Editor. `widget-stats` returns system load and memory. `tray` toggles the system tray. `set` accepts any registered island state. |
| theme | get, reload | [] → semantic palette and `wallpaperSwatches` from pywal |
| capture | toggle, windows, save | [], [request ID], [source object, request ID] → null |
| lock | start, preview, preview-test | [] → `{"requested":true}` after dispatch to a connected renderer |
| motion | get, set, reset | [], [override object], [] → active motion overrides |
| launcher | get, toggle, search, move, launch | [], [], [query], [-1\|1], [id?] → launcher snapshot |
| notification | get, dismiss | [], [notification_id] → current banner or null |
| control | get, toggle, refresh, set, dismiss | [], [], [], [key,value], [notification_id] → control snapshot |
| control | brightness-step | [nonzero signed percentage step from -100 to 100] → confirmed internal panel percentage |
| power | get, toggle, select, confirm, cancel | [], [], [action], [action], [] → power snapshot |
| wallpaper | get, toggle, move, search, select, apply | [], [], [-1\|1], [query], [offset], [] → wallpaper snapshot |
| clipboard | toggle, list, preview, release-preview, copy | See [Clipboard history](#clipboard-history) |
| settings | get, schema, set, reset, hyprland, toggle | See [Settings](#settings) |
| recorder | toggle, show, hide, start, stop, pause, resume, settings, preview, capabilities | See [Screen recording](#screen-recording) |

The CLI reads script source locally and sends it to `daemon.run`; the daemon never reads
an arbitrary client-supplied path. `daemon.reload` reads only its fixed XDG init.lua.
Lua targets share the registry but cannot replace built-ins or an existing target. Target
names use ASCII letters, digits, `_`, `-`, `.` (1–64 chars). Functions are listed at registration.
Reload removes old Lua targets, listeners and timers; if init.lua fails, the fresh runtime
remains available and the error is returned. No automatic rollback of script side effects.

Built-in events: `island.changed` (state string), `island.wallpaper-picked` (null),
`theme.changed` (palette), `notify` (object),
`lua.error` ({message}), `exec.exited` ({pid, code}), `launcher.changed` and
`wallpaper.changed` (complete snapshots), `control.changed` and `power.changed` (snapshots),
`notification.changed` (banner or null), and `motion.changed` (active motion overrides).

## Motion overrides

`motion.set` merges one object of validated motion settings into the current overrides.
Durations and stagger use whole milliseconds. `timeScale` accepts a playback rate
from 0.25 to 1 for wallpaper and lock transitions.
Keys and numeric ranges are documented in [MOTION.md](MOTION.md). A key set to
JSON null restores that key's renderer default. Invalid patches change nothing.
`motion.get` returns the sparse override object, and `motion.reset` clears it.
`motion.changed` carries the complete replacement object after a change.
Subscription snapshots include the same object so reconnects restore the active values.
Overrides persist in Sonnet’s settings file. The protocol version remains 1.

## Launcher (additive v1 target/event)

`launcher.toggle` requests launcher mode, or collapsed mode when already open.
Each opening rescans XDG applications and starts a new `session` with an empty query.
The toggle response is the current cached snapshot; the fresh opening snapshot arrives
through `launcher.changed`. After subscribing, clients read `launcher.get` to synchronize;
subsequent `launcher.changed` events contain the same complete shape:

```json
{"session":1,"query":"fire","items":[{"id":"firefox.desktop","name":"Firefox","detail":"Web Browser","icon":"firefox"}],"selected":0,"total":1,"error":null,"launching":false}
```

`items` contains at most three rows. `selected` is a zero-based index within those rows,
or null for no results. Up/Down via `move` navigates all matches, sliding the visible window.
`search` accepts at most 256 UTF-8 bytes and resets selection. It matches space-separated
terms case-insensitively using FZF scoring over app names and desktop-entry metadata.
`session` changes only when a new opening is prepared, allowing input
widgets to reset without applying stale query responses over ongoing typing.

`launch` accepts no arguments (current selection) or one known desktop ID. Arbitrary commands
and paths are rejected. One GIO handoff may be pending; `launching` prevents duplicate Enter
activation. The renderer presents an indeterminate progress pill while activation is pending
and keeps it visible briefly on fast success. Success collapses the island. Launch failures
publish an `error` and leave the launcher open. A completion from an earlier session
cannot dismiss a newer one. The `launcher` target
is built in and cannot be replaced by Lua. `island.toggle` also collapses launcher mode.

## Control center (additive v1 target/event)

`control.toggle` opens the expanded island on Control Center or collapses it
from any page. The renderer handles page navigation within the `control-center` state. Opening
starts an asynchronous desktop refresh. `control.get` returns the cached snapshot.
After subscribing, clients read `control.get` and replace their state on each
`control.changed` event. Example:

```json
{"wifi":true,"network":"Studio","network_transport":"wifi","bluetooth":true,"focus":false,"night_light":null,"gamemode":false,"brightness":33,"volume":62,"muted":false,"notifications":[],"busy":false,"error":null}
```

Unavailable providers return null. `network_transport` is `ethernet`, `wifi`, or null.
`wifi` remains the Wi-Fi radio state. `notifications` contains up to two records with
`id`, `app`, `summary`, and a bounded plain-text `body`. `set` accepts boolean values for `wifi`, `bluetooth`, `focus`,
`night_light`, `gamemode`, and `muted`, and whole percentages 0–100 for `brightness` and `volume`.
`gamemode` indicates whether Sonnet holds an active Feral GameMode request. `night_light`
continues to be available through IPC.
The display backend keeps the backlight above zero. `dismiss` accepts a notification ID
present in the snapshot. Refresh and changes require the control center to be open and
idle for external providers. The immediate result sets `busy` for those providers.
Focus and notification dismissal update synchronously. The renderer animates
notification cards after applying the snapshot. Completion publishes fresh
provider values and a user-facing `error` on failed mutations.

`control.radio` accepts `wifi` or `bluetooth` to open details, `scan` to
discover nearby entries, and `close` to release the detail snapshot. It
accepts `connect`, `disconnect`, and `forget` with an ID from the current
snapshot. The nullable `radio` field in `control.changed` contains `kind`,
`items`, and `password_for`. Wi-Fi entries with `saved: true` identify
NetworkManager profiles by UUID. Nearby Wi-Fi entries use BSSIDs. Bluetooth
entries use device addresses and expose `paired` and `connected` independently.

The renderer confirms forgetting before sending the request. The daemon accepts
`forget` for saved Wi-Fi profiles and paired devices. When a nearby Wi-Fi
connection reports that it needs a password, the renderer may retry `connect`
with a third argument over the owner-only socket. Credentials are sent to
NetworkManager on stdin and omitted from snapshots. Saved Wi-Fi activation
uses the existing profile by UUID.

`control.changed` and `control.get` include the nullable `power_profile` and
the `power_profiles` array. To set a listed profile while Control Center is
open, send `control.set ["power_profile", "power-saver"]`. The provider
determines whether `power-saver`, `balanced`, and `performance` are available.
A missing provider returns an empty array.

`control.mixer` requires Control Center to be open. Use `["get"]` to read
`{streams, outputs}`, `["volume", streamId, percentage]` for volume from
0 through 100, `["mute", streamId, boolean]` for mute, and
`["output", sink, port]` to select the audio output. Use null for a device
without a selectable port. Mutations return null on success.

## Notifications

`notification.get` returns the current banner `{id, title, body}` or `null`.
After subscribing, read this snapshot and follow `notification.changed`. Recent
Control Center cards survive expiry, except for transient D-Bus notifications.
The renderer sends
`notification.dismiss(id)` when the user dismisses the banner. The daemon also accepts
desktop notification requests over the freedesktop session D-Bus interface.

`notification.history` returns an array of app groups in newest-activity order.
Each group has `{key, desktop_entry, app, items}`. The `desktop_entry` flag
indicates whether the group key is a desktop entry ID or an app name. Items are
newest first and have `{id, summary, body, received_at, actions}`. The timestamp
is seconds since the Unix epoch and each action has `{key, label}`. Transient
notifications are omitted. History is held in memory across banner expiry and
ends when the daemon exits. Clients can refresh the snapshot on
`notification.changed` while displaying History.

`notification.invoke(id, key)` returns true when an active notification accepts
the selected action and false if the ID or key is stale. The daemon emits
the original key as a D-Bus `ActionInvoked` signal. A non-resident notification
is then closed and its text remains in History. `control.dismiss(id)` removes a
single entry while Control Center is open. `notification.clear` clears all
history entries, signals dismissal for those still active, and returns null.

## Power menu (additive v1 target/event)

`power.toggle` opens the menu or collapses it when already open. After subscribing,
clients read `power.get` when entering the menu and replace the snapshot on `power.changed`.
The snapshot contains a nullable `prompt` action, a boolean `busy` flag, and a nullable
`error` string. A closed menu invalidates its confirmation.

`power.select` sets the prompt for `lock`, `logout`, `reboot`, or `shutdown`.
`power.confirm` must name the matching pending action in the current menu.
Confirming `lock` emits `lock.requested` when the graphical shell is connected.
One operation can run at a time. Success collapses that menu. Failure clears the prompt
and reports an error. `power.cancel` clears a pending confirmation or closes the menu.

## Desktop widgets

`island.widgets` toggles Widget Editor and returns the current island state.
`island.set("widgets")` opens it directly. `island.widget-stats` returns
`{memory, load, cpus}`. Memory reports `used` and `total` in GiB and `percent`.
Load contains the Linux 1-, 5-, and 15-minute averages. Unavailable metrics
are null.

The settings store persists `widgets.snap` and `widgets.layout`. Each layout
entry contains `key`, `kind`, `output`, and monitor-local pixel coordinates
`x`, `y`, `w`, and `h`. Use `lyrics` for the transparent Lyrics widget.
The store rejects malformed placements and duplicate
keys. The renderer bounds placements to the current display and retains
disconnected displays' saved layouts.

## Wallpaper picker (additive v1)

Built-in target `wallpaper`: `get()` reads its snapshot, `toggle()` toggles wallpaper mode,
`move(-1|1)` browses with wraparound, `search(query)` filters filenames case-insensitively,
`select(offset)` centers a side thumbnail at offset −2, −1, 1, or 2, and `apply()` applies
the centered image. It scans
`~/Pictures/Wallpaper` on opening. Browse never applies a wallpaper or regenerates colors. The picker previews the
record with offset zero when the selection changes. The filename filter stays available through IPC.
The toggle response is cached; a fresh opening snapshot follows through `wallpaper.changed`.
After subscribing, read `wallpaper.get`; subsequent `wallpaper.changed` events carry:

```json
{"session":1,"position":0,"query":"","selected":0,"total":3,"name":"Lake.jpg","directory":"~/Pictures/Wallpaper","items":[{"id":0,"offset":0,"name":"Lake.jpg","url":"file:///home/user/Pictures/Wallpaper/Lake.jpg?v=1"}],"applying":false,"applying_url":null,"error":null}
```

At most five previews cross the socket, with offsets -2..2 (only offset 0 for one image).
`position` is a signed animation coordinate that advances through wraparound; `selected`
is the index within the filtered results, or null when empty. A new opening clears the query, changes `session`, and
resets the animation coordinate. PNG, JPEG and WebP files are supported. Apply accepts
no client command or path. The helper runs one application at a time and retains the
latest pending pick if the user reopens the picker and confirms another image.
An accepted apply publishes the selected URL as `applying_url` before emitting
`island.wallpaper-picked` and collapsing the picker. The browsing preview fades away
as the provider handles the desktop transition. Provider completion clears
`applying_url` and updates `applying` and `error`.
The new palette may arrive in `theme.changed` while the gesture is playing.
The diagnostic `island.wallpaper-success()` emits the same decorative event and returns
null. It leaves the current island mode and wallpaper selection alone.
`island.set("wallpaper")` opens the same mode; normal toggle closes it.

## Island glance snapshot (additive v1 fields)

`daemon.subscribe` now includes `glance`, also readable via `island.glance` with no arguments.
`island.toggle` with no arguments changes collapsed ↔ control-center (hidden → collapsed)
and returns the resulting state. `island.set("expanded")` is accepted as an alias and
returns `control-center`.

Example shape (readings below are illustrative):

```json
{
  "clock": {"time":"14:08","date":"Sun, 29 November"},
  "battery": {"percent":73,"charging":false,"plugged_in":false,"label":"73%","detail":"On battery","health":86,"cycle_count":120,"estimate":"3h 15m"},
  "weather": {"temperature":"28°","location":"Tangerang","condition":"Partly cloudy","attribution":"Open-Meteo · 2026-11-29 14:00"}
}
```

Changes publish `{"version":1,"event":"island.glance","data":{...}}` with the complete new
snapshot. Duplicate readings do not emit. Unknown battery percent is JSON null, accompanied
by unavailable labels. Unavailable weather uses `—°`; the daemon never fills in fake readings.
Time is local, weather is Celsius for Tangerang in this slice. Clock changes are minute-aligned;
battery changes come from kernel events and weather is demand-refreshed. `plugged_in`
indicates external power, while `charging` reports whether the cell is charging.
`health` is full capacity as a percent of design capacity, `cycle_count` is the
reported cycle count, and `estimate` is display text for time to empty or full.
Each field is null when unavailable. These are additive
wire fields/events, so protocol version remains 1. Older QML can ignore the new event;
new QML renders an unavailable glance if an older daemon omits it.

`lock.start` emits `lock.requested`, `lock.preview` emits
`lock.preview-requested`, and `lock.preview-test` emits
`lock.preview-test-requested` for the rotating clock test backdrops. These
events have null data. CLI shortcuts are `sonnet ipc lock`,
`sonnet ipc lock-preview`, and `sonnet ipc lock-preview-test`.
The lock protocol runs in QuickShell. The daemon receives no passwords,
authentication results, or unlock commands. See [Lock screen](LOCK_SCREEN.md).

`capture.toggle` opens or closes the screenshot pane. `capture.windows` emits
`capture.windows` with the request ID and selectable window bounds in logical desktop
coordinates, or an error. The list is front-to-back and excludes windows
on inactive workspaces except pinned windows. `capture.save` accepts an area
`{"mode":"area","x":40,"y":80,"width":640,"height":480}`, a window
`{"mode":"window","id":"18000004"}`, or a monitor
`{"mode":"screen","output":"eDP-1"}`. The renderer closes its selection
overlay and presents the compact island before requesting a screen or area
capture. `capture.finished` carries the request ID and saved path plus
clipboard status, or an error. The response acknowledges the job. Its result
arrives in the event.

Direct area capture uses `capture.save-area` with the same source and
request ID as `capture.save`. It requires a graphical shell connection,
accepts an area source, and preserves the current island state.

## Clipboard history

`clipboard.toggle` toggles the `clipboard` island state. Call
`clipboard.list ["all"]`, `clipboard.list ["text"]`, or
`clipboard.list ["image"]` for up to 100 recent entries in that category.
Each entry has an `id` string, `kind` (`text` or `image`), `label`, and
`detail`. Image detail contains dimensions. `clipboard.preview` accepts an
image ID from the open picker and returns an owner-only runtime `path`.
Preview paths are temporary. Multiple image rows can hold previews at once.
Call `clipboard.release-preview` with an image ID when its preview leaves
the view. Remaining paths expire when the picker closes. `clipboard.copy`
accepts an entry ID string and restores its original bytes to the Wayland
clipboard. Clipboard data stays in direct replies. When `clipboard.enabled`
is false, capture and all picker operations except preview release are disabled.
Stored history remains on disk. `clipboard.maxItems`, `clipboard.maxItemMiB`,
and `clipboard.ignorePattern` control new captures in the managed session.

The optional filter uses a Python regular expression on decoded text. Invalid or
timed-out filters skip the entry. Apps that mark selections sensitive can keep them
out of history. Use `wl-copy --sensitive` with data on stdin for an explicitly
marked copy. The checkout's `integrations/hyprland/desktop clipboard copy-sensitive`
command accepts the same stdin input. Untagged secrets can be stored when they
pass the configured filter.

## Focus session

`focus.get`, `focus.start`, `focus.pause`, and `focus.reset` take no
arguments. `focus.select` accepts `"focus"` or `"break"` when the timer is
stopped. These calls return `{mode, status, remainingMs, totalMs}`. The
deadline is scoped to the running daemon.

## Media queue

`queue.get` accepts the player's MPRIS D-Bus name. It returns
`{supported, upNext, total, tracks}` when the player shares its queue.
Each track has `id`, `title`, and `artist`. Up to 32 rows are returned
in player order. When the current track is known, only later tracks
are returned. An unsupported player returns `{supported:false,tracks:[]}`.
`queue.go-to` accepts the player name and track ID and sends MPRIS `GoTo`.

## Media visualizer

Send `visualizer.stream` with no arguments on a dedicated connection.
The daemon acknowledges the request and streams `visualizer.levels`
events with 24 integers from 0 to 100. If the monitor exits, it sends
`visualizer.unavailable`. Close the connection to stop capture.

`visualizer.enable`, `visualizer.disable`, and `visualizer.toggle` take no
arguments and return the desktop visualizer's new enabled state.
`visualizer.style` accepts one of `bars`, `radial`, or `wave` and returns
the persisted style. These commands write the same settings as the panel.

## Lyrics

`lyrics.get` takes one object with `title`, `artist`, optional duration in
whole seconds, and optional embedded `text`. It returns `{lines, synced,
instrumental}`. Each line has `text` and a `time` in seconds for timed lyrics
or null for plain lyrics. With no embedded text, the daemon queries LRCLIB
using the track metadata. Temporary failures receive one retry, with up to
11 seconds across both attempts. Use a separate connection for this deferred
request.

## Settings

| Target | Function | Arguments and result |
| --- | --- | --- |
| settings | get | `[]` → `{values, error}` with sparse overrides and a file error or null |
| settings | schema | `[]` → `{controls, version, directory}` with display labels, input types, defaults, bounds, steps, and units |
| settings | set | `[{"island.width": 192}]` → null. Known numeric keys clamp, and null removes an override |
| settings | reset | `[]` → null. Clears known overrides |
| settings | hyprland | `[]` → `{available, defaults, error}` for the native Lua integration |
| settings | toggle | `[]` → null. Requests that the shell toggle the settings panel |

The boolean `island.respectZone` is false by default. It reserves space at
the top of the output based on the collapsed island geometry.
The boolean `island.workspaceIndicator` is true by default and controls
the temporary dots shown when switching workspaces.

The string `island.output` stores the Wayland output name, such as `HDMI-A-1`.
An empty string uses the first connected output. A disconnected output name
stays saved and takes effect again when that output reconnects.

`weather.city` and `weather.country` select the Open-Meteo location for
`island.glance`. The optional country narrows geocoding using a two-letter
country code. Changing either field invalidates the geocode cache.
`notification.presentation` selects `island` or `standalone` for banners.
`control.volumeFeedback` controls volume and mute feedback in the shared OSD.
`brightness.changed` carries the new internal-panel percentage after a
kernel backlight event. The event is emitted only when the reported
percentage changes.
Set the island state to `desktop` to open workspaces, media and tray.

The subscription snapshot includes `settings` in the same shape as
`settings.get`. The change event `settings.changed` replaces that snapshot.
`settings.hyprland` carries changes to controller availability, defaults, and apply errors.
`settings.toggle` has a null payload. `motion.get`, `motion.set`, and `motion.reset`
use the same persisted `motion.*` keys. The motion endpoint accepts the existing
unprefixed names and validates overrides strictly. Set a key to null to clear it.

## Screen recording

`recorder.toggle`, `show`, `hide`, `start`, `stop`, `pause`, `resume`,
`settings`, and `preview` take no arguments. They require a connected QML
client and return `{"requested":true}`. Completion is asynchronous.
`recorder.requested` carries the action as a string. `preview` uses the
recording UI and timer without launching the capture binary.

`recorder.capabilities` returns `{choices:{monitors,microphones,codecs,region},formats}`.
Monitor and microphone choices have `id` and `label`. Formats are keyed by the
GPU-supported hardware codec. The shared settings store persists `recorder.*`
preferences. Successful stops emit `notify` with the saved path.

The renderer uses internal `prepare`, `clock`, `track-kms`, `finish`, and
`recover` calls to hand off the validated argument vector, track its child
processes, and report the outcome. The clock uses monotonic milliseconds.

## Screen-sharing picker

The portal CLI subscribes to `picker.ready` and sends `picker.open` with
`[request_token, window_list, remember_default]` on that same connection.
The daemon publishes `picker.changed` with the request ID and offered
sources. A renderer sends `picker.ready [id]` after mounting the picker.
The daemon then echoes the CLI's request token in a `picker.ready` event,
which ends the one-second fallback deadline. The pending `open` response
completes with the formatted XDPH stdout line or null on cancellation.

The QML connection sends `picker.choose [id, target, remember]` or
`picker.cancel [id]`. Targets must appear in the current request, and
sharing requires a renderer acknowledgment. Closing the requester socket
cancels that prompt. A newer request cancels the previous one. A null
`picker.changed` payload clears the renderer's prompt. `picker.preview []`
opens a synthetic request and never returns a portal selection.

## Workspace overview

`overview.open`, `overview.close`, and `overview.toggle` control the
`overview` island state. The renderer requests `overview.snapshot` with
its monitor name when opening and after debounced compositor events. The
result contains the output name, aspect ratio, active workspace ID, and
cards with normalized window geometry.

`overview.switch` and `overview.scroll` accept a positive workspace ID.
Switch closes the card after a successful dispatch. Scroll keeps it open.
`overview.focus` and `overview.close-window` accept a window address.
`overview.move` accepts an address and destination workspace ID and uses
Hyprland's silent move dispatcher. These actions require an open overview.

## App dock

`dock.expand`, `collapse`, `toggle`, `enable`, `disable`, and `get`
take zero arguments and return `{enabled, expanded}`. The daemon broadcasts
`dock.changed` with a boolean when the expanded state changes. Enablement
and the ordered `dock.pinned` desktop-entry IDs are stored in shared settings.

The renderer uses `dock.row` with a catalog-refresh boolean to read the row
in display order, and `dock.apps` with a search string and offset for pages
of installed apps. App records have `id`, `name`, and `icon`, and running
apps in the row include the most recently focused window's `address`.
`dock.activate` takes the ID and the address (empty for a launch). `dock.pin` takes an ID and
the ID to insert before, or null to append. `dock.unpin` removes an ID.
These edits update the current pin order atomically up to 32 pins.
`dock.remove` takes a dock ID, removes its pin if present, and hides the
running entry using the persisted `dock.hidden` setting. It returns the
updated row. Pinning the app again clears that dismissal. `dock.place` takes an app ID, a visible
app ID to insert before (or null to append), and a boolean indicating a
drag from the app grid. Grid drops pin the app. Reordering running apps
changes the session layout while keeping their pin state. The reply is
the updated row.
`motion.set` accepts `dock.swingMaxAngle`, `dock.swingStiffness`,
`dock.swingDamping`, and `dock.idleJiggle` as exact keys.

`settings.keybinds []` returns active compositor shortcuts, Sonnet overrides,
and supported actions. `settings.keybind-edit [request]` accepts a `save`,
`delete`, or `restore` operation. The request identifies the optional
`original` shortcut. A save also supplies `chord`, `action`, `argument`,
and `description`. A true reply means the change is queued. The
`settings.hyprland` event reports the result after validation and reload.

### Onboarding

`onboarding.start()` publishes `onboarding.requested` with `true` to replay
the intro in the shell. `onboarding.skip()` sets `onboarding.completed` and
publishes the same event with `false` to dismiss the overlay. Both return
`null`. The renderer uses `onboarding.first-run()` once after connecting to
claim a fresh settings file, and `onboarding.complete()` to persist completion.

`wallpaper.current()` returns the current saved wallpaper's local file URL,
or `null` when there is no saved selection. It does not open the picker.
