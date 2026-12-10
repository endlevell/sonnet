# First-run setup

Onboarding opens automatically once on a fresh install. An existing
`settings.json` without an onboarding preference is migrated as completed.
Replay is available under **Settings → System → Replay onboarding**.

```sh
sonnet ipc onboarding start
sonnet ipc onboarding skip
sonnet ipc motion set '{"onboarding.reveal":2100,"onboarding.ringWidth":3,"timeScale":0.25}'
sonnet ipc motion set '{"timeScale":1}'
```

During the intro, click, Space, or Enter opens the welcome card. Escape
dismisses onboarding. During setup you can use Tab to reach the controls, or
use the mouse. Choosing a wallpaper opens the regular island picker. Applying
or cancelling returns to the Wallpaper step.

Setup pages overlap briefly as they slide and fade in the direction of
navigation. The card and progress track stay in place. Reduced Motion keeps
the crossfade.

The first-run claim is saved before the blackout opens, so restarting the
shell mid-intro returns to the desktop. The session lock has priority.
An intro watchdog and the reveal shader's error handler can advance directly
to the welcome card. Reduced Motion uses simple fades throughout.

## Motion

Keys below use the `onboarding.` prefix in the `motion set` payload. They also
appear in **Settings → Motion → Onboarding**. The global `timeScale` multiplies
playback speed and `reducedMotion` selects the fade-only sequence.

| Keys | Defaults |
| --- | --- |
| `appear`, `glance`, `hold`, `blink` | 2000, 420, 420, 105 ms |
| `smile`, `smileHold`, `rise`, `reveal`, `echoDelay` | 490, 630, 1200, 1800, 150 ms |
| `cardIn`, `cardOut`, `step`, `breathe`, `idleBlink` | 420, 260, 420, 1700, 4800 ms |
| `diameter`, `gaze`, `smileDepth` | 160, 8, 10 px |
| `bodyGlow`, `rimLight`, `breatheAmount`, `eyeSquint` | 0.19, 0.30, 0.015, 0.15 |
| `startScale`, `anticipation`, `stretch`, `cardScale` | 0.90, 0.055, 0.09, 0.96 |
| `ringWidth`, `feather`, `ringGlow`, `echoStrength` | 2.5 px, 40 px, 13 px, 0.32 |
| `scrim`, `cardTravel`, `stepTravel` | 0.18, 14 px, 26 px |

The reveal uses the two corner radii, center, and half-size from the
island's live frame, so notch mode can hand off square top corners.
The eyes change shape with the gaze and lift into the smile. The blink
closes quickly and opens more slowly as the character looks across the screen.
The shader package is checked in. Recompile it with Qt Shader Tools after
editing the fragment source.

```sh
cd shell/ui/onboarding
qsb --qsbversion 64 --glsl '100 es,120,150' -o reveal.frag.qsb reveal.frag
```
