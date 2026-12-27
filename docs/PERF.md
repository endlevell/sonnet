# Performance and verification

Measured 2026-11-29 on x86_64 Linux 7.3.0-4-cachyos-bore, Rust/Cargo 1.99.1,
QuickShell 0.3.2 (Void package), vendored Lua 5.4 through mlua 0.11.6.
Current results include the running desktop. Foundation measurements below retain their
original sandbox limitations and do **not** establish full acceptance.

## Desktop integration phase

Native overview checks covered inactive-workspace snapshots, keyboard and
wheel navigation, and pointer drag to an empty workspace. A 10-second live
sample with the overview closed measured 7,032 KiB RSS for the daemon and
437,124 KiB for QuickShell. Both recorded 0.00% CPU and zero context switches.

The launcher found the installed Sober and Cordial Flatpaks after a full
Sonnet restart and a QuickShell-only restart from an environment missing
`XDG_DATA_DIRS`. A standalone daemon found both through the default Flatpak
export paths. With the island collapsed, a 10-second live sample measured
6,552 KiB RSS for the daemon and 383,216 KiB for QuickShell. Both recorded
0.00% CPU and zero context switches.

The Wi-Fi and Bluetooth detail panes opened via native right-click and
returned to Control Center with Escape. Private provider tests exercised
the Wi-Fi password retry and Bluetooth connect and disconnect. After
closing the island, a 10-second live sample measured 6,472 KiB RSS for the
daemon and 431,644 KiB for QuickShell. Both recorded 0.00% CPU and no context
switches during the sample.

Live Wayland frame checks for workspace feedback captured three markers,
including an in-flight morph, and verified that the compact status returned.
A 10-second collapsed-island sample measured 6,616 KiB RSS for the daemon
and 367,940 KiB RSS for QuickShell. Both registered 0.00% CPU and zero context
switches during the sample.

After switching the screen picker to the shared island transition, a
10-second live sample with the island collapsed measured 6,616 KiB RSS for
the daemon and 413,488 KiB RSS for QuickShell. Both measured 0.00% CPU.

After the compact screen picker revision, a 10-second live idle sample with
the island collapsed measured 6,728 KiB RSS, 0.00% CPU, and two context
switches for the daemon. QuickShell measured 408,844 KiB RSS, 0.00% CPU,
and zero context switches.

After exercising the XDPH picker and closing it, a 10-second live sample
measured 6,564 KiB RSS for the daemon and 436,540 KiB RSS for QuickShell.
Both measured 0.00% CPU and zero context switches. The island was collapsed
and no picker or portal capture was active during the sample.

After moving the Caps Lock OSD refresh to key release, a 10-second live
idle sample measured 6,520 KiB RSS and 0.00% CPU for the daemon,
and 410,316 KiB RSS and 0.60% CPU for QuickShell.

On 2026-12-04, a 15-second sample on Void Linux with Hyprland 0.56.2 and
QuickShell 0.3.2 measured the live session with the island collapsed and
the desktop tools and overlays closed. The sample fell between clock ticks.

| Process | RSS | CPU | Context switches |
| --- | ---: | ---: | ---: |
| sonnet daemon | 6,476 KiB | 0.00% | 0 |
| QuickShell | 395,212 KiB | 0.00% | 0 |

After adding audio cues and recorder visibility restoration, a 10-second live
sample with the island collapsed measured 6,352 KiB RSS and 0.00% CPU for the
daemon, and 446,724 KiB RSS and 0.10% CPU for QuickShell. The sample followed
wallpaper browsing. No sound player remained running with the picker closed.

With the shared OSD dismissed, a fresh 10-second live sample measured
6,312 KiB RSS for the daemon and 391,796 KiB RSS for QuickShell. Both
measured 0.00% CPU and zero context switches.

## Settings panel polish

Native Hyprland checks covered toolbar tooltips, sampled opening and closing
frames, interrupted dismissal, and the reduced-motion fade. The Settings
window unloaded after the exit transition.

A 10-second live-session sample used the collapsed island and closed Settings.

| Process | RSS | CPU | Context switches |
| --- | ---: | ---: | ---: |
| sonnetd | 6,336 KiB | 0.00% | 0 |
| QuickShell | 371,768 KiB | 0.00% | 0 |

## Island display selection

A native two-output Hyprland fixture verified pointer selection, drag and drop,
canceled drops, and the preferred output across compositor, daemon, and shell
restart. Disconnecting that output moved the island and its reserved space to the
remaining display. Reconnection restored the saved output. A geometry check
covered the slider thumb and fill at five values including both endpoints.

A 10-second live-session sample used two connected outputs, a collapsed island,
and closed Settings.

| Process | RSS | CPU | Context switches |
| --- | ---: | ---: | ---: |
| sonnetd | 6,412 KiB | 0.00% | 0 |
| QuickShell | 389,592 KiB | 0.00% | 0 |

## Settings motion and island reservation (2026-12-04)

Isolated Hyprland frame samples verified the panel enter and exit, sidebar spring,
overlapping page transitions, rapid navigation, and reduced-motion fades. A live
Wayland reservation test measured 32 px with default island geometry, including
while expanded, and zero after disabling Respect zone or hiding the island.

A 10-second live-session sample used the collapsed island and closed Settings.

| Process | RSS | CPU | Context switches |
| --- | ---: | ---: | ---: |
| sonnetd | 6,372 KiB | 0.00% | 2 |
| QuickShell | 366,356 KiB | 0.10% | 15 |

A second 10-second sample with Settings closed and Respect zone enabled measured
6,216 KiB RSS for sonnetd and 277,336 KiB for QuickShell. Both reported 0.00% CPU
and zero context switches. Hyprland reported 32 px of reserved space on the
output showing the island.

## Sonnet Settings (2026-12-04)

A 10-second live Hyprland 0.56.2 sample used the released Sonnet daemon and
QuickShell 0.3.2. The island was collapsed, Settings was closed, and clock
seconds were disabled.

| Process | RSS | CPU | Context switches in sample |
| --- | ---: | ---: | ---: |
| sonnetd | 6,172 KiB | 0.00% | 0 |
| QuickShell | 350,200 KiB | 0.00% | 0 |

An isolated Hyprland session verified Super+C, search, slider drag and arrow
keys, double-click reset, installed-font choices, the wallpaper picker link,
and a QuickShell process restart. The compact layout rendered at 640 × 480.
A forced native Lua configuration error restored the generated file and the
running option. External JSON replacement, clamping, unknown-key preservation,
and daemon restart were also exercised.

## Lock-screen typing feedback (2026-12-04)

Rendered-frame sampling in isolated Hyprland verified dot lift, overshoot,
row recentering, rapid backspace, hint restoration, and contraction after
test PAM success. Reduced-motion frames kept the fades and held the dot
scale and lift constant.

A 10-second live idle sample recorded 5,744 KiB RSS for Sonnet and
340,580 KiB for QuickShell. Both recorded 0.00% CPU.

## Native lock shortcuts and power menu (2026-12-04)

In a two-output Hyprland session, the power menu locked after confirmation
and the shipped Void PAM profile rejected an incorrect password. A private
test PAM profile verified unlock after the return animation. Super+L
also locked with the daemon stopped. Hyprland kept the session locked
after the locker was killed and restored it after the replacement
locker authenticated.

A 10-second idle sample in the live session recorded 5,740 KiB RSS for
Sonnet and 374,840 KiB for QuickShell. Both recorded 0.00% CPU.

## Screenshot composition and clipboard badges (2026-12-04)

In isolated Hyprland, saved PNGs from direct area, chooser area, and fullscreen
capture showed the compact island. Sampled pixels outside the island matched
the desktop. The clipboard picker rendered Aa and format badges alongside
inline image thumbnails. On the live session, a 10-second collapsed sample
recorded 5,908 KiB RSS for Sonnet and 302,888 KiB for QuickShell. Both measured
0.00% CPU.

## Tall clipboard picker (2026-12-03)

An isolated Hyprland session displayed multiple inline thumbnails, released
previews as rows recycled during scrolling, and removed the remaining previews
when the picker closed. Clicking an image restored the original PNG
byte-for-byte. Enter restored the selected multiline text.

In a settled 10-second sample of the live session with the island collapsed,
Sonnet used 5,996 KiB RSS and QuickShell used 369,272 KiB RSS. Both recorded
0.00% CPU.

## Area shortcut, clipboard history, and wallpaper handoff (2026-12-03)

In nested Hyprland, the direct area shortcut kept the island visibly stacked
above the selection overlay. The saved 310 × 180 PNG contained only the selected
desktop pixels. The clipboard picker displayed all three categories, scrolled
by keyboard, and restored both multiline text and a PNG byte-for-byte.
Three real awww wallpaper changes were sampled across 301 frames without
a black frame after the initial wallpaper had settled.

With the live island collapsed, a 10-second sample recorded 0.00% CPU
for both Sonnet and QuickShell. Sonnet used 6,184 KiB RSS. QuickShell used
389,456 KiB RSS.

## Lock screen glass clock (2026-12-03)

A nested Hyprland session with QuickShell 0.3.2 cycled through all three glass
test backdrops. Captures showed wallpaper detail in the glyphs on each backdrop.
The normal and reduced-motion previews both opened and dismissed. All ten glass
and backdrop settings were accepted and repainting was verified through IPC.
At a minute boundary, the before/after pixel difference was confined to
the one digit that changed.

| 10-second sample | Sonnet RSS | Sonnet CPU | QuickShell RSS | QuickShell CPU |
| --- | ---: | ---: | ---: | ---: |
| Physical session, island collapsed | 5,860 KiB | 0.00% | 365,948 KiB | 0.00% |
| Nested Hyprland, settled ordinary lock preview | 5,836 KiB | 0.00% | 467,144 KiB | 0.10% |

