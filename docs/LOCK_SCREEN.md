# Lock screen

Press **Super+L** to lock directly, or open the power menu with **Super+Q**,
select **Lock**, and confirm. Type your local account password and press
**Enter** to unlock.

Build Sonnet with `cargo build --release --bins` and run its daemon and QuickShell
in the same Hyprland session. Put the release binary on the session's PATH or
use its absolute path in compositor commands.

```sh
sonnet ipc lock-preview
```

Enter or Escape plays the return animation in the preview. The preview accepts
no password and never acquires a session lock. It takes a one-shot output
snapshot when screencopy is available. The snapshot blends into the wallpaper
as the pill leaves the top of the screen.

Run `sonnet ipc lock-preview-test` to open the same safe preview and cycle
through dark, bright, and colorful fixtures every five seconds. Use Enter
or Escape to exit.

```sh
sonnet ipc lock
```

Test the real lock with a TTY available (for example, Ctrl+Alt+F2) and confirm
that your local account can still authenticate there. Sonnet uses the
[project PAM profile](../shell/pam/sonnet-lock) via QuickShell's
`PamContext.configDirectory` and `config`. The profile uses Void's
`pam_unix.so` local authentication and system `unix_chkpwd` helper with the
current session user. It needs no file in `/etc/pam.d`. QuickShell must be built
with the PAM module enabled.

Sonnet uses the compositor's lock protocol immediately. Each output gets a
fixed-size lock surface with an opaque background. The real lock uses the
wallpaper saved by Sonnet's picker, with a palette-colored fallback. Keeping
desktop captures out of real lock surfaces prevents them from showing private
app content. The focused output gets the password pill. Input received during
the entrance stays in the lock process and is submitted after the entrance if
Enter was pressed.

A hidden PAM prompt receives the password once. Sonnet clears its input buffer
on submission or failure. Qt and PAM control their own transient string
copies, so this is best-effort clearing. IPC, logs and preview have no access
to the password. Only a successful PAM attempt can grant a release. The
compositor remains locked through the return animation and the final lock frame.

The morph uses the live island geometry and shared surface renderer. The
compact status header also uses the same component at the handoff. Interactive
pane contents stay on the real island and are visible again after authentication.
Wallpaper and desktop changes during the lock can be visible at handoff.
Brief render differences can occur with other active layer surfaces or fractional
display placement.

## Hypridle

Add to `~/.config/hypr/hypridle.conf`. Use an absolute Sonnet binary path if
hypridle does not inherit your interactive PATH.

```ini
general {
    lock_cmd = sonnet ipc lock
    before_sleep_cmd = loginctl lock-session
    inhibit_sleep = 3
}
```

Mode 3 uses the compositor's lock notification to release the sleep inhibitor.
Sonnet's IPC response confirms dispatch of the request.

## Hyprland

For Hyprland's native Lua configuration, add the binding where you keep your
session shortcuts and the restore setting where you configure `misc`.

```lua
hl.bind("SUPER + L", hl.dsp.global("sonnet:lock"), {
    description = "Lock with Sonnet",
})
hl.config({ misc = { allow_session_lock_restore = true } })
```

For a Hyprlang-format `hyprland.conf`:

```ini
bind = SUPER, L, global, sonnet:lock

misc {
    allow_session_lock_restore = true
}
```

A dead lock process leaves the session locked under ext-session-lock. Hyprland's
restore option lets another lock client recover the locked session. After a
Sonnet crash, restart its shell from the same Wayland session and request
`sonnet ipc lock` again to authenticate with the replacement. Automatic file
reload pauses during a real lock.

## Live tuning

```sh
sonnet ipc motion set '{"timeScale":0.25,"refractionStrength":24}'
sonnet ipc lock-preview-test
sonnet ipc motion set '{"timeScale":null,"refractionStrength":null}'
```

`timeScale` is shared with the wallpaper gesture. Its default is 1× and
0.25 plays the sequence at quarter speed. A value of `null` resets a key.
Theme and geometry settings are held in [Motion.qml](../shell/core/Motion.qml).
Reduced motion (`SONNET_REDUCED_MOTION=1` in the QuickShell environment) uses
crossfades and the fallback clock, with travel, shake and blur disabled.
Typing dots rise and settle while the row glides to its new center.
Backspacing shrinks the outgoing dot and brings the hint back when the row
empties. After PAM succeeds, the row folds inward during the confirmation
pulse. Reduced motion keeps the dot fades.

