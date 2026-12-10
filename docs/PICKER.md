# Screen and window picker

When an application requests a ScreenCast source, XDPH asks Sonnet to open
the picker in the island. Windows follow Hyprland's recent focus order. The
Display tab lists connected outputs and their modes. Share stays disabled
until a card is selected. Switch tabs with Tab, Ctrl+Tab, 1 or 2. Use the arrow
keys to select a card, Enter or a double-click to share, Space to toggle
**Remember this choice**, and Escape to cancel.

```sh
sonnet ipc picker preview
XDPH_WINDOW_SHARING_LIST='42[HC>]firefox[HT>]Example window[HE>]0[HA>]' sonnet picker
```

The preview uses synthetic sources. The terminal example exercises the
selection contract and prints the result. Launching it directly creates no
PipeWire stream.

## Portal configuration

XDPH 1.4.1 takes one executable path in `$XDG_CONFIG_HOME/hypr/xdph.conf`
or `~/.config/hypr/xdph.conf`. Use the checkout's executable wrapper. It
runs `sonnet picker` and forwards XDPH's optional `--allow-token` argument.

```ini
screencopy {
    custom_picker_binary = /absolute/path/to/sonnet/integrations/hyprland/sonnet-xdph-picker
}
```

Route `org.freedesktop.impl.portal.ScreenCast=hyprland` in
`~/.config/xdg-desktop-portal/portals.conf`. Preserve the settings for other
interfaces. On the tested Void setup, both services are D-Bus activated.
Run these commands in a terminal inside the Hyprland session after updating
the configuration.

```sh
pkill -TERM -u "$(id -u)" -fx /usr/libexec/xdg-desktop-portal-hyprland
pkill -TERM -u "$(id -u)" -fx /usr/libexec/xdg-desktop-portal
gdbus call --session --dest org.freedesktop.DBus --object-path /org/freedesktop/DBus \
    --method org.freedesktop.DBus.StartServiceByName org.freedesktop.impl.portal.desktop.hyprland 0
gdbus call --session --dest org.freedesktop.DBus --object-path /org/freedesktop/DBus \
    --method org.freedesktop.DBus.StartServiceByName org.freedesktop.portal.Desktop 0
```

The upstream `hyprland-share-picker` handles fallback if Sonnet fails to open
the picker within one second. The existing Mono rofi script uses the wlr
portal's dmenu protocol, which receives display choices on stdin. Restoring
the previous portal routing returns to that picker.

If a Chromium or Electron client logs `EGL_BAD_MATCH` while importing a
DMA-BUF frame after selection, XDPH 1.4.1 can transport frames through shared
memory. Add `force_shm = 1` to the existing `screencopy` block in
`~/.config/hypr/xdph.conf` and restart the Hyprland portal backend. This
changes the frame transport for all apps using this backend and can use
more CPU during sharing.

## Motion tuning

The picker uses the shared Island shape springs and content timing. Tune those
under **Settings → Motion → Island**. Picker dimensions and internal effects
appear under **Settings → Motion → Share picker**, or use
`sonnet ipc motion set '{"pickerWidth":416}'`.

| Key | Default | Effect |
| --- | ---: | --- |
| `pickerWidth`, `pickerHeight` | 416 × 460 px | Open card dimensions, limited by the output |
| `pickerCardFade` | 150 ms | Captured thumbnail fade after the island settles |
| `pickerTabDuration`, `pickerTabOffset` | 250 ms, 16 px | Horizontal tab crossfade duration and travel |
| `pickerSelectedScale` | 1.02 | Selected thumbnail magnification |
| `pickerPressScale`, `pickerPressDuration` | 0.97, 85 ms | Share and Cancel feedback |
| `pickerReducedDuration` | 130 ms | Reduced-motion tab crossfade duration |
| `timeScale`, `reducedMotion` | 1, false | Speed multiplier for internal picker effects, and reduced motion |

The tab and card outlines reuse `launcherHighlightSpring` and
`launcherHighlightDamping`. Thumbnail scale reuses `launcherIconSpring`,
`launcherIconDamping`, and `launcherIconEpsilon`. The springs also use
the shared `mass` and selection uses the shared `epsilon`.