These are process CPU and RSS measurements for the full shell. The nested
preview sample follows an IPC retune and reset. The cycling test preview
intentionally wakes on its five-second backdrop deadline.

## Live palette during the wallpaper gesture (2026-12-03)

A controlled wallpaper apply verified that the active gesture changed to the
new palette before it finished. The checkmark foreground and island fill
matched the live palette. A compositor refresh fixture verified that the
helper had already published pywal colors when refresh began.

With the island collapsed, a 10-second physical-session sample recorded
0.0% CPU and 5,952 KiB RSS for Sonnet, and 0.0% CPU and
355,216 KiB RSS for QuickShell.

## Screenshot cursor and window selection (2026-12-03)

An isolated Hyprland session saved two overlapping windows independently and
excluded a window on another workspace with identical bounds. Pixel checks
confirmed the selected window stayed bright and the overlap was dimmed.

Over 10 seconds with the island collapsed in the physical session, Sonnet
recorded 0.0% CPU and 5,952 KiB RSS. QuickShell recorded 0.0% CPU
and 349,228 KiB RSS.

## Screenshot tools (2026-12-03)

The live Super+P dispatcher opened the island capture pane. Isolated Hyprland
runs verified area and cross-output geometry, native window export, focused
display capture, clipboard PNG equality, Escape and shutter cleanup. A saved
area pixel check confirmed the selection border was excluded.

The physical session was sampled with the island collapsed for 10 seconds after
deployment. Sonnet recorded 0.0% CPU and 5,896 KiB RSS. QuickShell recorded
0.0% CPU and 370,548 KiB RSS.

## Sonnet lock screen (2026-12-03)

The running release daemon and QuickShell recorded 0.0% CPU over 10 seconds
with the island collapsed. RSS was 5,736 KiB for the daemon and 424,036 KiB
for QuickShell after configuration reloads. This is a full-shell measurement
on the physical session after deployment.

Isolated Hyprland tests exercised the live preview, two lock outputs with a
single password pill, reduced motion, rejection with the shipped Void PAM
profile, and success with a test-only PAM module. After a forced locker exit,
the isolated compositor stayed locked and allowed the replacement locker to
authenticate with lock restoration enabled. A separate reduced-motion locked
sample recorded 0.0% CPU over 10 seconds for the debug daemon and QuickShell,
with RSS of 9,236 KiB and 406,300 KiB respectively.

## awww wallpaper transition and external power (2026-12-03)

The live picker reapplied the current image on both outputs through the existing awww
daemon and synchronized the saved path and pywal colors. The live battery snapshot
reported external power with charging paused at 97%. Both Sonnet and QuickShell
recorded 0.0% CPU in a 10-second collapsed sample. RSS was 5,756 KiB for Sonnet and
358,332 KiB for QuickShell.

## Control Center and launcher feedback (2026-12-03)

Live Control Center reported Ethernet on the current wired route and received a local
notification with its message body. The fixture verified the Wi-Fi and Ethernet tiles,
both notification cards, all supplied battery variants, and the progress morph through
real GIO activation with a private desktop entry. The progress pane unloads on return
to idle.

| Live collapsed, 10 s | RSS (KiB) | CPU |
|---|---:|---:|
| Sonnet daemon | 5,904 | 0.0% |
| QuickShell | 374,340 | 0.0% |

## Wallpaper pick gesture (2026-12-03)

Hyprland mapped the temporary gesture surface at 1,920 × 1,080 on the island's display.
It disappeared after 2.34–2.36 seconds at normal speed and 9.28 seconds at quarter speed.
The ordinary 680 × 428 panel kept its bounds throughout. The 146 × 20 interior of
the resting pill matched pixel for pixel before and after the gesture. A native Qt Quick
timeline drives the temporary overlay, which unloads at handoff. The gesture disables
content blur and the content effect layers.

| Live collapsed, 10 s | RSS (KiB) | CPU | Context switches (all threads) |
|---|---:|---:|---:|
| Sonnet daemon | 5,844 | 0.0% | 0 |
| QuickShell | 352,700 | 0.0% | 0 |

In the follow-up flicker check, both preview surfaces stayed mapped across 19 samples
while the live helper reapplied the current wallpaper. They faded out after the helper
returned. A 10-second idle sample after the swap recorded 0.0% CPU, with 6,140 KiB RSS
for the daemon and 366,088 KiB for QuickShell.

## Live application palettes (2026-12-03)

An applied wallpaper published one pywal palette to the island, Helium, GTK, Qt,
Vesktop’s watched System24 stylesheet, Foot, and tmux. Live checks observed Helium’s
toolbar change and existing GTK 3, GTK 4, Qt 5, and Qt 6 processes pick up new colors.
The application refresh runs with wallpaper application and requires no background
polling.

In a 10-second live sample with the island collapsed, daemon RSS was 5,984 KiB and
QuickShell RSS was 335,968 KiB. Both recorded 0.0% CPU and zero context switches.

## Native island notifications (2026-12-03)

Live Hyprland delivered an app notification to Sonnet after it acquired the session
D-Bus notification name. The island displayed the 288 × 56 banner and retracted after
the notification expired. The control fixture also exercised replacement, expiry,
dismissal, and Focus mode on a private D-Bus session.

In a 10-second idle sample after the live banner expired, both processes recorded
0.0% CPU. Daemon RSS was 5,828 KiB with one thread. QuickShell RSS was 363,804 KiB
in the live Wayland session.

## Hyprland login integration (2026-12-03)

A fresh nested Hyprland session started the real daemon and QuickShell island through
the login hook. The logout hook stopped both processes and removed the IPC socket.
In a five-second idle sample, both processes recorded 0.0% CPU. Daemon RSS was 4,264 KiB
and QuickShell RSS was 393,616 KiB in the nested Wayland session.

## Stable wallpaper carousel and preview surfaces (2026-12-03)

A one-slot step retains four of the five decoded thumbnails. The production Hyprland trace
showed one unchanged 680 × 428 island surface through opening, browsing and closing, with
the fullscreen preview stacked underneath it while browsing. Five rapid wheel steps
updated both displays, and the island remained visible in all 77 sampled frames.

The 10-second software fixture samples for `python3 tests/wallpaper_check.py --measure`
recorded 0.0% CPU with the picker open and collapsed. Daemon RSS was 4,200 KiB and QuickShell
RSS was 169,752 KiB in both states. The fixture renders one preview in a test window.

## Wallpaper hover preview and pywal power highlights (previous profile, 2026-12-02)

Live Wayland verified that hovering two thumbnails replaces the background on both
connected displays. Dismissal restored the original background pixels. The saved
wallpaper and the pywal palette files were byte-identical before and after preview.
The isolated wallpaper fixture also covered filename filtering, filtered application,
and preview teardown. The power fixture exercised confirmation and simulated handoff
for all four actions, including Lock.

In the 10-second software fixture samples, both processes recorded 0.0% CPU.
Daemon RSS was 4,276 KiB in both states. QuickShell RSS was 152,960 KiB with the picker
open and 152,944 KiB collapsed. The software fixture renders the picker alone.

## Power menu selection (previous profile, 2026-12-02)

Live Wayland captures verified one colored tile at a time, Left/Right wrapping,
and pointer handoff in both directions. The power menu fixture passed. In its
10-second software idle samples, both processes recorded 0.0% CPU. Daemon RSS was
4,264 KiB in both states. QuickShell RSS was 146,932 KiB with the menu open and
146,412 KiB collapsed.

## Power menu (previous profile, 2026-12-02)

The 320 × 104 px panel uses the shared island morph and loads its buttons only while
visible. `python3 tests/power_check.py --measure` verified the menu and confirmation
views, cancellation, stale prompt invalidation, command mapping with stubs, error
feedback, and reduced motion. The live Wayland session verified Super+L, Escape,
and confirmation cancellation with virtual keyboard input.

| State | Process | RSS | CPU observed | Context switches (10 s) |
|---|---|---:|---:|---:|
| power menu open | daemon | 4,304 KiB | 0.0% | 0 |
| power menu open | QuickShell | 150,696 KiB | 0.0% | 0 |
| collapsed | daemon | 4,304 KiB | 0.0% | 6 |
| collapsed | QuickShell | 150,704 KiB | 0.0% | 2 |

These idle samples use the isolated software-rendered fixture.

## Control center clock header (previous profile, 2026-12-02)

The live Wayland capture verified the header after removing the refresh button.
The control center fixture passed, including refresh over IPC. In 10-second software
fixture samples, both processes recorded 0.0% CPU and zero context switches with the
control center open and with the island collapsed. Daemon RSS was 4,192 KiB.
QuickShell RSS was 148,088 KiB open and 147,548 KiB collapsed.

## Stable island fill on hover (previous profile, 2026-12-02)

Live Wayland captures sampled the same island fill with the pointer outside and inside
the collapsed and expanded island. The island, control center, launcher, and wallpaper
fixtures passed.

In the software fixture's 10-second open and collapsed samples, both processes recorded
0.0% CPU and zero context switches. Daemon RSS was 4,296 KiB in both states.
QuickShell RSS was 150,748 KiB with the control center open and 150,072 KiB collapsed.

## Control center icons and Escape (previous profile, 2026-12-02)

Live Hyprland keyboard input verified Escape during the opening morph, after settling
with no control focused, and after tabbing into the panel. The control fixture verified
the volume icon's mute action without changing the slider value. Island, launcher,
and wallpaper fixtures passed.

The software fixture recorded 0.0% CPU and zero context switches for both processes
in 10-second open and collapsed samples. Daemon RSS was 4,116 KiB. QuickShell RSS
was 146,872 KiB open and 145,492 KiB collapsed.

