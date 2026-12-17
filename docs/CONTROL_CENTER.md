# Control center

Click the compact island or press **Super+T** to open the expanded island on
Control Center, the middle page. Use **Left** and **Right** to move between
pages. The indicator at the bottom shows the selected page. Super+T closes
the expanded island from any page. Escape backs out of a password prompt
or radio detail view first.

Personal is on the left. It shows the local clock, current weather, daily
high and low when available, a month calendar, and a focus timer. Use the
calendar arrows to browse months, click a date to select it, or press
**Today** to return. **Focus** is 25 minutes and **Break** is 5 minutes.
The timer can be paused, resumed, or reset and keeps running when the
island closes. Sonnet sends a notification when it finishes.

Media is on the right. It puts a small rounded cover beside the track
details in a compact player card at the top. The dimmed, blurred artwork
stays inside the card. Lyrics, Queue, and Visualizer sit in a separate
bottom row. Opening Lyrics reveals a scrollable area above the player.
The playback position comes from the active MPRIS player. Controls include
play/pause, previous and next, seeking, shuffle, and repeat. Lyrics are
scrollable. With timing available, words brighten in sequence using
estimated timing within each line. Nearby lines soften
as the new line comes into focus. Reduced motion keeps the current-line
highlight and uses sharp text.
Sonnet uses lyrics from the player when available, otherwise it sends the
title, artist, and known duration to LRCLIB on demand. Press Lyrics again
to collapse the lyrics area.

**Queue** uses the same space above the player. It shows upcoming tracks
from players that expose an MPRIS track list. Select a track to jump to it
when the player accepts playback commands. The list updates when the
track changes. Use **Refresh** after editing the queue in the player.
Browser playback can be available even when the website’s queue stays private
to the page.

**Space** plays or pauses the active player on the Media page. **Visualizer**
shows frequency bars from the default audio output above the player.
It uses `parec` through PulseAudio or PipeWire's PulseAudio compatibility
server, and releases the monitor when playback pauses or the view closes.
Sonnet retries temporary lookup failures once. If the lookup still fails,
choose **Try again** in the lyrics area.
The played portion of the seek bar ripples during playback and returns to
a straight line when paused. Reduced motion keeps the straight track.

While media is playing, the idle island grows into a slightly larger Now Playing pill
with an artwork thumbnail, title, artist, a slim seek bar, and three transport
controls. Clicking the artwork or track details opens Control Center.
Menus, notifications, and workspace feedback take priority over the card.
The clock pill returns when playback stops.

Tab moves focus. Use Space to toggle a tile, and the arrow keys to adjust a
focused slider. Dragging a slider previews the value and applies it on release.

The control center shows the current time and battery, four quick controls, two level
sliders, and up to two notification cards with the app, title, and message preview.
The Notifications panel fills the extra height of the expanded island.
New cards fade and scale in. Dismissing a card fades it out as the remaining
cards slide into place. The empty state crossfades in when the last card leaves.
Reduced motion keeps the fades and skips the movement.
Click the volume icon at the
left end of the sound slider to mute or unmute. The layout follows Sonnet's SF Pro
Display typography and live pywal palette.

Right-click the Sound slider to open **Audio Mixer**. With the slider focused,
press **Menu** or **Shift+F10**. The Output section selects the default device
and shows available speaker and headphone ports. Each playback stream has its
own volume and mute controls. An app with multiple streams can appear more than
once. **Esc** or **Back** returns to Control Center.
The mixer slides in from the right as Control Center recedes. Its header,
outputs, and app rows settle in sequence, and the motion reverses on Back.
Reduced motion keeps the fades.

Select the battery badge in the top right to open **Battery & Power**.
The island contracts to fit the panel. A charge meter sits above the health
and cycle readings in the same card. Time estimates use the current charging
or discharge rate and can change with load.
Power profiles require a working `powerprofilesctl` provider. The segmented
selector shows the available profiles and slides its highlight to the
confirmed selection. **Power menu** opens the same confirmation flow as
**Super+Q**.
**Back** or **Esc** returns to Control Center.

