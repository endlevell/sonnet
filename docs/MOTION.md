# Island motion

The pill uses separate Qt Quick springs for width, height, and corner radius. A resting
card fades its content before shrinking. An in-flight reversal immediately retargets the
same springs so momentum carries through. The round mask follows the animated silhouette.
Content has separate exit and entry tracks. Only the fixed-size content buffers need the
temporary mask and blur. With `SONNET_REDUCED_MOTION=1`, both shape and content switch
immediately. The Qt software backend renders the geometry and fade without GPU effects.

## Tune motion live

```sh
sonnet ipc motion get
sonnet ipc motion set '{"widthSpring":3.8,"heightDamping":0.33}'
sonnet ipc motion set '{"launcherHighlightSpring":7.5,"launcherRowStagger":10}'
sonnet ipc motion set '{"widthSpring":null}'
sonnet ipc motion reset
```

`get` returns active overrides. An empty object means the defaults below are active.
`set` merges a patch atomically, and `null` clears a single override. Updates reach the
connected shell over `motion.changed`. Spring changes apply to subsequent movement.
Overrides stay active until reset or daemon exit. Edit
[`shell/core/Motion.qml`](../shell/core/Motion.qml) for persistent local defaults.

| Spring setting | Default | IPC range | Effect |
|---|---:|---:|---|
| `widthSpring` | 4.3 | 2.0–4.5 | Horizontal pull toward the target width |
| `widthDamping` | 0.35 | 0.28–0.64 | Horizontal energy loss. Higher values reduce overshoot |
| `heightSpring` | 4.0 | 2.0–4.5 | Height and corner pull, including launcher resizing |
| `heightDamping` | 0.33 | 0.28–0.64 | Energy loss when resizing height and corners |
| `mass` | 1.0 | 0.9–1.1 | Shared inertia for island shape, launcher highlight, row positions, and icon scale |
| `epsilon` | 0.25 | 0.05–0.50 | Settling tolerance for island geometry, launcher highlight, and row positions |

## Launcher overrides

| Setting | Default | IPC range | Effect |
|---|---:|---:|---|
| `launcherHighlightSpring` | 6.5 | 3–9 | Pull on the shared selection background and accent |
| `launcherHighlightDamping` | 0.46 | 0.38–0.75 | Settling and overshoot of the shared selection |
| `launcherRowSpring` | 5.0 | 3–9 | Pull when a retained result changes slots |
| `launcherRowDamping` | 0.42 | 0.38–0.75 | Settling and overshoot of retained rows |
| `launcherIconSpring` | 7.0 | 3–9 | Pull when an icon tile gains or loses selection |
| `launcherIconDamping` | 0.55 | 0.38–0.75 | Settling and overshoot of the tile scale |
| `launcherIconEpsilon` | 0.005 | 0.001–0.01 | Settling tolerance for tile scale |
| `launcherSelectedScale` | 1.04 | 1–1.08 | Scale of the selected icon tile |
| `launcherPressedScale` | 0.98 | 0.95–1 | Scale of a pressed result |
| `launcherPressDuration` | 55 ms | 0–100 ms | Press feedback duration and delay before forwarding activation |
| `launcherRowEnterDuration` | 120 ms | 0–169 ms | Fade and offset duration for newly visible results |
| `launcherRowExitDuration` | 80 ms | 0–120 ms | In-place fade duration for removed results |
| `launcherRowStagger` | 12 ms | 0–15 ms | Additional delay per slot for newly visible results |
| `launcherRowOffset` | 4 px | 0–8 px | Starting offset below the final row position |

## Local settings

| Local setting | Default | Effect |
|---|---|---|
| `outgoingDuration` | 120 ms | Exit fade, scale, and blur time. Also the lead time before a resting card shrinks |
| `incomingDelay` | 75 ms | Delay before entry, measured from opening or the start of shrink |
| `incomingDuration` | 220 ms | Entry fade, scale, and deblur time |
| `outgoingScale` | 0.94 | Size at the end of the exit |
| `incomingScale` | 0.92 | Size at the start of the entry |
| `outgoingBlur` | 6 px | Approximate blur radius at the end of the exit |
| `incomingBlur` | 8 px | Approximate blur radius at the start of the entry |
| `blurMax` | 8 px | Qt blur kernel limit. Keep both requested radii within this value and use at least 2 px |
| `outgoingEasing` | `OutQuad` | Deceleration of outgoing content and row fades |
| `incomingEasing` | `OutCubic` | Deceleration of incoming content, row entrances, and press feedback |
| `horizontalHeadroom` | 16 px per side | Transparent buffer around the widest resting shape |
| `verticalHeadroom` | 32 px | Transparent buffer below the tallest resting shape |
| `reducedMotion` | Off | Set `SONNET_REDUCED_MOTION=1` to skip transitions |
| `carouselSpring` | 4.2 | Pull along the wallpaper carousel's browse coordinate |
| `carouselDamping` | 0.48 | Energy loss while browsing wallpapers |
| `carouselMass` | 1.0 | Inertia while browsing wallpapers |
| `carouselEpsilon` | 0.001 | Carousel coordinate's stopping tolerance |