## Borderless island and control center (previous profile, 2026-12-02)

Live Wayland captures verified the borderless pill and control center. The island,
control center, launcher, and wallpaper fixtures passed. In the software fixture's
10-second idle samples, both processes recorded 0.0% CPU and zero context switches
with the control center open and with the island collapsed. Daemon RSS was 4,144 KiB
in both states. QuickShell RSS was 146,180 KiB open and 143,684 KiB collapsed.

## Control center (previous profile, 2026-12-02)

The 344 × 364 px panel uses the existing island springs and lazy loader. Provider commands
run on open, refresh, or a user change. Settled motion uses no effect layers or timers.
`python3 tests/control_check.py --measure` verified provider mutations, errors, notification
dismissal, spring reversal, reduced motion, and loader teardown. The fixture also exercises
slider release and rollback when a gesture overlaps a refresh. On Wayland, a virtual
keyboard exercised the configured Super+T and Escape bindings. The live session reported
backlight, Wi-Fi, Bluetooth, Mako and PipeWire state.

| State | Process | RSS | CPU observed | Context switches (10 s) |
|---|---|---:|---:|---:|
| control center open | daemon | 4,304 KiB | 0.0% | 0 |
| control center open | QuickShell | 141,236 KiB | 0.0% | 0 |
| collapsed | daemon | 4,304 KiB | 0.0% | 0 |
| collapsed | QuickShell | 141,260 KiB | 0.0% | 0 |

The idle samples use the isolated software-rendered fixture.

## FZF launcher search (previous profile, 2026-12-02)

The daemon runs the FZF V2 score-only matcher in process. Search reuses rolling
buffers across catalog entries and only runs for an incoming query. Stock FZF 0.75.0
and the port agreed on matching and score order across 20 queries and 5,010 ASCII
candidates. The launcher fixture verified a typed fuzzy query over a name and keyword.
The live desktop daemon matched `bldr` to Blender and `advntcfg` to Advanced Network
Configuration. Rust tests, Clippy, and formatting passed.

Two software-rendered fixture runs used 10-second idle samples.

| State | Process | RSS range | CPU observed | Context switches (two runs) |
|---|---|---:|---:|---:|
| launcher open | daemon | 4,008–4,060 KiB | 0.0% | 153, 0 |
| launcher open | QuickShell | 134,476–136,472 KiB | 0.0% | 0, 0 |
| collapsed | daemon | 4,008–4,060 KiB | 0.0% | 0, 0 |
| collapsed | QuickShell | 134,452–136,376 KiB | 0.0% | 1, 1 |

## Shared launcher selection motion (previous profile, 2026-12-02)

The launcher keeps a 320 px width and fits up to three rows at 92/128/164 px.
One selection spring moves the highlight and accent. Stable desktop IDs let the view
reuse matching rows across selection and search updates. New rows fade and lift slightly,
retained rows use native spring displacement, and outgoing rows fade in place. Row
effects use no shader, polling, or animation at rest.

`python3 tests/launcher_check.py` verified three rendered rows, identity retention, highlight
travel and momentum through reversal, retained-row displacement, entry and exit, live
tuning, reduced motion, content-fit height, canceled and successful activation, and
reopening. Dark, light, single-result, and live Wayland captures were inspected. The live
shell reconnected after the daemon update and accepted a launcher motion override. Rust
tests, fmt, clippy, and the island and wallpaper fixtures also passed.

| State | Process | RSS | CPU observed | Context switches (all threads, 10 s) |
|---|---|---:|---:|---:|
| launcher open | daemon | 3,968 KiB | 0.0% | 2 |
| launcher open | QuickShell | 137,372 KiB | 0.0% | 1 |
| collapsed | daemon | 3,968 KiB | 0.0% | 0 |
| collapsed | QuickShell | 136,420 KiB | 0.0% | 1 |

The resource samples use the isolated software-rendered fixture with `--measure`.

## Separate shape springs and content motion (previous profile, 2026-12-02)

On the installed Qt/QuickShell stack, the standard compact-to-detail morph peaked
at **3.16%** width and **3.02%** height overshoot relative to each axis's travel.
The fixture verified that the first width step after an in-flight reversal still
moves in the original direction and that the geometry never snaps at retarget.
It also verified the retraction lead, settled radii, reduced motion, and effect teardown.

The Wayland/RHI run of `python3 tests/island_check.py --native` recorded 121
moving-frame intervals via Qt's `frameSwapped` signal. Mean **9.67 ms** (~103
queued frames/sec), 95th percentile **12 ms**. This measures one native fixture
with effects on this laptop, not compositor presentation under all loads. Qt's
spring solver advances in 16 ms steps. Opening and outgoing frames were inspected.

The running panel reported one connected QML client after deploying the new daemon.
Live `motion.get/set/reset` and expand/retract passed. The integration fixture checked
bootstrap via the subscription snapshot, live updates, and reset. Launcher, wallpaper,
singleton, Rust tests, fmt, clippy, and the release build passed.

After a live expand/retract, the settled pill was sampled for ten seconds:

| Process | RSS | CPU observed | Context switches (all threads) |
|---|---:|---:|---:|
| daemon | 3,936 KiB | 0.0% | 0 |
| QuickShell | 424,580 KiB | 0.0% | 31 |

Both processes accumulated zero CPU ticks. QuickShell RSS includes driver and
render caches. This sample does not imply zero native wakeups. Shape and content effects
are disabled at rest, and there is no idle animation or polling. The fixed layer
surface is 360 × 236, including overshoot room. [Tuning](MOTION.md)

## Shorter island with independent feature widths (previous profile, 2026-12-02)

The idle pill is 168 × 28 and the expanded detail view is 280 × 92. Launcher and
wallpaper modes each use their own 320 px width token. The existing spring progress
drives the geometry, and the widest mode sets the fixed 328 × 204 native window capacity.
The shorter pill preserves the centered clock, full temperature reading, and battery icon.

Island and launcher render checks, the wallpaper state suite, and Rust fmt, clippy, and
tests passed. The native wallpaper fixture rendered at 320 px before its later Enter
activation check timed out. The running QuickShell reloaded and its compact render was
inspected on Wayland. A 10-second sample of the running desktop with the pill collapsed:

| Process | RSS | CPU observed | Context switches (all threads) |
|---|---:|---:|---:|
| daemon | 4,312 KiB | 0.0% | 0 |
| QuickShell | 411,764 KiB | 0.0% | 1 |

Thread IDs stayed stable during the sample. RSS includes Qt, driver memory, and live
caches. The width changes add no timers or idle animation.

## Wallpaper picker without footer controls (previous profile, 2026-12-01)

At the user's request, the visible filename and Set button are removed. The normal picker
is now 320 × 172, 24 px shorter, retaining the header and carousel. Empty height remains
100 px. A progress/error line adds 24 px only when needed. Centered-preview click and Enter
remain the application paths; accessibility tools retain image names. The native surface
capacity remains 328 × 204 for the largest status state. No timers or daemon behavior changed.

The native wallpaper harness passed compact height, conditional status height, Enter
activation, disabled previews, keyboard recovery, wrap motion, reduced motion, application
and unload regressions. Dark/light, empty/single, busy and error renders were inspected.
Fmt and clippy pass. `python3 tests/wallpaper_check.py --native --measure` recorded:

| State | Process | RSS | CPU observed | Context switches (all threads, 10 s) |
|---|---|---:|---:|---:|
| picker open | daemon | 4,096 KiB | 0.0% | 0 |
| picker open | qs | 403,392 KiB | 0.3% | 681 |
| collapsed | daemon | 4,096 KiB | 0.0% | 0 |
| collapsed | qs | 399,892 KiB | 0.1% | 189 |

These native fixture samples include the running desktop, Qt/driver activity and caches;
they are not an isolated zero-wakeup proof or a controlled comparison with the prior run.
Current captures are under `/tmp/sonnet-wallpaper-preview/` and use synthetic fixture images.

## Wallpaper carousel with footer controls (previous profile, 2026-12-01)

The same island now morphs to a 320 × 196 wallpaper picker, or 320 × 100 when empty.
Native layer bounds are 328 × 204 including padding, with the existing 4 px visible top
gap. Five fixed-size asynchronous previews are the maximum; hidden content unloads.
Catalog scans occur on opening, and application is explicit. No Rust dependencies, polling,
background watchers, autoplay or idle animation were added.

`python3 tests/wallpaper_check.py --native --measure` ran the real release daemon and QML
under Wayland/RHI with private HOME/XDG paths, synthetic images and a controlled helper.
After the complete interaction/error sequence, it measured two ten-second quiet windows:

| State | Process | RSS | CPU observed | Context switches (all threads) | Threads |
|---|---|---:|---:|---:|---:|
| picker open | daemon | 4,032 KiB (3.94 MiB) | 0.0% | 0 | 1 |
| picker open | qs | 400,900 KiB (391.50 MiB) | 0.0% | 45 | 19 |
| collapsed | daemon | 4,032 KiB (3.94 MiB) | 0.0% | 0 | 1 |
| collapsed | qs | 400,272 KiB (390.89 MiB) | 0.0% | 37 | 19 |

These are native fixture measurements in the running desktop, including Qt/driver memory
and caches after interactions. They are not cold-start costs or the older software fixture.
Both processes accumulated zero CPU ticks; native qs still had context switches, so this
does **not** prove zero wakeups. The single-thread daemon remains below the <10 MB target.
Clock minute boundaries remain expected activity; CPU resolution is described below.