| Key | Default | Effect |
| --- | --- | --- |
| `lockContentOut` | 120 ms | Island content removal before travel |
| `lockTravel` | 680 ms | Pill travel in either direction |
| `lockClockDelay` | 200 ms | Delay from the start of falling to clock entry |
| `lockClockIn` | 440 ms | Clock entrance fade and settle |
| `lockClockOut` | 350 ms | Clock exit fade and scale |
| `lockBackdropTime` | 500 ms | Backdrop dim and blur transition |
| `lockArrivalFade` | 230 ms | Password content arrival fade |
| `lockReturnFade` | 160 ms | Island content return fade |
| `lockConfirmTime` | 200 ms | Authentication success pulse and dot-row contraction |
| `lockReducedTime` | 200 ms | Reduced-motion crossfade |
| `lockMinuteFade` | 200 ms | Crossfade for glyphs that changed |
| `lockDotIn` | 175 ms | Dot arrival, hint return, and how quickly the row recenters |
| `lockDotOut` | 95 ms | Dot shrink, fade, and hint exit |
| `lockCheckingPulse` | 560 ms | Checking pulse half-cycle |
| `lockFailureTime` | 400 ms | Incorrect-password shake and clearing |
| `lockOvershoot` | 0.045 | Pill travel overshoot as a fraction of distance |
| `lockTravelEasing` | 0.25 | Bezier horizontal control for the pill settle |
| `lockClockBlur` | 0.42 | Clock blur during entry and exit |
| `lockClockInScale` | 0.94 | Clock starting scale |
| `lockClockOutScale` | 1.03 | Clock exit scale |
| `lockPillWidth` | 200 | Password pill width |
| `lockPillHeight` | 36 | Password pill height |
| `lockPillBottom` | 72 | Password pill bottom inset |
| `lockClockSize` | Automatic | Optional clock font pixel size override. Automatic targets 23.5% visible digit height |
| `lockDotSize` | 5 | Dot diameter |
| `lockDotGap` | 7 | Dot spacing |
| `lockDotPop` | 1.18 | Amount of dot entrance overshoot |
| `lockPulseOpacity` | 0.58 | Lowest checking dot opacity |
| `lockConfirmScale` | 1.055 | Authentication success pulse scale |
| `lockShakeDistance` | 12 | Incorrect-password shake amplitude |
| `lockFailureTint` | 0.5 | Incorrect-password flash strength |
### Glass and backdrop

| Key | Default | Range | Effect |
| --- | ---: | --- | --- |
| `refractionStrength` | 18 px | 0–60 px | Wallpaper displacement near the glyph edges |
| `glassThickness` | 12 px | 4–24 px | Mask blur radius for the refracting height field |
| `highlightStrength` | 0.78 | 0–1 | Top-left specular, lower-right transmitted highlight, and rim intensity |
| `rimWidth` | 1.25 px | 0–3 px | Width of the directional highlight at the contour |
| `tintAlpha` | 0.10 | 0–0.35 | White tint mixed into the refracted wallpaper |
| `saturationBoost` | 0.12 | 0–0.5 | Fractional saturation increase inside the glass |
| `brightnessBoost` | 0.20 | 0–0.5 | Fractional brightness increase inside the glass |
| `shadowStrength` | 0.25 | 0–1 | Opacity of the soft shadow under the digits |
| `backdropDim` | 0.23 | 0–1 | Opacity of the black dim layer |
| `backdropBlur` | 0.32 | 0–1 | Strength of the display blur, separate from the lighter refraction source |

The clock ships a digit-and-colon subset of Nunito Black (weight 900)
under the [SIL Open Font License](../shell/ui/lock/fonts/OFL.txt).
The rendered glyphs are retained when the scene settles. Wallpaper, geometry,
palette and tuning changes can invalidate the cache. In steady state the minute
boundary updates only the changed glyphs.

Existing `lockDim`, `lockBlur`, `lockGlassRefraction` and `lockGlassHighlight`
overrides still apply when the corresponding new key is unset. Older
`lockGlassTint` and `lockGlassShadow` overrides still control the palette tint
and inner shade. `lockGlassOpacity` and `lockGlassRim` tune the fallback.

The checked-in shader was baked for Qt 6. Rebuild it after GLSL edits with Qt's
Shader Tools package (`qt6-shadertools` on Void):

```sh
cd shell/ui/lock
/usr/lib/qt6/bin/qsb --qsbversion 64 --glsl '100 es,120,150' -o glass.frag.qsb glass.frag
```

References for [WlSessionLock](https://quickshell.org/docs/v0.3.2/types/Quickshell.Wayland/WlSessionLock/),
[PamContext](https://quickshell.org/docs/v0.3.2/types/Quickshell.Services.Pam/PamContext/),
[hypridle](https://wiki.hypr.land/hypr-ecosystem/user/hypridle/), and [ext-session-lock](https://wayland.app/protocols/ext-session-lock-v1).
