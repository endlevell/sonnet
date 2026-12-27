# Lua API

One shared, vendored Lua **5.4** runtime lives inside the daemon. Scripts loaded by `sonnet run`
remain active through registered targets, event listeners and timers after the CLI exits.
Startup code belongs in `$XDG_CONFIG_HOME/sonnet/init.lua` (default `~/.config/sonnet/init.lua`).

The built-in `motion` IPC target is reserved. Scripts can observe `motion.changed`
through `sonnet.on`; the payload is the current sparse override object.
Island springs and launcher motion settings use the IPC calls documented in [MOTION.md](MOTION.md).

```lua
local args = ... -- one table of CLI argument strings; 1-based indexing
sonnet.island.set("control-center")
sonnet.log.info("accent: " .. sonnet.theme.get().accent)
return { state = sonnet.island.get(), args = args }
```

| API | Behavior |
|---|---|
| `sonnet.island.get()` | Returns `hidden`, `collapsed`, `launcher`, `wallpaper`, `control-center` or `power-menu` |
| `sonnet.island.set(state)` | Validates the state and publishes a change only when it differs |
| `sonnet.theme.get()` | Returns the semantic palette and pywal swatches. Names match QML. |
| `sonnet.on(event, fn)` | Calls `fn(data)` for exact event names; at most 128 listeners |
| `sonnet.ipc.register(name, table)` | Adds a target containing 1–64 functions; duplicates fail |
| `sonnet.exec(cmd, args)` | Direct argv spawn, returns pid; emits `exec.exited` with `{pid,code}`. When `lua.execRequireAllowlist` is enabled, `cmd` must match an entry in `lua.execAllowlist` by full path or executable name. |
| `sonnet.timer(ms, fn)` | One-shot callback after a delay; returns task id |
| `sonnet.interval(ms, fn)` | Repeats with a delay after each callback; returns task id |
| `sonnet.log.info/warn/error(message)` | Writes a level-tagged message to daemon stderr |
| `sonnet.notify{...}` | Emits a `notify` object event. A string `title` (or `summary`) or `body` creates a shell notification in the Sonnet section of the session's history. App-defined action buttons use the desktop notification D-Bus interface. |

Use `sonnet.on("brightness.changed", fn)` to observe changes to the internal
panel brightness. The callback receives the confirmed percentage.
| `sonnet.null` | Explicit JSON null in returned tables/arrays |