The native test passed catalog filtering/symlink containment, escaped filenames, bounded
previews, empty/single cases, intermediate spring travel, forward/reverse wrap, reduced
motion, explicit apply, palette synchronization, helper/invalid-palette failure, duplicate
blocking, late-session completion and process-group cleanup. The software backend loads
images but does not render `ClippingRectangle` correctly on this host; its state checks are
not screenshot evidence. Real RHI captures were inspected instead, including dark/light,
empty/single, motion, error and the production island with an actual image.

Live Hyprland checks passed native shortcut dispatch, pointer drag, wheel, Left/Right and
Escape, with one connected QML client. Super+Shift+W is installed in the existing Lua binding
file and registered with modmask 65. The saved desktop wallpaper remained unchanged while
browsing. Actual desktop application was not invoked during verification; the full adapter
was tested against a private controlled helper. The installed external wallpaper pipeline
and its dependencies remain required; see [WALLPAPER.md](WALLPAPER.md).

Final fmt, clippy with warnings denied, 19 Rust tests (one benchmark ignored), release builds,
and island/launcher/singleton regressions pass. Release sizes: `sonnet` 1,668,664 bytes;
`sonnetd` 1,590,224 bytes. Accessibility names, selection and announcements are implemented;
screen-reader speech remains unverified. The finish reviewer scored the visible Set focus
border and capability-based disabled controls resolved (`ship` for those fixes). Native Tab
focus, disabled busy controls, re-enabling and keyboard recovery were verified in the final
fixture; `focus.png` and `busy.png` record those states.

## Narrower launcher (previous profile, 2026-12-01)

Launcher width now shares the expanded island's 320 px token, reduced from 400 px.
Content-fit heights, text sizes and motion are unchanged. The live panel reloaded and
Hyprland reports 328 × 200 including padding. Dark/light, one/two/three-result and error
captures were inspected; existing launcher, animation, keyboard, launch and reopen checks
pass, along with fmt and clippy.

The isolated software-rendered fixture measured two 10-second quiet windows:

| State | Process | RSS | CPU observed | Context switches |
|---|---|---:|---:|---:|
| launcher open | daemon | 4,064 KiB | 0.0% | 0 |
| launcher open | qs | 136,484 KiB | 0.0% | 0 |
| collapsed | daemon | 4,064 KiB | 0.0% | 2 |
| collapsed | qs | 136,508 KiB | 0.0% | 1 |

Clock activity remains expected. No timers or services changed.

## Launcher height fits results (previous profile, 2026-12-01)

The visible launcher now fits its returned rows: one/empty = 100 px, two = 136 px,
three = 172 px. Launch progress or errors add 20 px only when relevant. A native spring
tracks height changes and in-flight retargeting; reduced motion applies the target directly.
Its visible height is bounded by minimum content size and the native surface capacity.
No unused result slots or status space remain. The panel stays fixed at 408 × 200 including
padding (confirmed in live Hyprland), and the existing mask follows the visible pill.

The render/RPC proof now covers 0/1/2/3-result sizing, animated growth/shrink and reversal,
immediate reduced motion, error spacing and the maximum native bounds. Existing navigation,
activation, session reset and unload checks pass. The island/singleton regression checks,
fmt and clippy pass; the live shell reloaded and reports one connected QML client.
This is presentation-only: daemon state, wire protocol, Lua API and data services are unchanged.

`python3 tests/launcher_check.py --measure` recorded isolated software-rendered quiet windows:

| State | Process | RSS | CPU observed | Context switches (10 s) |
|---|---|---:|---:|---:|
| launcher open | daemon | 3,948 KiB | 0.0% | 0 |
| launcher open | qs | 132,316 KiB | 0.0% | 0 |
| collapsed | daemon | 3,948 KiB | 0.0% | 0 |
| collapsed | qs | 131,696 KiB | 0.0% | 0 |

The minute clock remains an expected wakeup outside quiet windows. No idle timer, shader,
layer cache or dependency was added. Current captures are under `/tmp/sonnet-launcher-preview/`.

## Compact launcher rows (previous profile, 2026-12-01)

App rows are reduced from 44 to 36 px and icons from 28 to 24 px. The keyboard instruction
footer is removed; the status line is visible only for launch progress/errors. Overall
launcher height is 184 px, down from 216 px. Fonts and event handling are unchanged.
Dark/light captures and the existing launcher render, search, launch, focus/reopen and
unload checks pass, along with fmt and clippy. The live shell reloaded successfully.

The isolated software-rendered fixture measured two 10-second quiet windows:

| State | Process | RSS | CPU observed | Context switches |
|---|---|---:|---:|---:|
| launcher open | daemon | 3,956 KiB | 0.0% | 0 |
| launcher open | qs | 128,516 KiB | 0.0% | 0 |
| collapsed | daemon | 3,956 KiB | 0.0% | 2 |
| collapsed | qs | 127,392 KiB | 0.0% | 1 |

Clock boundary activity remains expected. No timers or data services were added.

## Launcher typography alignment (previous profile, 2026-12-01)

Launcher type now references the island scale directly: 13 px search, 11 px app names,
10 px metadata, using SF Pro Display. This replaces the independent 16/13 px launcher
sizes. Geometry, motion, event handling and services are unchanged. Render/RPC/reopen
checks, fmt and clippy pass; dark/light and query captures were inspected.

`python3 tests/launcher_check.py --measure` measured the isolated software-rendered fixture:

| State | Process | RSS | CPU observed | Context switches (10 s) |
|---|---|---:|---:|---:|
| launcher open | daemon | 4,064 KiB | 0.0% | 2 |
| launcher open | qs | 131,992 KiB | 0.0% | 1 |
| collapsed | daemon | 4,064 KiB | 0.0% | 0 |
| collapsed | qs | 130,784 KiB | 0.0% | 0 |

The clock may cross a minute boundary; the open sample is not a zero-wakeup claim.
No timers or other runtime behavior were added. Current fixture captures remain under
`/tmp/sonnet-launcher-preview/`.

## Island launcher (previous profile, 2026-12-01)

Super+S now requests launcher mode through QuickShell's native Hyprland global shortcut.
The same island morphs to 400 × 216 and renders at most three results. App discovery,
matching, selection and activation are daemon-owned. XDG scans run only on opening; no
watcher, idle timer, ranking database or Rust dependency was added. One transient `gio`
handoff is reaped with a deadline. Hidden launcher content unloads after retraction.

The real Hyprland proof exercised the registered global shortcut, focused keyboard search,
arrow keys, Enter activating a harmless temporary desktop entry, automatic collapse,
Escape and rapid reopening with clean text and focus. The user's existing Super+S Rofi
binding was replaced in `~/.config/hypr/features/bindings/applications.lua` and activated
without a compositor reload. The previous binding is backed up at
`/tmp/sonnet-hypr-applications-before.lua`.

Final read-only live sample after keyboard interaction and settling:

| Process | Quiet window | RSS | CPU observed | Context switches | Threads |
|---|---:|---:|---:|---:|---:|
| sonnet daemon | 10.0001 s | 4,264 KiB (4.16 MiB) | 0.0% | 0 | 1 |
| qs | 10.0001 s | 367,520 KiB (358.91 MiB) | 0.0% | 0 | 19 |

Thread identities were stable during this sample. qs includes graphics-driver and reload
caches. Minute-boundary clock activity remains expected; this is a quiet-window result.
The daemon stays below its 10 MB baseline target.

`python3 tests/launcher_check.py --measure` also measured a private software-rendered fixture
after exercising real RPC, catalog filtering/overrides, typed search, three-row navigation,
invalid input, native GIO argument quoting, collapse, and reopening:

| State | Process | RSS | CPU observed | Context switches (10 s) |
|---|---|---:|---:|---:|
| launcher open | daemon | 3,984 KiB | 0.0% | 0 |
| launcher open | qs | 134,448 KiB | 0.0% | 0 |
| collapsed | daemon | 3,984 KiB | 0.0% | 0 |
| collapsed | qs | 132,152 KiB | 0.0% | 0 |

Native component and singleton regression checks passed. `cargo test --offline` passed
18 tests with one manual benchmark ignored. Formatting and Clippy checks passed.
Screen-reader speech was not independently tested.

## Supplied SVG icons (previous profile)

The cloud and three battery variants now use the supplied `assets/` SVGs. A shared native
Image renderer applies Theme colors to in-memory SVG data, with fixed source sizes and no
shader, layer cache, timer or background animation. The normal battery retains a proportional
charge fill. The source assets are unchanged. The 208 × 28 pill and 4 px top gap are retained.

Native captures cover dark/light palettes, charge fill, empty/full, charging and unavailable
states. Existing motion, reversal, lazy unload, reduced-motion and singleton checks pass.
`cargo test --offline` passes (17 tests, one manual benchmark ignored); fmt and clippy with
warnings denied pass. The live configuration reload completed, and status reports one QML
client connected.

A read-only 10.0001-second sample of the existing live processes after hot reload:

| Process | RSS | CPU observed | All-thread context-switch delta | Threads |
|---|---:|---:|---:|---:|
| sonnet daemon | 3,856 KiB (3.77 MiB) | 0.0% | 2 | 1 |
| qs | 386,196 KiB (377.14 MiB) | 0.1% | 38 | 15 |

The thread identities were stable across this sample. The daemon accumulated zero CPU ticks;
qs accumulated one. This is the running desktop with graphics/hot-reload caches and possible
clock/input activity, not an isolated zero-wakeup proof. No idle timers were added.
Fixtures are under `/tmp/sonnet-assets-preview/`.

The isolated software-rendered fixture measured 134,100 KiB (130.96 MiB), 0.0% CPU and zero
all-thread context switches over 10.0001 seconds after the state sequence, with eight Qt
threads. This verifies the supplied-icon renderer stays idle when its inputs do not change;
its software-rendered RSS is not directly comparable to the live graphics session.

## Top-edge spacing (previous profile)

