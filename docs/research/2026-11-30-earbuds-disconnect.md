# Music stopped when the earbuds dropped (30 Nov 2026)

The owner was playing Cider through the Sony WF-C510. Each time the earbuds
went, the music stopped. This note records what the journal shows, what was
ruled out, and what kuwai does about it now.

## Timeline (user and system journal, Hyprland's log)

| Time | What happened |
|---|---|
| 18:35:53 | Cider starts playing (Chromium asks the portal for a sleep inhibitor: `Inhibiting other than idle not supported`) |
| 18:36:22 | The earbuds' AVRCP input appears; 18:36:23 kuwai asks "Play through Sony WF-C510?"; 18:36:26 the A2DP transport is acquired (Play) |
| 18:36:45.38 | The AVRCP input is removed; .50 `connection … terminated unexpectedly`, the bluez sink goes `running -> error` |
| 18:36:46.00 | kuwai falls back to the JA11 and shows its "Playing on JA11" card |
| 18:37:04.55 | Playback starts again: a new portal inhibitor, 18 s later. No inhibitor was asked for when the sound moved *to* the earbuds, so it marks a new start, not a move |
| 18:37:26 | The earbuds reconnect, and kuwai asks again |
| 18:41:40.45 | The AVRCP input is removed, the transport fails, and the sink errors; 18:41:42 the adapter powers down |
| 18:41:41.47 | kuwai asks about **the built-in speakers**. Their node came back as the earbuds dropped |
| 18:41:51.88 | Playback starts again, 11 s later |

## What was ruled out

- **kuwai.** Nothing in `shell/`, `bin/` or `lib/` pauses a player. The only
  `pause` is the live wallpaper's own mpv. On a fallback, `Outputs.left` only
  sets the configured default sink. It doesn't move streams, and `kuwai-sound`
  never touches streams.
- **playerctld.** It is not running (D-Bus-activatable only); `mpris-proxy` is
  not running either.
- **Cider crashing.** Cider ran from 14:01 throughout, with no core dump
  after 17:43.
- **Cider's own device handling (4.0.9.1, read from its cached renderer
  bundle).** On `devicechange` it waits 500 ms and rebinds its AudioContext's
  sink (`requirePlaybackAudioContextRestart("audio-device-list-changed")`,
  then `setSinkId`). That only marks a restart and re-points the sink. It
  calls no `pause()`.

## What is left

Two causes remain. The journal can't tell them apart:

1. **The app stopping when its output fails.** Both drops were link failures
   (`terminated unexpectedly`, then the sink went to `error`), not clean
   removals. That error reaches Chromium as a failed stream. Cider's
   "output stalled → rebuild" supervision exists because the AudioContext
   output can die there. Either Chromium's pipeline or MusicKit then stops.
2. **AVRCP.** The earbuds' AVRCP input went 120 ms before the transport did.
   If the earbuds sent PAUSE first, Hyprland's `XF86AudioPause` bind runs
   `playerctl play-pause`. Neither Hyprland's log nor keyd records the key, so
   this can't be proved or ruled out after the fact.

Either way the pause comes from outside kuwai, and the user didn't make it:
the owner resumed by hand each time.

## What kuwai does now

- On a fallback to a headphone-class output (USB or Bluetooth), kuwai
  resumes, once, a player that was playing in the second before the device
  went and paused within 3 s after (`outputs.mjs` `resumeArm` / `toResume`).
  It never does this to speakers or HDMI: there, a pause is the safe outcome
  and the reason phones pause. It never touches a player that was paused
  earlier, and never acts later than 3 s.
- Every player stop within that window is logged
  (`[outputs] player stopped <player> <ms> ms after the fallback`), and every
  resume too. The next drop will show which cause it was, and how late.
- No card on a disconnect: the notch says "Sound on JA11" as a plain moment.
- The 18:41:41 prompt for the speakers can't happen again. Only Bluetooth
  and USB outputs ask, and nothing asks within 2 s of a disconnect, or for a
  device back within 5 s.
