# Idle: the ladder

What happens when you step away, in order, and what holds each step. The
times are seconds of no keyboard or pointer input. `shell/services/idleLadder.mjs`
computes them (`ladder()`), `shell/services/Idle.qml` runs them, and
`tests/shell/idle-ladder.test.mjs` holds the two to this page.

Nothing is killed or paused on the way down. Apps, music, downloads, agents
and dictation keep running through every step but the last; the screens just
go dark. Only sleep stops the machine, and it always locks first.

## The chart

```
                 any input: back one step at a time, nothing to undo by hand
   ┌──────────────────────────────────────────────────────────────────────────┐
   ▼                                                                          │
 Active ──saver──▶ Screensaver ──dim──▶ Dimmed ──fade──▶ Fading ──off──▶ Screens off
                                                                             │
                                                                        lock │ (password from here)
                                                                             ▼
                                                                          Locked ──sleep──▶ Asleep
                                                                             │               (battery only)
                         Super+L, the lid, a sleep from the menu ───────────▶│
                         Locked and 30 s without input: screens off ◀────────┘
```

| Step | On power | On battery | What it does |
|---|---|---|---|
| Screensaver | 2:00 | 1:00 (still look) | the saver fades in over the desktop |
| Dim | 3:00 | 1:00 | every screen to its lowest lit level, the keyboard light off |
| Fade | 3:45 | 1:45 | the screens darken slowly for 15 s; any input cancels |
| Screens off | 4:00 | 2:00 | DPMS off; nothing else changes |
| Lock | 5:00 | 3:00 | the session lock, while the screens are already dark |
| Sleep | never | 15:00 | `kuwai sleep` (suspend-then-hibernate on battery) |
| Locked → screens off | 0:30 | 0:30 | on the lock screen, half a minute without input |
| Lock anyway | 1:00:00 | 1:00:00 | whatever holds the screen (below) |

The screens go off a minute before the lock, so a key in that minute brings
you straight back. The lock times are the ones kuwai had before this
ladder; the screens are simply dark sooner.

The screensaver comes no later than the dim, and always before the fade. On
battery it arrives already dimmed, in the still look: no film, no drawn
scene, no zoom (`Settings.screensaverBattery`: still, as on power, or off).
After `screensaverLongMins` on the saver with nothing else coming, it fades
to the clock on black.

## What holds each step

A held step never fires; when the hold ends the step comes at its usual time
from the last input.

| Hold | Saver | Dim | Screens off | Lock | Sleep |
|---|---|---|---|---|---|
| Caffeine | held ¹ | held | held | until *lock anyway* | held |
| An app asking (a video, a call: D-Bus or Wayland inhibit) | held | held | held | until *lock anyway* | held |
| A fullscreen window (a film, a game) | held | held | held | until *lock anyway* | held |
| A call (microphone or camera in use, a meeting) | held | held | held | until *lock anyway* | held |
| Dictation (speaking is no input) | held | held | held | until *lock anyway* | held |
| Music playing | — | — | — | — | held ² |
| An agent, a T3 thread or an update working, on power | — | — | held ³ | — | held ⁴ |
| Omarchy's stay-awake file | held | held | held | until *lock anyway* | held |

1. Unless the saver is set to show *with Caffeine*: then it is Caffeine's
   own screen (a desk clock), and the rest stays held.
2. `idleNoSleepWhilePlaying`; 10 s after it stops, sleep may come.
3. `idleScreensWhileWork`: an external monitor that sleeps can disconnect,
   and Hyprland moves its windows. On the lock screen the same hold applies.
4. With Keep awake set to *while work runs*.

**Lock anyway** (Settings → Idle → *When kept awake, lock after*; `idleAwakeLockMins`, 1 h): the lock ignores every hold once
you've been away that long. A forgotten video tab, a film that ended on its
menu or Caffeine left on can't keep the machine unlocked for the night. With
Lock set to Never it never locks.

## Caffeine

One switch: the cup in the island's quick controls, Controls → Display, or
Super+Shift+C (`kuwai caffeine [on [1h|until|charging]|off|toggle|status]`).
It lasts what `caffeineFor` says: an hour, until you turn it off, or while
the charger is in. It keeps the screen as it is (no saver, dim, screens off
or sleep) and never the lock past *lock anyway*: Caffeine is for reading,
watching or presenting, not for leaving the desk open.