The visible top gap is reduced from 12 px to 4 px. The live Hyprland layer reports y=0,
and the island sits at y=4 within that fixed window, confirming a total 4 px screen-edge gap.
The preview harness now uses the same top-gap token instead of an unrelated 32 px framing
offset. Native render/motion checks, fmt and clippy pass. No timers or data services changed.

A read-only 10.0001-second sample of the running processes:

| Process | RSS | CPU observed | All-thread context-switch delta |
|---|---:|---:|---:|
| sonnet daemon | 3,856 KiB | 0.0% | 2 |
| qs | 361,852 KiB | 0.0% | 22 |

Both processes accumulated zero CPU ticks. Context switches can include clock updates and
desktop/input activity; this is not a zero-wakeup claim. Preview fixtures are under
`/tmp/sonnet-top-gap-preview/`.

## Narrower idle pill (previous profile)

The compact width is now 208 × 28 logical pixels, reduced from 232 px. The expanded
320 × 92 view, SF Pro Display scale, and native spring parameters are unchanged.
The native render/reversal/reduced-motion/narrow-state checks, fmt and clippy all pass.
No timers, dependencies or data-service changes were added.

A read-only 10.0004-second sample of the existing live processes after QML hot reload:

| Process | RSS | CPU observed | All-thread context-switch delta |
|---|---:|---:|---:|
| sonnet daemon | 3,856 KiB | 0.0% | 0 |
| qs | 367,464 KiB | 0.0% | 0 |

The qs number includes graphics-driver and hot-reload caches. Both processes accumulated
zero CPU ticks in this quiet sample; minute-boundary clock updates remain expected.
The current preview fixtures are under `/tmp/sonnet-narrow-preview/`.

## Compact SF Pro Display refinement (previous profile)

The user requested a shorter, thinner island and SF Pro Display. The shared token profile is
now 232 × 28 compact and 320 × 92 expanded, with 12 px insets, a 16 px cloud and 20 × 10
battery. Typography is SF Pro Display at 13/11/10 px. Regular, Medium and Semibold were
installed as user fonts from Apple's official SF Pro package, with its license retained.
No font binaries or extraction tools were added to the repository. Fontconfig resolves all
three real weights; after reloading the existing Sonnet QuickShell instance, its live process
maps the SF Pro Display Medium and Semibold files used by the idle header.

Native component checks passed for dark/light palettes, compact/expanded/narrow states,
in-flight reversal, lazy unloading and reduced motion. The native singleton check, clippy
with warnings denied, and fmt check also pass. The isolated type review returned `ship` for
this compact/type scope. The daemon, protocol, data services and animation parameters were
not changed.

A read-only 10.0001-second sample of the actual running desktop processes after the reload:

| Process | RSS | CPU observed | All-thread context-switch delta | Threads |
|---|---:|---:|---:|---:|
| sonnet daemon (live) | 3,856 KiB (3.77 MiB) | 0.0% | 0 | 1 |
| qs (live) | 331,304 KiB (323.54 MiB) | 0.0% | 0 | 14 |

This is a live hardware-backed session, not the offscreen fixture. Qt/graphics-driver memory
and caches are included in qs RSS; it is not comparable to the software-rendered fixture
below. The daemon uses one thread and meets the <10 MB baseline target in this sample. Both
processes accumulated zero CPU ticks during this quiet window. The normal minute boundary
can still wake the clock; this sample does not claim zero wakeups across a clock update.

The separate offscreen fixture measured 106,432 KiB (103.94 MiB), 0 CPU ticks and 0 context
switches over 10.0004 seconds, using four Qt threads. Screenshots are under
`/tmp/sonnet-compact-sf-preview/`; readings in them remain explicit test fixtures.
The prior measurements and environment restrictions below are historical; the current
session permits native socket access and live process observation.

## Island v1: original verification

The current phase adds the requested visible island. The foundation measurements below are
retained as a historical baseline, not a measurement of the new UI.

`python3 tests/island_check.py --measure` rendered the real component through Qt's offscreen
software backend. Five fixture captures cover compact, in-flight reversal, expanded, light
palette, and narrow/unavailable states. Readings are explicitly synthetic in the test harness.
The test asserts reversal while the spring is in flight, no position snap, settling, lazy
unload after closing, immediate reduced-motion geometry, width constraint and intent signal.

| Process / scope | Quiet window | RSS | CPU ticks | All-thread context-switch delta |
|---|---:|---:|---:|---:|
| qs, real island with fixture data after interactions, offscreen software rendering | 10.0003 s | 108,544 KiB (106 MiB) | 0 | 0 |
| sonnetd with live island data services | unavailable | unavailable | unavailable | unavailable |

The qs sample includes Qt, scenegraph setup, shape/font caches, five screenshots and both
palettes. It is not a live Wayland/IPC or cold-start comparison. Four Qt threads remained.
The actual clock is expected to update once per minute; a ten-second quiet sample does not
prove there will be no clock wakeup at a minute boundary.

17 Rust tests pass (the manual profile benchmark remains opt-in), along with clippy, fmt,
and release builds. Tests also cover timerfd startup/stop and minute deadlines, display-ready local time,
validated kernel-event filtering, battery availability/percent validation, bounded weather
decoding, domain-owned toggle/change-only glance publishing, monitor-failure availability, and the additive subscription
snapshot. In-memory IPC and native QML singleton tests cover the new wire/data binding path.
There are no new Rust dependencies. Weather adds only transient, bounded curl children on
startup/demand; battery uses a single native netlink descriptor and clock one timerfd.

The environment still denies real Unix/netlink binding and exposes no Wayland compositor.
A direct weather request failed DNS resolution (`Could not resolve host:
geocoding-api.open-meteo.com`). Therefore live weather, live battery events, the actual layer
surface/input mask/keyboard focus and full daemon RSS remain unverified. Native timerfd itself
is exercised successfully. The actual island is validated in an ordinary offscreen Qt window,
not by claiming that a PanelWindow loaded here.

Reproduce component proof and full host acceptance:

```sh
python3 tests/island_check.py --measure
python3 tests/qml_check.py
cargo test
cargo clippy --all-targets -- -D warnings
cargo fmt --check
cargo build --release --bins
python3 tests/acceptance.py --qml --wal-image /absolute/path/to/image
```

The selected opt-level 3 release binaries are 1,502,336 bytes (`sonnet`)
and 1,424,088 bytes (`sonnetd`), including the new data services.

The real host must provide curl/DNS, power-supply uevents and a Hyprland/Wayland session.
The image files under `/tmp/sonnet-island-preview/` are preview fixtures, not live readings.

## Foundation baseline (previous phase)

## Idle results

| Process / scope | Window | RSS | CPU observed | Context-switch delta, all threads |
|---|---:|---:|---:|---:|
| sonnetd / `sonnet daemon` | unavailable | unavailable | unavailable | unavailable |
| qs: disconnected singleton harness, offscreen, no PanelWindow | 10.000 s | 87,232 KiB (85.19 MiB) | 0.0% (0 CPU ticks) | 0 |

The daemon failed before entering its loop: `sonnet: Operation not permitted (os error 1)`.
A direct Python Unix-socket bind probe failed with the same EPERM. Therefore the <10 MB daemon
RSS target, idle CPU and daemon wakeups are **unverified**, not zero and not passed.

The QML number comes from `python3 tests/qml_check.py --measure`. It copies the real core
singletons into a temporary shell, injects a subscription snapshot and island event, checks
Theme/Tokens/event bindings, and waits idle with no daemon connection. No PanelWindow is
instantiated. The log contains `SONNET_QML_FOUNDATION_PASS` and `Configuration Loaded`;
QuickShell's own IPC server and the Sonnet connection report the expected socket-access
failures under the sandbox. There are no ReferenceError/TypeError or singleton load failures.
This process had four Qt threads. A separate run measured 87,268 KiB with the same zero
CPU ticks/context-switch delta. Qt's baseline is included in RSS.

Measurements read `/proc/PID/stat`, `/proc/PID/status` and every task's status before/after
the quiet window. CPU uses the actual `SC_CLK_TCK` value and elapsed monotonic time.
At 100 Hz and 10 seconds, one tick is about 0.1% CPU; observed zero is limited by that
resolution. Context switches are a wakeup proxy, not a hardware wakeup counter or a proof
about every possible session. No script timers or intervals were registered in this sample.

The QuickShell MCP runtime tool also reported a running session, but its live tree returned
`No instance found` and its profile returned 0 KiB RSS. That sample is invalid and excluded.
The tracked session was stopped. The native local `/proc` sample above is the reported result.

## Release profile comparison

Both builds use fat LTO, one codegen unit, stripping and panic unwinding. Direct dependencies
have default features disabled. Executables were rebuilt from the same foundation sources.

| opt-level | sonnet bytes | sonnetd bytes | Median JSON → Lua IPC handler → JSON cost |
|---|---:|---:|---:|
| `z` | 1,047,728 | 996,072 | 2,654 ns/call |
| `3` (selected) | 1,383,504 | 1,305,160 | 1,461 ns/call |

The benchmark serializes and decodes an `example.add(21,21)` request, dispatches it through
Router and a real Lua handler, then serializes and decodes the correlated response.
It measures five batches of 10,000 calls and reports median elapsed nanoseconds per call.
The final sequential rerun followed completed builds (no competing compiler processes).
Samples: `3` = [1414, 1426, 1461, 1481, 1493]; `z` = [2575, 2611, 2654, 2659, 2693].
It excludes socket/kernel and QML costs and does not measure idle resource use.

`3` reduced measured call cost by about 45%, at approximately 302 KiB extra daemon executable
size and 328 KiB extra CLI size. Speeds were not equal, so `3` is retained to reduce active
CPU overhead. The unwind strategy preserves mlua's Rust-panic containment; abort would bypass
it. Ordinary Lua errors are returned as errors, not Rust panics.