| Control | Desktop provider |
|---|---|
| Active network and Wi-Fi radio | Linux default routes via `ip`, device and radio state via NetworkManager's `nmcli` |
| Bluetooth | BlueZ via `bluetoothctl` |
| Focus | Sonnet suppresses incoming banners and keeps recent notifications in the panel. |
| GameMode | Feral GameMode on the session bus. On registers a request for Sonnet and off releases it. The tile reflects Sonnet’s request. Games can hold their own requests independently. |
| Display | Internal backlight from Linux sysfs, written through logind/elogind via `busctl` |
| Audio Mixer | `pactl` through PulseAudio or PipeWire’s PulseAudio compatibility server |

The generated Hyprland module sends the brightness keys through the same
backend as the slider. The OSD reflects confirmed kernel backlight changes,
including adjustments made by external tools.
| Sound and mute | WirePlumber's default output via `wpctl` |
| Recent notifications | Sonnet’s D-Bus notification service. Cards stay after their banners expire and can be dismissed. Transient notifications expire from the list too. |

The network tile shows Ethernet with the wired icon when the preferred route uses Ethernet.
It shows Wi-Fi with its usual toggle when wireless is in use. Wired connections are displayed
as status, so pressing the tile cannot disconnect the cable or change the Wi-Fi radio.
Right-click the network or Bluetooth tile to open its connection panel. With
the tile focused, press **Menu** or **Shift+F10**. Wi-Fi lists profiles saved
in NetworkManager above nearby networks. Select **Connect** to reuse a saved
profile, or pick a nearby network and enter a password if needed. **Scan**
refreshes the nearby list.

Bluetooth shows paired devices even when they are out of range. Use **Connect**
to reconnect, **Pair** for a nearby device, or **Disconnect** to end the current
connection. **Find devices** starts discovery. Devices that require PIN entry
or numeric confirmation may need a desktop Bluetooth pairing agent.

**Forget** asks for confirmation before removing a Wi-Fi profile or Bluetooth
pairing from the system. Disconnecting keeps the saved profile or pairing.
NetworkManager and BlueZ store saved connections. Sonnet keeps only the panel
snapshot while the panel is open.

The supplied battery SVGs cover empty through full, plugged in, and unavailable states.
The bolt remains visible when an online adapter powers the laptop and charging is paused.

Unavailable providers show an unavailable state. Probes run when the panel opens,
after a setting changes, or after `sonnet ipc control refresh`. Each desktop command has an output
cap and a timeout. The panel shows failures inline and keeps the provider's confirmed
state. Notifications use plain text and stay inside the same-user Sonnet IPC and panel.

The outer silhouette uses the island's shared width, height and radius springs.
Content fades and scales into place, and a settled card clears its content before
retracting. Tiles use a short press compression. Slider fills track the pointer and
spring to changes from the backend. `SONNET_REDUCED_MOTION=1` applies state immediately.

## Hyprland binding

```lua
hl.bind("SUPER + T", hl.dsp.global("sonnet:control-center"), {
    description = "Sonnet island control center",
})
```

Hyprlang installations use `bind = SUPER, T, global, sonnet:control-center`.
The CLI equivalent is `sonnet ipc control toggle`.

## Verification

Run `python3 tests/control_check.py --measure` after a release build. The fixture runs a
real daemon and QuickShell with a private D-Bus session, private XDG directories,
and simulated desktop providers. It exercises real app notification delivery, replacement,
expiration, Focus mode, dismissal, and the compact banner.

API references [QuickShell GlobalShortcut](https://quickshell.org/docs/v0.3.2/types/Quickshell.Hyprland/GlobalShortcut/),
[Hyprland global binds](https://wiki.hypr.land/configuring/core/binds/globals/),
[Feral GameMode](https://github.com/FeralInteractive/gamemode),
[Desktop Notifications Specification](https://specifications.freedesktop.org/notification/latest/protocol.html).
