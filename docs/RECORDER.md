# Recorder island

Press **Super+Z** to open or hide the recorder. Use the microphone toggle before
starting. Hover over a running recording to reveal hide, pause or resume, and
stop. Hiding leaves the recording running. Press **Super+Z** to bring it back.
Settings are mouse-operated so the app underneath keeps keyboard focus.
Locking hides the recorder surface while capture continues. After unlock, a
recording that was visible before locking shows its pill again.

```sh
sonnet ipc recorder preview
sonnet ipc recorder stop
sonnet ipc recorder capabilities
```

A short water drop leaves the main island and opens into the recorder pill.
The idle pill is capped at 152 px and stays at least 16 px narrower than the
compact Dynamic Island. The default gap is 6 px.
On close, the controls fade while the pill shrinks into the drop. The drop
then returns to the main island at a faster rate. Settings and recording use
the shared island springs. Preview starts a fake recording after the pill opens. Hide/show, pause/resume, and stop
work with the fake timer. The regular Start button resumes its usual role after
the preview stops.

The settings card cycles through hardware codecs, compatible containers, capture
outputs, and available microphone devices. Region mode launches `slurp` when
Record is pressed. The settings file also accepts an absolute or home-relative
`recorder.directory` and a `recorder.filename` without an extension. Available
filename tokens are `YYYY`, `MM`, `DD`, `HH`, `mm`, and `SS`. Existing files
are never overwritten.

## GPU Screen Recorder

The daemon uses `gpu-screen-recorder --info` for display and hardware-codec
capabilities, plus `--list-audio-devices` for audio. On this Intel setup,
version 5.12.5 advertises H.264, both monitors, and region capture. The
corresponding containers are MP4 and MKV. The default command is equivalent to

```sh
gpu-screen-recorder -w HDMI-A-1 -c mp4 -k h264 -q high -f 60 \
  -cursor yes -fallback-cpu-encoding no -o ~/Videos/Recordings/recording-YYYY-MM-DD_HH-MM-SS.mp4
```

The monitor name follows the capture choice. Region capture replaces the target
with `-w region -region WxH+X+Y`. Audio adds `-a` with `default_output`,
`default_input`, or `device:<input-id>`, joined by `|` for a mixed track.
`-ac` selects AAC or Opus. The installed man page documents SIGUSR2 for
pause/resume and SIGINT for stop/save. Sonnet waits five seconds before forcing
an unresponsive capture to stop and reports a timeout.

The Void KMS helper already has `cap_sys_admin=ep` on the tested machine.
For a Void installation missing that capability, the administrator can set it
on the trusted packaged binary with
`sudo setcap cap_sys_admin+ep "$(command -v gsr-kms-server)"`.

KMS captures the composited output, including this overlay. A bounded region
test showed the recorder pill in decoded H.264 frames. The eye control lets
you retract it during recording. Hyprland 0.56.2 has a `no_screen_share`
layer rule for compositor screen sharing. KMS reads the composited output.
The recorder's capability probe on this session reports no ScreenCast
portal interface, so compositor-based exclusion could not be tested.

A bounded recording with synthetic desktop and microphone sources produced
one AAC track containing both test tones. It used the same audio flags as
normal recording and left the session's actual audio devices alone.

Sonnet Settings reload and restart wait for capture to stop. A forced shell
kill can leave an MP4 unfinalized, even when startup recovery removes the
processes. Use Stop for a complete file.

## Motion controls

Pass any key from this table to `sonnet ipc motion set`.

```sh
sonnet ipc motion set '{"timeScale":0.25,"incomingDuration":250}'
sonnet ipc motion set '{"timeScale":null,"incomingDuration":null}'
```

| Key | Default | Effect |
| --- | ---: | --- |
| `timeScale` | 1 | Global playback rate, 0.25 plays at quarter speed |
| `reducedMotion` | false | Fade-only transitions, static timer digits and indicator |
| `widthSpring`, `widthDamping` | 4.3, 0.35 | Width and horizontal placement response |
| `heightSpring`, `heightDamping` | 4, 0.33 | Height and corner-radius response |
| `mass`, `epsilon` | 1, 0.25 | Spring mass and settling threshold |
| `incomingDelay`, `incomingDuration` | 75 ms, 220 ms | Content reveal delay and fade duration |
| `outgoingDuration` | 120 ms | Content exit and delay before a resting settings or hover pane retracts |
| `incomingScale`, `outgoingScale` | 0.92, 0.94 | Content reveal and exit scale |
| `incomingBlur`, `outgoingBlur`, `blurMax` | 8, 6, 8 | Temporary pane blur |
| `pickFallDuration`, `pickImpactDuration` | 550 ms, 350 ms | Shared drop path, played at 2× when opening and 3× when closing |
| `recorderDropRate`, `recorderReturnRate` | 2×, 3× | Speed multipliers for opening and closing the recorder drop |
| `pickStretchX`, `pickStretchY`, `pickSquashX`, `pickSquashY` | 0.90, 1.15, 1.15, 0.85 | Shared fall stretch and impact squash |
| `pickFirstWobbleX`, `pickFirstWobbleY`, `pickSecondWobbleX`, `pickSecondWobbleY` | 1.08, 0.93, 0.97, 1.03 | Shared landing rebound |
| `recorderHoverGrace` | 400 ms | Hover exit grace period |
| `recorderFade` | 145 ms | Reduced-motion fade |
| `recorderDigit` | 300 ms | Clock digit roll |
| `recorderPulse` | 920 ms | Recording dot half-cycle |
| `recorderPulseScale` | 0.83 | Minimum pulse scale |
| `recorderPulseOpacity` | 0.67 | Minimum pulse opacity |
| `recorderShake` | 400 ms | Error shake duration |
| `recorderShakeDistance` | 7 px | Error shake travel |
| `recorderGap` | 6 px | Gap below main island |
| `recorderDot` | 10 px | Recording dot diameter |