```sh
cargo build --release --bins
cargo test --release --test foundation release_profile_workload -- --ignored --nocapture
CARGO_PROFILE_RELEASE_OPT_LEVEL=z CARGO_TARGET_DIR=/tmp/sonnet-opt-z cargo build --release --bins
CARGO_PROFILE_RELEASE_OPT_LEVEL=z CARGO_TARGET_DIR=/tmp/sonnet-opt-z cargo test --release --test foundation release_profile_workload -- --ignored --nocapture
```

## Verification completed

- `cargo test`: 9 tests passed; the one manual profile benchmark is ignored by default and
  was run separately for both release profiles.
- `cargo clippy --all-targets -- -D warnings`, `cargo fmt --check`, and release builds passed.
- Protocol tests preserve null successes and enforce strict request fields.
- Core tests cover change-only island transitions and text/accent contrast on every background.
- In-memory connection tests run the production read/write loop: subscriptions, snapshots,
  QML accounting, pushes during partial reads, invalid subscriptions, malformed input,
  protocol versions, and oversized-frame disconnection.
- Real inotify tests cover missing directories, atomic replacement, duplicate suppression,
  invalid-palette preservation and directory deletion/recovery.
- Lua tests cover registration/listing/calls, sandbox globals, traceback propagation, infinite
  loops, heap exhaustion, cycle rejection, reload cleanup, timers/intervals, callback errors,
  notification events and child exit events.
- CLI help/version, usage errors, absent-runtime diagnostics, invalid UTF-8 handling,
  and bash completion syntax passed.
- The real QML parser passed singleton token/theme bindings and event dispatch offscreen.
  Official QuickShell 0.3.2 references were checked using its MCP. The heuristic validator
  reported zero errors, with false warnings on custom/inherited/attached APIs.

## Acceptance still blocked

- `sonnet daemon` / `sonnetd` binding a real socket, including stale-socket and duplicate-daemon
  behavior, cannot run here because bind is denied. The in-memory loop proof does not test bind.
- `qs -p shell/` cannot load its PanelWindow under Qt offscreen (`No PanelWindow backend loaded`).
  WAYLAND_DISPLAY, DISPLAY and HYPRLAND_INSTANCE_SIGNATURE are not exposed. No real QML handshake,
  server-push delivery, reconnect or namespace behavior is claimed.
- Live `wal -i <image>` → daemon → Theme.qml was not executed. Native file replacement and
  semantic change propagation are tested separately, and QML binding changes are tested with
  injected protocol messages. Actual end-to-end pywal extraction remains unverified.
- Seven requested commits could not be created: `.git` is an empty read-only mount;
  `git init` fails with `Read-only file system`.

Run on an unrestricted host in the actual Hyprland session:

```sh
cargo build --release --bins
python3 tests/acceptance.py --qml --wal-image /absolute/path/to/image --seconds 10
```