`sonnet.island.set("launcher")` opens the same launcher used by Super+S. A new opening
refreshes installed apps and clears the query. `sonnet.on("launcher.changed", fn)` receives
the bounded launcher snapshot, whose results follow the same FZF ranking as Super+S.
See [PROTOCOL.md](PROTOCOL.md#launcher-additive-v1-targetevent) for the snapshot format.
No new Lua namespace was added;
the native `launcher` IPC target is reserved like `daemon`, `island` and `theme`.

`sonnet.island.set("overview")` opens the Super+W workspace overview on the focused monitor.
`sonnet.island.set("widgets")` opens the Super+N Widget Editor.
`sonnet.island.set("tray")` opens the same system tray as Super+K.

`sonnet.island.set("control-center")` opens the expanded island on Control Center, as clicking the island or pressing Super+T does. The old `expanded` value is accepted as an alias.
`sonnet.on("control.changed", fn)` receives [the control snapshot](PROTOCOL.md#control-center-additive-v1-targetevent).
The snapshot includes the active network transport and message text in notification previews.
Notification IDs identify cards across snapshots, including replacements with edited text.
The `gamemode` field reports Sonnet’s Feral GameMode request or null when unavailable.
The built-in `control` IPC target is reserved.
The audio mixer uses the built-in [`control.mixer` IPC method](PROTOCOL.md#control-center-additive-v1-targetevent).

`sonnet.island.set("power-menu")` opens the same menu as Super+Q. Confirming Lock emits `lock.requested`.
`sonnet.on("power.changed", fn)` receives [the power snapshot](PROTOCOL.md#power-menu-additive-v1-targetevent).
The built-in `power` IPC target is reserved.

`sonnet.island.set("wallpaper")` opens the Super+Shift+W carousel and rescans
`~/Pictures/Wallpaper`. `sonnet.on("wallpaper.changed", fn)` receives the bounded snapshot
with the active filename query and provider result. `sonnet.on("island.wallpaper-picked", fn)`
receives nil on pick acceptance or when the IPC diagnostic is called. This event starts the
decorative gesture. `sonnet.on("theme.changed", fn)` receives the applied palette when it is
published. See [PROTOCOL.md](PROTOCOL.md#wallpaper-picker-additive-v1).
The built-in `wallpaper` target is reserved. Applying a wallpaper requires an explicit request.

Timer delays range from 1 to 86,400,000 ms. At most 128 timers/children can be active. No timers
exist unless scripts explicitly create them. Interval errors stop that interval and publish
`lua.error`. Child stdin/stdout/stderr go to `/dev/null`; a signaled exit has `code = null`.
Spawning does not invoke a shell; pass `/bin/sh`, `{ "-c", "..." }` explicitly if needed.
Reload cancels timers, kills owned running children, removes listeners and Lua targets, and
creates a fresh runtime. Task ids are diagnostics, not cancellation handles.

```lua
sonnet.ipc.register("greeting", {
    hello = function(name) return { message = "Hello, " .. name } end
})
sonnet.on("island.changed", function(state)
    sonnet.log.info("island: " .. state)
end)
sonnet.timer(1000, function() sonnet.notify { title = "Timer finished" } end)
```

Call with `sonnet ipc greeting hello Alice`. `sonnet ipc list` includes built-in and Lua
origins and the names of their functions. IPC arguments are positional; methods do not
receive an implicit `self`. A method's first return value becomes the JSON response.
Empty Lua tables encode as objects, dense 1-based tables as arrays; sparse/mixed keys and
non-JSON values are rejected. Return `nil` for a successful null. JSON inputs preserve null
through `sonnet.null`. Result conversion rejects cycles, nesting over 32, tables over 4096
entries, and aggregate data exceeding a conservative 48,000-byte encoding budget. String
bytes reserve six bytes each for possible JSON escaping. This also bounds expansion of
shared sub-tables before allocating the full Rust result.

## Containment and errors

The sandbox uses only base/table/string/math/utf8 libraries and an explicit global whitelist.
There is no `os`, `io`, `debug`, `package`, `require`, `load`, `loadfile`, `dofile`, ambient
process execution or file loading. `print` and `warn` are replaced by the explicit log API.
`coroutine`, `pcall`, `xpcall` and `collectgarbage` are absent: scripts cannot swallow the
instruction-limit error or move work onto an unmetered coroutine. `sonnet.exec` is the only
process-spawn entry point exposed by the host.

Process execution is configurable through the `lua.execRequireAllowlist` and
`lua.execAllowlist` settings. The default keeps existing scripts working. Enabling the
require toggle makes every executable fail closed until its full path or executable name is
listed. Each allowed spawn, denial, and exit is recorded on the daemon log without recording
arguments, since arguments may contain secrets. Direct argv execution avoids implicit shell
parsing, but a script can still explicitly invoke a shell and should therefore be trusted.

The runtime has an 8 MiB Lua heap limit and each host entry (script, IPC method, callback) has
one million VM instructions, checked every 1000 instructions. VM errors return through mlua,
with source names/line numbers and stack tracebacks for execution errors. Syntax errors report
the source location before execution. Native C-library calls are not wall-clock metered by
VM hooks. A failed `run` can leave changes made before its error; it does not roll back state,
registrations or spawned tasks. `reload` first reads/validates the bounded init file, resets
the runtime, then runs it. A Lua failure in that new init is returned and leaves the new
runtime active, possibly with its partial side effects.

Script source is limited to 48 KiB and the entire wire frame to 64 KiB. The CLI reads source
locally and sends it to the daemon; the daemon receives no arbitrary file path to open.
`sonnet run` returns script/IPC errors and an exit code of 1. Event/timer errors go to
`lua.error` subscribers; errors in a `lua.error` listener are logged without recursively
emitting another `lua.error`. Lua errors do not shut down the daemon.

The built-in `control` target can read saved Wi-Fi and paired Bluetooth
entries through the [Control Center protocol](PROTOCOL.md#control-center-additive-v1-targetevent).
Control snapshots omit credentials.

## Island glance events

The visible island does not move time, battery or weather logic into QML. Scripts can observe
its daemon-owned snapshot through the existing event API:

```lua
sonnet.on("island.glance", function(glance)
    sonnet.log.info("Local time: " .. glance.clock.time)
end)
```

The battery snapshot includes nullable `health`, `cycle_count`, and `estimate`
fields. See [the protocol](PROTOCOL.md#island-glance-snapshot-additive-v1-fields). The existing island set/get
functions are unchanged.
The clock produces at most one normal update per minute; repeated battery/weather readings
are suppressed. No additional Lua namespace or weather location selector is introduced.

The reserved `lock` IPC target can request a lock via `start` or show its
non-authenticating preview via `preview`. `preview-test` shows the preview
with cycling clock test backdrops. Lua may observe `lock.requested`,
`lock.preview-requested`, and `lock.preview-test-requested`. These events carry
no credentials or PAM state.

The built-in `capture` target reserves the screenshot workflow. Scripts may
open the chooser and observe `capture.windows` and `capture.finished`. The
events carry selectable window geometry or save metadata. See [Protocol](PROTOCOL.md).

The clipboard picker uses the `clipboard` island state. The clipboard service
requires `clipboard.enabled` for listing, previewing, and restoring history.
Lua can observe that state with `island.changed`. Clipboard history and previews are available
through direct socket replies. The renderer requests previews for individual
image rows and releases them as those rows leave the view.

Area and fullscreen screenshots include the compact island when it falls in
the selected bounds. QuickShell coordinates overlay cleanup and frame
presentation before sending the capture request.

## Focus sessions

The built-in `focus` target is reserved. It owns the Personal dashboard
timer and posts a Sonnet notification when the deadline expires.

## Media queue

The built-in `queue` target is reserved for deferred MPRIS track list
requests. Queue results are direct IPC replies.
The Visualizer uses a dedicated socket stream. Its frequency frames are
delivered to that client and do not emit Lua events.

## Lyrics

The built-in `lyrics` target is reserved for deferred lookup requests.
Lyrics are returned directly through IPC and do not emit a Lua event.

## Settings events

The built-in `settings` IPC target is reserved. Lua can observe
`sonnet.on("settings.changed", fn)`. Its payload contains the sparse preferences
in `values` and the current settings file error in `error`. Changes to
`motion.*` also emit the existing `motion.changed` event.

When enabled, Respect zone appears as `event.values["island.respectZone"] == true`
in a `settings.changed` callback.
Disabling the workspace indicator appears as
`event.values["island.workspaceIndicator"] == false`.
The saved monitor selection appears in `event.values["island.output"]` as an
output name such as `HDMI-A-1`. Display hotplug affects where the island is
drawn while keeping that preference.

Shortcut overrides are stored in `event.values["hyprland.keybinds"]`.
Use `settings.hyprland` to observe the result after the compositor applies
or rolls back a change.

## Recorder events

Scripts can observe `sonnet.on("recorder.requested", fn)`. The payload is the
recorder action string. A request reports the user's intent. Recording results
arrive through the existing `notify` event, with the title `Recording saved`
and the output path in the body on success. Persistent recorder preferences
appear in `settings.changed` under `recorder.*`.


To inspect Lua-registered IPC targets, run `sonnet ipc list`. Command completion
can resolve those targets and methods while the daemon is running. To follow
script notifications and errors from a terminal, run
`sonnet --json subscribe notify lua.error exec.exited`.

The screen-sharing picker uses the graphical session. Its synthetic demo
is available through `sonnet ipc picker preview`. Portal selection and
cancellation replies belong to the subscribed renderer.

The built-in `dock` target exposes `expand`, `collapse`, `toggle`,
`enable`, and `disable` through the same IPC registry. The dock has a
separate surface and does not use a value in `sonnet.island.set`.
`dock.remove` accepts a dock ID and saves its removal without closing its windows.
Pinning it again clears the saved removal.
`dock.place` accepts an app ID, a successor ID or null, and the grid-source
flag. Both commands return the updated dock row.

Onboarding adds no Lua APIs. Its replay and dismissal use the
[onboarding IPC methods](PROTOCOL.md#onboarding).