When it turns on the notch shows a small cup for a few seconds
(`Theme.markNewsMs`), the last of its marks, so behind a waiting agent and a
warning it waits under `+N`. Then the notch is quiet again: hovering it shows
the cup lit among the quick switches, with "until HH:MM" (or "while
charging") beside it. A shell restart that finds Caffeine on doesn't announce
it again (scenes `island/caffeine`, `island/caffeine-quiet`,
`island/budget-caffeine`).

Its state is a file in `$XDG_RUNTIME_DIR/kuwai/caffeine`
(`{"on":true,"until":…}`): a shell restart keeps it, a logout or reboot ends
it. One whose hour ran out while the shell was down reads back as off, and
a running one is checked every 15 s against the wall clock (a timer alone
stops counting while the machine sleeps). For hypridle as a fallback it
holds a `systemd-inhibit --what=idle` that dies with the shell.

## What each step costs

Measured in the sandbox (`bin/kuwai-sandbox-session`, real Hyprland on the
Intel iGPU, one 1920 × 1080 screen at 60 Hz; CPU in % of one core, the shell
and the compositor together, 10 s after the saver settled). Films were not
staged there; their numbers are from the saver's own notes. The panel's
draw is from the laptop's class of hardware, not measured on this machine:
the owner's battery is never drained to measure.

| Step or look | CPU (one core) | What else draws power |
|---|---|---|
| Desktop at rest | 1.6 % | the panel at your brightness |
| Saver, still (after its 40 s zoom; battery never zooms) | 0.2 % | the panel, about to dim |
| Saver, still, while it zooms (first 40 s, on power only) | 14 % | as above |
| Saver, Flow | 2.2 % | the panel |
| Saver, Borealis | 8.3 % | the panel |
| Saver, Dusk | 12.3 % | the panel |
| Saver, Night or Live (a film) | 3 % decoding on the GPU, 17–18 % on the CPU (the saver's notes) | 284 MiB of video memory on the GPU path |
| Dim | no change | the panel at its lowest lit level |
| Screens off (DPMS) | no change | the panel off: the largest single saving |
| Locked, screens off | the lock draws nothing (no input for 30 s: the clock wakes once a minute) | none beyond the machine itself |

What follows from it, and why the defaults are what they are:

- **The panel is the cost, not the drawing.** A laptop panel of this class
  draws roughly 1.5 to 2 W at its lowest lit level and 5 to 7 W at full
  brightness (typical figures, not measured here). Dimming saves most of
  that, and screens off saves all of it, so on battery the dim comes with the
  saver (1:00) and the screens go off a minute later (2:00).
- **Every saver look but a still picture costs a steady few percent of a
  core** for as long as it shows, enough to hold the processor out of its
  deepest idle states. On battery the saver is the still look and never
  zooms: 0.2 %.
- **On power the richer looks are fine**, and the screens still go off at
  4:00, so even Dusk runs for two minutes, not all night. Under Caffeine with
  the saver set to show, *go dark* (`screensaverLongMins`, 1 h) and *lock
  anyway* (1 h) end it.

## Lock: never stuck, never two lockers

- `kuwai lock` asks the shell. If the shell is slow but already locking (its
  lock flag is there and its process runs), it waits for it instead of
  starting hyprlock beside it: Hyprland gives the lock to one client only,
  and the loser either aborts (hyprlock) or holds a request nobody answers.
- If hyprlock holds the lock anyway, the shell stands down after
  `Theme.lockClaimMs` (6 s) of asking: otherwise the next Super+L found the
  shell "already locked" and did nothing.
- A shell restart while locked (a crash, a monitor that came back without a
  lock surface) leaves the screens locked and blank; the new shell takes the
  lock back (`allow_session_lock_restore`). Hyprland waits
  `lockdead_screen_delay` (5 s, its most) before it paints its "lock screen
  died" warning, so a restart no longer flashes it.
- Nothing on the lock screen rebuilds a list from inside a destructor: the
  transport's buttons are a fixed model and the notification cards sync a
  turn later (the crash of 30 Nov 14:03 and 17:45 was a Repeater rebuilt from
  a PipeWire node's destructor; a player quitting while locked was the same
  shape).

## Lock: how it comes and goes

The lock's first frame is the wallpaper itself, sharp (decoded before that
frame). Once Hyprland says the lock is up (`secure`), the unlock's portal
shader plays backwards: the doors close into the blur, the wallpaper eases
in, the clock and the rest rise in, and the island's padlock clicks shut, all
on the one clock (`Theme.lockEnterMs`). Unlocking is the same move forwards.
With reduced motion both are a short crossfade.

Everything waits for `secure`, not for the view to be made: Hyprland shows a
lock only once every screen has drawn it, and on NVIDIA the first frame (the
blur's shaders) can take longer than the whole entrance, which is why the
lock of 30 Nov simply appeared. If the lock never confirms, the entrance
starts anyway after a moment, so nothing stays hidden.

The portal is checked twice: `tests/shell/test_shader_portability.py` compiles
it as GLSL ES 1.00 (NVIDIA's), 1.20 and 1.50 and fails rather than skips, and
the rehearsal's `shader` rule fails a frame whose shader reports an error or a
scene (`lock/opening`) that needs one and shows none.