Resting dimensions and corner radii remain in `Tokens.qml`. Content scaling and easing
affect the view inside the spring silhouette. Wallpaper browsing retains its own spring.

## Wallpaper pick gesture

```sh
sonnet ipc island wallpaper-success
sonnet ipc motion set '{"timeScale":0.25}'
sonnet ipc island wallpaper-success
sonnet ipc motion set '{"timeScale":null}'
```

The default timeline runs for 2.4 seconds. It fades out the picker over 150 ms,
accelerates into a 550 ms fall, then squashes and wobbles on impact for 350 ms.
The 500 ms checkmark draw begins in the last 75 ms of impact. After a 200 ms
breath, the rise takes 600 ms and overlaps the 200 ms settle by 75 ms.

The overlay, checkmark, and resting island use the same live pywal palette.
Wallpaper application and theme updates in other apps continue independently.
Reduced motion crossfades at the top of the display and skips travel,
deformation, and ripples.

The renderer uses the documented [Qt Quick Timeline](https://doc.qt.io/qt-6/qml-qtquick-timeline-timeline.html)
and [ShapePath trim](https://doc.qt.io/qt-6/qml-qtquick-shapes-shapepath.html#trim-prop)
from Qt 6.10+. The Timeline module is `qt6-quicktimeline` on Void.
The speed setting applies when a new gesture starts. At 0.25, playback takes 9.6 seconds.

| Setting | Default | IPC range | Effect |
|---|---:|---:|---|
| `timeScale` | 1 | 0.25–1 | Wallpaper gesture playback rate |
| `pickDiameter` | 80 px | 60–104 px | Target circle diameter |
| `pickContentOut` | 150 ms | 100–220 ms | Outgoing content duration |
| `pickContentScale` | 0.95 | 0.8–1 | Content scale at the end of the outgoing fade |
| `pickFallDuration` | 550 ms | 420–800 ms | Gravity-like fall time |
| `pickImpactDuration` | 350 ms | 240–480 ms | Impact squash and wobble time |
| `pickCheckDraw` | 500 ms | 360–640 ms | Time to draw both strokes |
| `pickBreath` | 200 ms | 100–300 ms | Time to show the completed check before rising |
| `pickRiseDuration` | 600 ms | 420–800 ms | Travel from center to top |
| `pickSettleDuration` | 200 ms | 150–300 ms | Damped top settle and handoff |
| `pickOverlap` | 75 ms | 20–80 ms | Impact/check and rise/settle overlap |
| `pickCheckFade` | 75 ms | 20–80 ms | Check fade during the rise |
| `pickCheckStroke` | 5.25 px | 1–6 px | Antialiased checkmark stroke width |
| `pickStretchX`, `pickStretchY` | 0.90, 1.15 | 0.8–1, 1–1.2 | Peak fall stretch on each axis |
| `pickSquashX`, `pickSquashY` | 1.15, 0.85 | 1–1.2, 0.8–1 | Peak impact squash |
| `pickFirstWobbleX`, `pickFirstWobbleY` | 1.08, 0.93 | 1–1.2, 0.8–1 | First recovery after impact |
| `pickSecondWobbleX`, `pickSecondWobbleY` | 0.97, 1.03 | 0.8–1, 1–1.2 | Second recovery before returning to neutral |
| `pickRippleDelay` | 58 ms | 20–80 ms | Delay between the two rings |
| `pickRippleDuration` | 292 ms | 220–560 ms | Ring expansion and fade, bounded by impact |
| `pickRippleScale` | 2.1 | 1.15–2.4 | Final ring diameter as a multiple of the circle |
| `pickRippleStroke` | 1.1 px | 1–6 px | Ring stroke width |
| `pickRippleOpacity` | 0.4 | 0.12–0.65 | Starting ring opacity |
| `pickTransfer` | 64 ms | 24–80 ms | Fade into the overlay and hand back to the settled island |
| `pickSettleSquash` | 0.035 | 0–0.08 | Peak deformation in the damped top settle |

References: [Qt SpringAnimation](https://doc.qt.io/qt-6/qml-qtquick-springanimation.html),
[Item layers](https://doc.qt.io/qt-6/qml-qtquick-item.html#item-layers),
and [MultiEffect](https://doc.qt.io/qt-6/qml-qtquick-effects-multieffect.html).