The runner starts only its own test processes and private Sonnet paths, verifies real CLI/IPC,
subscriptions, QML connection counts, island/theme receipt and actual Theme.qml accent logging,
then kills/restarts its daemon to verify stale-socket cleanup and filesystem-driven reconnect.
It records daemon and qs RSS/CPU/context-switch deltas as JSON and cleans up those processes.
Its Wayland display is resolved to the original absolute compositor socket before isolating
XDG_RUNTIME_DIR, as documented by the [Wayland client API](https://wayland.freedesktop.org/docs/html/apb.html).
The optional real pywal CLI uses a private cache and `-n -s -t -e` to skip wallpaper, terminal,
TTY and application reload effects; pywal may initialize its normal user template directory.
Use the resulting JSON to record full-session measurements here. No performance target should
be marked achieved until that unrestricted measurement exists.

## Recorder island verification on Void Linux

Hyprland 0.56.2, QuickShell 0.3.2, GPU Screen Recorder 5.12.5. In a
20-second live-session idle sample after hiding the recorder, the full
QuickShell process used 393.61 MiB RSS and 0.00% CPU. The release Sonnet daemon
used 5.95 MiB RSS and 0.00% CPU. The processes had seven and two voluntary
context switches respectively. RSS is process-wide and includes the already
running shell's Qt/graphics allocations. Frame rate during animation was outside this sample.

The recorder layer mapped as a 560 × 560 overlay on the island's output.
Hyprland's monitor reservations remained identical before and after mapping,
and the recorder layer disappeared after despawn. Preview and settings loaded
in QuickShell. A real, controlled 384 × 132 region capture produced a playable
H.264 MP4. Pixel sampling confirmed the recorder pill was present in the
decoded recording. Pause froze the onscreen timer, resume continued capture,
and Stop produced the saved-path notification.

Startup after a forced QuickShell crash removed the tagged recorder and its
tracked KMS helper. The interrupted MP4 lacked its final index. Capture tests
used a synthetic backdrop and predetermined region coordinates with audio
disabled.

After moving the recorder to the Dynamic Island springs, a second 20-second
live-session sample with the recorder hidden measured 5.95 MiB RSS for the
daemon and 391.24 MiB for QuickShell. Both measured 0.00% CPU and zero voluntary
context switches. Bounded frame checks verified the fixed top edge, the
content fade before retraction, rapid reversal, preview pause and resume,
and layer removal with reduced motion enabled.

With the slimmer pill and shared water-drop track, bounded Wayland frame
checks confirmed a 28 px resting height, an indicator about 15 px from the
recording pill's left edge, reversal during the drop, and layer removal on
close. The wallpaper state suite passed with the shared track. A 20-second
idle sample with the recorder hidden measured 5.98 MiB RSS for the daemon and
373.74 MiB for QuickShell. Both measured 0.00% CPU and zero voluntary context
switches.

The recorder sizing check on Wayland measured a 16 px width difference
between the resting pills and a 6 px vertical gap. In a 10-second sample
immediately after restarting the live daemon, the daemon measured 6.35 MiB
RSS and 0.00% CPU, and QuickShell measured 394.59 MiB RSS and 3.20% CPU.
That sample includes post-restart activity.

Qt render-loop logging reproduced a change in animation pacing when the
recorder mapped a second window. With the default Qt driver, the scene graph
switched from display-synchronized animation to a system timer and logged
`exposedWindows=2`. Sonnet now defaults to Qt's elapsed-time driver through
its QuickShell launch pragma. A Wayland run verified the same driver with
one and two windows and no timer switch. The native island motion test passed.
A 10-second live idle sample after restarting QuickShell measured 6.61 MiB RSS
for the daemon and 367.02 MiB for QuickShell, with 0.00% CPU for both.

The 60 Hz eDP-1 trace recorded a median interval of about 16.7 ms between
Wayland commits during the details morph. With the recorder open, the same
two-run test reached 90% of the target width in about 185 ms before the
spring retune and 156 ms after. The native motion fixture measured 3.2%
width overshoot and 4.0% height overshoot and passed in-flight reversal.
A 10-second settled idle sample on eDP-1 measured 6.29 MiB RSS for the daemon
and 427.20 MiB for QuickShell, both at 0.00% CPU.

On eDP-1, the recorder's settled close went from 1,099 ms to 830 ms after
overlapping the control fade and shape shrink and speeding up the return
drop. The matching opening took 974 ms. Quick reversals and reduced-motion
dismissal passed. With the recorder hidden, an eight-second sample measured
6.38 MiB RSS for the daemon and 431.86 MiB for QuickShell, with 0.00% CPU
for both.

The CLI and IPC acceptance run used a private daemon socket and a QuickShell
client on Wayland. It verified CLI event streaming and Lua completion, pywal
file replacement, and QML reconnection after restarting the daemon. The
eight-second idle sample recorded 5,808 KiB for the daemon and 366,644 KiB for
QuickShell, with 0.00% CPU for both. The test used a palette fixture for the
live theme update. The deferred-reply test delivered an island event while a
handler was waiting and retained the connection after an oversized reply.

### App dock

Measured on Hyprland 0.56.2 and QuickShell 0.3.2 with four running apps
and the dock collapsed on HDMI-A-1. These values are total process RSS
and CPU, including the rest of the shell.

| Process | Quiet window | RSS | CPU observed | Context switch delta |
|---|---:|---:|---:|---:|
| Sonnet release daemon | 8 s | 7,016 KiB | 0.00% | 0 |
| QuickShell | 8 s | 437,668 KiB | 0.00% | 1 |

The native test verified that disabling the dock removes its layer surface.
The collapsed dock has no periodic refresh or animation. Its app refresh
is triggered by settings changes and Hyprland events.

After enabling drag-out for running apps, the live Hyprland test dragged all
four running icons into the app grid, kept their windows open, and restored
the original dock. A subsequent eight-second collapsed sample measured
6,892 KiB for the daemon and 436,372 KiB for QuickShell, both at 0.00% CPU.

After compacting the workspace overview and retaining dock tiles by app ID,
an eight-second sample with the overview closed and the dock collapsed
measured 6,864 KiB for the daemon and 475,880 KiB for QuickShell. Both
processes recorded 0.00% CPU and zero context switches in this sample.
The QuickShell RSS includes caches from opening the workspace overview
and exercising dock drag and drop.

After separating dock click and drop handling, an eight-second collapsed
sample recorded 6,884 KiB for the daemon and 486,064 KiB for QuickShell.
Both recorded 0.00% CPU and zero context switches during the sample.

After routing the compact island click to Control Center, native click and
Super+T both opened the same panel. The motion fixture passed against the
Control Center shape. An eight-second collapsed sample measured 6,840 KiB
for the daemon and 433,476 KiB for QuickShell, with 0.00% CPU and zero context
switches in both processes.

Native Wayland tests verified the dock click hop and saved PNGs for area,
window, and fullscreen captures while sampling the shared shutter. The
reduced-motion test saved an area capture with the outline pulse and
launched the test app with no hop. An eight-second live idle sample recorded
7,188 KiB for the daemon and 419,332 KiB for QuickShell, with 0.00% CPU and
zero context switches in both processes.

After restoring the island's original corner animation and rounding the
launcher progress bar, the launcher and island render fixtures passed.
The dock persistence fixture verified that a removed running app stayed
hidden across a daemon restart and returned after pinning it again.
An eight-second live idle sample measured 6,644 KiB for the daemon and
295,292 KiB for QuickShell, both at 0.00% CPU with zero context switches.

Native Hyprland input verified the expanded island's page navigation.
An isolated MPRIS player verified metadata, artwork, playback progress,
seeking, transport commands, and unloading the media pane. An eight-second
collapsed sample measured 6,956 KiB for the daemon and 365,336 KiB for
QuickShell. Both recorded 0.00% CPU and zero context switches.

After the Media polish, the render fixture verified all three supplied
footer SVGs, press and release animations, and media pane unloading.
An eight-second live sample with the island collapsed measured 6,956 KiB
for the daemon and 381,964 KiB for QuickShell, both at 0.00% measured CPU.
The daemon recorded zero context switches and QuickShell recorded 14.

The Media seek wave animates a single vector strip only during visible
playback and unloads after pausing. The MPRIS fixture verified moving
frames, seeking, pausing, and the flat reduced-motion track. An eight-second
live sample with the island collapsed measured 6,956 KiB for the daemon
and 368,372 KiB for QuickShell, both at 0.00% measured CPU.

After rounding the wave's moving ends, the playback fixture verified the
animated and paused states. An eight-second collapsed sample measured
6,956 KiB for the daemon and 358,008 KiB for QuickShell, both at 0.00% CPU.

The Now Playing fixture verified the compact card, transport controls,
return to the clock on pause, menu and workspace priority, and reduced
motion. An eight-second live sample with playback stopped recorded
6,956 KiB for the daemon and 354,424 KiB for QuickShell, both at 0.00%
CPU and zero context switches.

The notification fixture verified retention after banner expiry, dismissal
of expired cards, and expiry of transient notifications. In a ten-second
collapsed sample, the daemon used 7,228 KiB and QuickShell used 177,332 KiB.
Both recorded 0.00% CPU and zero context switches.

The slimmer Now Playing pill measured 200 × 42 logical pixels next to
the 168 × 28 clock in the render fixture. An eight-second live sample with
playback stopped recorded 6,956 KiB for the daemon and 366,312 KiB for
QuickShell, both at 0.00% CPU and zero context switches.

The Island settings fixture verified that disabling the workspace indicator
dismisses active feedback and suppresses subsequent updates. After loading
the new setting, an eight-second idle sample measured 6,976 KiB for the
daemon and 373,416 KiB for QuickShell, both at 0.00% CPU.

The lyrics fixture verified the artwork transition, timed following after a
seek, reduced motion, equal expanded page heights, and a real LRCLIB lookup.
An eight-second live idle sample recorded 6,712 KiB for the daemon and
369,352 KiB for QuickShell, both at 0.00% CPU.

The lyrics motion fixture verified the word reveal and nearby-line blur on
Wayland, plus the reduced-motion fallback. After leaving lyrics and
pausing playback, an eight-second offscreen sample measured 6,676 KiB
for the daemon and 198,104 KiB for QuickShell. Both recorded 0.00% CPU
and zero context switches.

The Control Center fixture confirmed the original section spacing and two
notification cards fitting at the shared expanded height. In a ten-second
collapsed fixture sample, the daemon used 6,660 KiB and QuickShell used
169,620 KiB. Both recorded 0.00% CPU and zero context switches.

The Media backdrop uses a 64 × 64 artwork texture. The Wayland fixture
verified the 68 × 68 foreground cover and confirmed that the backdrop
stays unloaded in Now Playing. In an eight-second collapsed offscreen
sample, the daemon used 6,364 KiB and QuickShell used 198,152 KiB.
Both recorded 0.00% CPU.

After clipping the Media backdrop to the player card, the Wayland fixture
measured a 220 px backdrop inside the 472 px expanded island and checked
alignment during the lyrics transition. In an eight-second collapsed
offscreen sample, the daemon used 6,500 KiB and QuickShell used 190,960 KiB.
Both recorded 0.00% CPU.

The top-aligned Media fixture verified an 8 px gap between the player
card and the separate bottom actions. Opening Lyrics expands that space,
and closing it restores the compact height. An eight-second collapsed
fixture sample measured 6,376 KiB for the daemon and 202,140 KiB for
QuickShell, both at 0.00% CPU.

The lyrics fixture verified a 20 px line gap, dimmed surrounding lyrics,
and the lyric viewport above the player on Wayland. An eight-second
collapsed fixture sample measured 6,540 KiB for the daemon and 200,332 KiB
for QuickShell, both at 0.00% CPU.

The lyrics retry fixtures verified a delayed success, a transient HTTP
failure, and retry from the lyrics panel after both attempts fail. An
eight-second collapsed fixture sample measured 6,580 KiB for the daemon
and 198,164 KiB for QuickShell, both at 0.00% CPU.

A multiline browser-caption fixture verified single-line metadata and
transport controls fitting inside both media layouts. In an eight-second
collapsed sample, the daemon used 6,520 KiB and QuickShell used 192,896 KiB.
Both recorded 0.00% CPU.

The Personal dashboard fixture exercised calendar navigation, the focus
timer across page changes, and reduced motion. An eight-second collapsed
sample measured 6,184 KiB for the daemon and 155,332 KiB for QuickShell.
Both recorded 0.00% CPU and zero context switches.

The Media queue fixture verified ordering, track selection, refresh after
playback changes, and unload on close, including reduced motion. An
eight-second collapsed sample measured 7,000 KiB for the daemon and
199,080 KiB for QuickShell. Both recorded 0.00% CPU and zero context switches.

The Visualizer fixture verified that two input frequencies light different
bands, Space toggles playback on Wayland, and pausing or switching details
releases the monitor. In an eight-second collapsed fixture sample, the
daemon used 6,972 KiB and QuickShell used 194,592 KiB. Both recorded 0.00%
CPU and zero context switches.

The direct area capture fixture compared a saved PNG with the open Control
Center and verified that capture and cancellation both leave the page open.
In an eight-second collapsed Wayland fixture sample, the daemon used 7,300
KiB and QuickShell used 414,012 KiB. Both recorded 0.00% CPU. QuickShell
recorded zero context switches.

After raising the selection overlay above the island, the same Wayland
fixture verified the layer order and saved image. An eight-second collapsed
sample used 7,088 KiB for the daemon and 394,460 KiB for QuickShell, with
0.00% CPU for both. The live text and image clipboard watchers used 1,772
and 1,872 KiB respectively, with 0.00% CPU and zero context switches over
eight seconds.

The wallpaper regression fixture after the navigation audio change measured
6,704 KiB for the daemon and 196,812 KiB for QuickShell in a ten-second
collapsed sample. Both recorded 0.00% CPU and zero context switches.

The Control Center notification fixture sampled the settled panel for ten
seconds at 6,932 KiB for the daemon and 169,436 KiB for QuickShell. With the
island collapsed, QuickShell used 169,180 KiB. Both recorded 0.00% CPU in
both states. The open panel recorded zero context switches for QuickShell.

After testing GameMode on and off against Feral GameMode, an eight-second
live collapsed sample measured 6,912 KiB and 0.00% CPU for the daemon and
319,996 KiB and 0.37% CPU for QuickShell. The provider queries only on
Control Center refreshes and has no background poll.

The Audio Mixer fixture verified that closing the pane releases its audio
subscription. Over ten seconds with Control Center open and the mixer closed,
the daemon used 7,316 KiB and QuickShell used 171,324 KiB. Collapsed QuickShell
used 171,200 KiB. Both processes recorded 0.00% CPU in both samples.

With the Audio Mixer transition enabled, the Control Center fixture measured
7,208 KiB for the daemon and 174,628 KiB for QuickShell over ten seconds at
rest. Collapsed QuickShell used 174,152 KiB. Both processes recorded 0.00%
CPU in both samples.

The Wayland widget fixture verified a persisted Clock and Music Player with the
editor collapsed. Over eight seconds the daemon used 6,788 KiB and QuickShell
used 428,348 KiB. Both recorded 0.00% CPU, with zero context switches for
QuickShell.

After adding the widget toolbar morph and shared-size previews, an eight-second
collapsed Wayland sample measured 6,988 KiB for the daemon and 429,944 KiB
for QuickShell. Both recorded 0.00% CPU. QuickShell recorded zero context
switches.

With separate widget edit and drag layers, the eight-second collapsed
Wayland fixture measured 6,992 KiB for the daemon and 445,408 KiB for
QuickShell. Both recorded 0.00% CPU. QuickShell recorded zero context
switches.

After fixing input routing across the Widget Editor surfaces, an eight-second
collapsed Wayland fixture measured 6,984 KiB for the daemon and 427,924 KiB for
QuickShell. Both recorded 0.00% CPU, and QuickShell recorded zero context
switches.

With the Material 3 Expressive-inspired cards, the eight-second collapsed
Wayland fixture recorded 6,484 KiB for the daemon and 435,148 KiB for
QuickShell. Both recorded 0.00% CPU. The redesigned cards use the existing
clock, weather, and spectrum feeds.

With the shared island background and two-tone clock numerals, the
eight-second collapsed Wayland fixture measured 6,504 KiB for the daemon and
430,668 KiB for QuickShell. Both recorded 0.00% CPU.

With the outlined clock digits, the eight-second collapsed Wayland fixture
measured 6,480 KiB for the daemon and 441,924 KiB for QuickShell. Both recorded
0.00% CPU.

With the clock's soft shadow, two eight-second collapsed Wayland runs measured
6,336–6,436 KiB for the daemon and 441,260–441,636 KiB for QuickShell. Daemon
CPU was 0.00% and QuickShell CPU was 0.00–0.12%.

With responsive widget layouts, the eight-second collapsed Wayland fixture
measured 6,472 KiB for the daemon and 439,856 KiB for QuickShell. Both
recorded 0.00% CPU.

With a Lyrics widget placed and no media playing, the eight-second collapsed
Wayland fixture measured 6,932 KiB for the daemon and 453,932 KiB for
QuickShell. Both recorded 0.00% CPU.

With the desktop Lyrics restyle and bundled Nunito Black, the same idle
fixture measured 6,876 KiB for the daemon and 442,012 KiB for QuickShell.
Both recorded 0.00% CPU over eight seconds.

With the alternating lyric colors and eased word motion, the idle fixture
measured 7,092 KiB for the daemon and 441,940 KiB for QuickShell. Both
recorded 0.00% CPU over eight seconds.

With the lyric color wipe, the eight-second idle fixture measured 6,728 KiB
for the daemon and 448,136 KiB for QuickShell, at 0.00% and 0.12% CPU
respectively.

With the three Lyrics styles and transparent edge fading, the eight-second
idle widget fixture measured 6,884 KiB for the daemon and 463,616 KiB for
QuickShell. Both recorded 0.00% CPU.

The expressive widget redesign passed the Wayland library, drop, resize, undo,
removal, and persistence fixture. An eight-second collapsed sample with Clock,
Music Player, and Lyrics placed measured 6,476 KiB for the daemon and
444,772 KiB for QuickShell. Both recorded 0.00% CPU. All six redesigned cards
were also rendered in light and dark palettes at default, portrait, and wide
sizes with fixture weather, load, memory, MPRIS, and spectrum data. The MPRIS
fixture received a Pause action from the Music Player widget.

The desktop visualizer was measured on the laptop display with default Bars
settings at 1600 × 320 and a 60 FPS cap. The active sample ran for eight
seconds with changing tones through the real PipeWire monitor. The silent
sample ran for five seconds after the visualizer settled. CPU percentages
are relative to one logical core. GPU percentages come from Intel DRM
render-engine time per process.

| Process | Active CPU | Active GPU | Silent CPU | Silent GPU |
| --- | ---: | ---: | ---: | ---: |
| Sonnet daemon | 0.38% | — | 0.20% | — |
| QuickShell | 26.22% | 9.34% | 0.00% | 0.00% |
| `parec` | 0.25% | — | 0.20% | — |
| Hyprland | 11.24% | 35.32% | 2.60% | 12.93% |

Hyprland figures include the rest of the running session. The visualizer
stops drawing during silence and releases its monitor subscription when
disabled or covered by fullscreen.

After keeping the Widget Editor canvas below apps, the eight-second
collapsed Wayland fixture measured 7,060 KiB for the daemon and 437,532 KiB
for QuickShell. Both recorded 0.00% CPU.

Two eight-second installed-profile runs in nested Void Hyprland, with
System Health closed and wallpaper motion settled, measured 7,380–7,540 KiB
RSS and 0.00% CPU for the daemon. QuickShell used 401,360–409,180 KiB RSS and
1.12–5.87% CPU. The nested compositor's display and background workloads
differ from the isolated widget fixtures above. System Health runs its
probes only when opened or refreshed.

With the macOS Xcursor profile installed, an eight-second nested session
sample measured 7,400 KiB RSS and 0.00% CPU for the daemon, and 399,536 KiB
RSS and 1.37% CPU for QuickShell.

An eight-second nested Hyprland sample after exercising the Keybinds page
measured 7,408 KiB RSS and 0.00% CPU for the daemon, and 397,996 KiB RSS and
0.00% CPU for QuickShell. Binding queries are on demand.

After adding widget drop and resize settling, the eight-second idle widget
fixture measured 6,984 KiB for the daemon and 454,944 KiB for QuickShell.
Both recorded 0.00% CPU. The drop animation only runs on release.
In nested Hyprland at 60 Hz, Area, Window, and Fullscreen each showed
11 intermediate island width samples over a roughly 480 ms retract before
saving. Direct Area kept the Control Center open and Reduced Motion saved
without a spatial retract. The width sample count measures intermediate
geometry changes.

After first-run onboarding was dismissed in a two-output nested Hyprland
fixture, an eight-second idle sample measured 7,116 KiB RSS for the daemon
and 377,636 KiB for QuickShell. Both recorded 0.00% CPU. The test checked that
the onboarding layer surfaces were gone. The animation watchdog is armed
only during the intro.

After the onboarding handoff and setup polish, an eight-second idle
sample in nested Hyprland measured 7,312 KiB RSS for the daemon and
371,560 KiB for QuickShell, both at 0.00% CPU. Five sampled frames across
the end of the rise and start of the reveal retained the island silhouette.

## Clipboard capture and weather opt-out

An isolated debug daemon used 12,128 KiB RSS with clipboard capture and online
weather disabled. The existing QuickShell session used 350,096 KiB RSS. Each
recorded zero CPU ticks over a five-second sample. The isolated IPC check also
verified that disabling capture reaped both watcher children and disabling
weather cancelled the active request.

## Battery & Power (2026-12-17)

The Control Center fixture ran the release daemon with QuickShell software
rendering on Void. It opened the battery panel, switched to Power saver,
checked a refused change and an unavailable provider, then verified that the
panel unloaded on Back. Ten-second settled samples reported the following RSS
and CPU:

| State | Daemon RSS | QuickShell RSS | Daemon CPU | QuickShell CPU |
|---|---:|---:|---:|---:|
| Battery & Power open | 7,340 KiB | 173,440 KiB | 0.0% | 0.0% |
| Control Center open | 7,416 KiB | 184,196 KiB | 0.0% | 0.0% |
| Collapsed | 7,416 KiB | 185,864 KiB | 0.0% | 0.0% |

The collapsed sample recorded zero context switches for both processes.
The profile test used a fixture provider. Battery data uses the existing
kernel event monitor and adds no periodic sampling.

After the compact panel redesign, the same reduced overhead check measured
7,428 KiB RSS for the release daemon and 171,280 KiB for QuickShell with the
panel open. Collapsed RSS was 7,528 KiB and 172,980 KiB respectively. Both
processes measured 0.0% CPU in both 10-second samples. The collapsed sample
recorded zero context switches. The fixture checked that the Power menu row
fits at the default size and captured the states with and without a profile
provider.

## Saved Wi-Fi and Bluetooth connections

The Control Center fixture reconnected a saved Wi-Fi network by UUID, kept the
profile visible with Wi-Fi off, exercised cancellation before removal, and
reconnected and removed a paired Bluetooth device. NetworkManager and BlueZ
mutations used fixture providers. Both panels were rendered in QuickShell.

| State | Daemon RSS | QuickShell RSS | Daemon CPU | QuickShell CPU |
|---|---:|---:|---:|---:|
| Wi-Fi panel open | 7,564 KiB | 178,572 KiB | 0.0% | 0.0% |
| Collapsed | 7,616 KiB | 184,212 KiB | 0.0% | 0.1% |

Samples used the release daemon and QuickShell software rendering on Void over
10 seconds per state. The panel adds no polling or persistent discovery process.

## Grouped notification history

The Control Center fixture rendered two app groups in QuickShell, kept expired
messages, and delivered an action from the history pane to a waiting
`notify-send` client over a private session bus. It checked that the action
buttons fit within their card, history updates after action invocation,
clearing requires confirmation, and the view unloads on Back.

| State | Daemon RSS | QuickShell RSS | Daemon CPU | QuickShell CPU |
|---|---:|---:|---:|---:|
| Notification history open | 7,612 KiB | 188,132 KiB | 0.0% | 0.0% |
| Collapsed | 7,612 KiB | 186,476 KiB | 0.0% | 0.0% |

Each sample ran for 10 seconds with the release daemon and QuickShell software
rendering. Both processes recorded zero context switches in the collapsed
sample. History uses the existing notification change event and adds no polling.

## System tray

An offscreen QuickShell fixture on a private session bus registered two
StatusNotifierItems and exercised the tray morph, compact sizing, app
activation, and DBusMenu actions, including checkmarks, disabled items,
separators, and a nested radio menu. The menu uses the existing island
surface. It releases its entries on close and adds no polling.

Over ten seconds with the island collapsed, the release daemon used 7,240 KiB
RSS and QuickShell used 158,984 KiB RSS. Both measured 0.0% CPU. QuickShell
recorded zero context switches.

The tray row redesign was rendered in light and dark palettes. The fixture
verified that the one-app viewport exactly matches the row height and returns
to that height when a second app exits. A ten-second collapsed sample used
7,284 KiB RSS for the daemon and 176,716 KiB for QuickShell, with 0.0% CPU
for both and zero QuickShell context switches.

The horizontal carousel fixture checked single-app sizing, a six-app scroll
range, keyboard selection, app removal, and the custom menu handoff. In the
ten-second collapsed sample, the daemon used 7,260 KiB RSS and QuickShell
used 161,112 KiB RSS. Both measured 0.0% CPU.

After restoring the tray heading and app descriptions, the fixture checked
that the title and description render with one app and that the carousel
still fits four tiles. A ten-second collapsed sample measured 7,300 KiB RSS
for the daemon and 165,972 KiB for QuickShell, with 0.0% CPU for both.
