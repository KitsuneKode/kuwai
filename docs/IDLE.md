# Idle: the ladder

What happens when you step away, in order, and what holds each step. The
times are seconds of no keyboard or pointer input. `shell/services/idleLadder.mjs`
computes them (`ladder()`), `shell/services/Idle.qml` runs them, and
`tests/shell/idle-ladder.test.mjs` holds the two to this page.

Nothing is killed or paused on the way down. Apps, music, downloads, agents
and dictation keep running through every step but the last; the screens just
go dark. Only sleep stops the machine, and it always locks first.

## The chart

The states and what moves between them are one chart, in
[`docs/design/STATES.md`](design/STATES.md#idle-away-from-the-machine); every
state the code can be in, with the line that moves it, is in
[`docs/states/idle.md`](states/idle.md). In short:

```
 Active ──dim──▶ Dimmed ──fade──▶ Fading ──lock──▶ Locked ──▶ Saver over the lock ──▶ Screens off
   ▲                                  │                ▲  any input: back to the lock, never past it
   └────────── any input ─────────────┘                │
               Super+L, the lid, a sleep ──────────────┘
```

| Step | On power | On battery | What it does |
|---|---|---|---|
| Dim | 3:00 | 1:00 | every screen to its lowest lit level, the keyboard light off |
| Fade | 4:45 | 2:45 | the screens darken for 15 s; any input cancels it and the lock never comes |
| Lock | 5:00 | 3:00 | the session lock |
| Saver over the lock | 5:00 on the lock | — | the screensaver, a still picture, fades in over the lock |
| Screens off | 20:00 on the lock | 2:00 on the lock | DPMS off |
| Sleep | never | 15:00 | `kuwai sleep` (suspend-then-hibernate on battery), locked first |
| Lock anyway | 1:00:00 | 1:00:00 | the lock, faded first, through a hold that may be left behind (below) |

Times on the lock are counted from the lock, or from the last touch on it:
a lock by hand (Super+L) gets the same five minutes before its saver. On
battery the screens go off before the saver would come, so none shows
(Settings → Screensaver → *On the lock screen*, Settings → Idle → *Screen
off*). With Lock set to Never the screens go off at *Screen off* instead.

The saver over the lock is always a still: the wallpaper, or the koi pond's
own picture when the Night film is a pond. The lock covers every other
surface (the film plays on a layer of its own, under it), and a still costs
nothing to draw. The saver before the dim (*Show the screensaver: Always*)
and Caffeine's desk clock keep the look you chose.

## What holds each step

A held step never fires; when the hold ends the step comes at its usual time
from the end of the hold or the last input, whichever is later.

| Hold | Saver | Dim | Lock | Screens off | Sleep |
|---|---|---|---|---|---|
| Caffeine: Computer | chosen look ¹ | normal | normal | normal | held |
| Caffeine: Computer and displays | chosen look ¹ | held | normal | held | held |
| Stay awake or presentation | held | held | held | held | held |
| An app asking (a video in a window: D-Bus or Wayland inhibit) | held | held | until *lock anyway* | held | held |
| A fullscreen window (a game, a film's menu) | held | held | until *lock anyway* | held | held |
| An app on your keep-awake list, on a screen you can see | held | held | until *lock anyway* | held | held |
| A film playing (fullscreen, or an app asking) | held | held | held | held | held |
| A call (microphone or camera in use, a meeting) or a screen share | held | held | held | held | held |
| Dictation (speaking is no input) | held | held | until *lock anyway* | held | held |
| Music playing | — | — | — | — | held ² |
| An agent, a T3 thread or an update working, on power | — | — | — | held ³ | held ⁴ |
| Omarchy's stay-awake file | held | held | until *lock anyway* | held | held |

1. *Always* and *With Caffeine* show the saver before locking. The saver is not a lock.
2. `idleNoSleepWhilePlaying`; 10 s after it stops, sleep may come.
3. `idleScreensWhileWork` (opt in): an external monitor that sleeps can disconnect,
   and Hyprland moves its windows. On the lock screen the same hold applies.
4. With Keep awake set to *while work runs*.

**App rules** (Settings → Power, `idleAllowApps` and `idleDenyApps`; names
or window classes, any case, `firefox` also matching `org.mozilla.firefox`).
*Keep awake when active*: while a window of one of these apps is on a
workspace some monitor shows, it holds like a fullscreen window. *Ignore idle
blocks from*: their D-Bus asks are dropped, and their fullscreen windows hold
nothing, so a dashboard left fullscreen or an app that never lets go can't
keep the saver or the lock away. `shell/services/idleRules.mjs` holds the
matching and the *Right now* card at the top of the page, which names every
hold and the next step as they change.

Once locked, the screen-off timer starts again. *Keep screens on while work runs*
can still delay it. Ordinary Caffeine lets the locked display turn off. Turning off *Turn screens off on idle*
pauses both timers without replacing their durations. When automatic locking
is set to Never, the screen-off time starts at the last input instead.

**Lock anyway** (Settings → Idle → *When kept awake, lock after*;
`idleAwakeLockMins`, 1 h): a hold that can be left behind (a video tab, a game
on its menu, an app that asked and never let go) can't keep the machine
unlocked for the night. The screens fade 15 s first, as before any idle lock.
It never applies during Stay awake, in a presentation, in a call, during a screen share or while a film plays. With Lock
set to Never it never locks.

## Caffeine

One switch: the cup in the island's quick controls, Controls → Display, or
Super+Shift+C (`kuwai caffeine [on [1h|until|charging]|off|toggle|status]`).
It lasts what `caffeineFor` says: an hour, until you turn it off, or while
the charger is in. A charging-only hold never starts on battery. Changing
the duration updates an active hold. The default is an hour, not indefinitely.
*Computer* prevents idle sleep. *Computer and displays* also stops dimming
and display power-off. Both respect automatic locking.

**Stay awake** (`Super+Ctrl+Shift+C` or `kuwai caffeine stay`) toggles a
separate hold. The screen stays on and unlocked, with no saver, dimming,
fade, automatic lock or idle sleep. Notifications still arrive. Lock with
`Super+L` before walking away. A manual lock ends Stay awake.

Use `kuwai caffeine stay on` to start it and `kuwai caffeine stay off` to stop
it. To choose a duration, use `kuwai caffeine stay 1h`,
`kuwai caffeine stay until` (until switched off) or `kuwai caffeine stay charging`. You can also
put the duration after `stay on`. A shell restart keeps Stay awake for this
session. A reboot clears it.

For a talk, `kuwai caffeine present` keeps the screen awake and silences
notifications without changing Focus. It accepts the same durations.
The lid, explicit sleep and Super+L still lock. These settings control
kuwai's idle timers, not an external idle manager.

When ordinary Caffeine turns on, the notch shows a small cup for a few seconds
(`Theme.markNewsMs`), the last of its marks, so behind a waiting agent and a
warning it waits under `+N`. Then the notch is quiet again: hovering it shows
the cup lit among the quick switches, with "until HH:MM" (or "while
charging") beside it. A shell restart that finds Caffeine on doesn't announce
it again (scenes `island/caffeine`, `island/caffeine-quiet`,
`island/budget-caffeine`). While Stay awake or a presentation runs, a yellow
sun takes the cup's place and stays: in the minimal, compact and split notch
alike, after the privacy dots, with the automatic lock named as paused
(scene `island/caffeine-stay`). Controls → Caffeine's chevron picks Stay awake
and its duration.

Its state is a file in `$XDG_RUNTIME_DIR/kuwai/caffeine`
and survives a shell restart. Across
logins it is restored only with *Keep across restarts*. Expired holds read back as off, and
a running one is checked every 15 s against the wall clock (a timer alone
stops counting while the machine sleeps). Stay awake and presentation inhibit idle while active.

## Media keys on the saver

A media key (play/pause, next, previous, volume, mute; the XF86 keys and
Super+F6/F7/F8) acts without waking the screensaver or the saver over the
lock. Hyprland runs the key's bind even while the saver holds the keyboard,
so the saver never sees the key; it only sees idleness end. The binds say
which key it was: each media bind sends Hyprland's custom event
`kuwai-media` before its command (`hypr/kuwai/binds.lua`), and
`services/Saver` notes when it arrived. When idleness ends with the saver
up, `MediaHold` keeps it if that event came within 250 ms, either side
(`shell/services/mediaHold.mjs`). A media key that changes nothing (volume
already at the top, no player) still counts. A change in what plays or how
loud, within the same 250 ms, counts too (a key bound outside kuwai).

While held, a 0.6 s idle watch (running only then) waits for the next input:
another media key keeps it, anything else lets it go. An unbound key, a
click or moving the pointer on the saver ends it at once; on the lock, a key
or a tap does. A bound shortcut within 0.6 s of a media key is the one gap:
the saver stays until the next input.

The ladder goes on underneath: a media key is input, so the dim, the fade
and the lock count again from it, and screens that are off come back on.

**Locked.** Play/pause, next, previous, volume and mute stay allowed: they
change only what you hear, and the lock already shows the track and its
controls. The microphone key (and Ctrl+Alt+M) only mutes while locked
(`K.locked()`, the shell's lock flag): someone at your locked machine must
not be able to open your microphone into a call you left running.
Brightness keys are unchanged. Screenshot and window management shortcuts are disabled while locked.

## Two traps in Quickshell's IdleMonitor

Found driving the ladder in the session sandbox (4 Dec 2026), each proven
with a bare Quickshell client beside the shell:

- **A new `timeout` on an enabled monitor is ignored.** The compositor keeps
  the time the monitor was enabled with until it is disabled and enabled
  again. The shell starts with the schema's times and then reads yours, so
  every step kept the default; a switch between power and battery, a
  Settings change or Caffeine moving the saver's time did the same. Every
  step is an `IdleStep` (`shell/services/IdleStep.qml`), which re-arms
  itself when its time changes.
- **A binding that reads a monitor's `enabled` first may never wake.**
  `enabled` does not tell a binding it changed, so `m.enabled && m.isIdle`,
  evaluated once while disabled, never subscribed to `isIdle`. Bindings read
  `isIdle` first and gate on the step's own `wanted`.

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
| Saver over the lock (a still, no zoom) | about the still saver's 0.2 %: the clock moves once a minute | the panel |
| Locked, screens off | the lock draws nothing (no input for 30 s: the clock wakes once a minute) | none beyond the machine itself |

What follows from it, and why the defaults are what they are:

- **The panel is the cost, not the drawing.** A laptop panel of this class
  draws roughly 1.5 to 2 W at its lowest lit level and 5 to 7 W at full
  brightness (typical figures, not measured here). Dimming saves most of
  that, and screens off saves all of it, so on battery the screens go off
  two minutes into the lock and no saver comes at all.
- **Every saver look but a still picture costs a steady few percent of a
  core** for as long as it shows, enough to hold the processor out of its
  deepest idle states. Over the lock the saver is always the still look and
  never zooms; it shows for fifteen minutes on power before the screens go
  off.
- **On power the richer looks are fine** before the dim and under Caffeine.
  Under Caffeine with the saver set to show, *go dark*
  (`screensaverLongMins`, 1 h) turns it to a clock on black. It still changes
  position for burn-in protection, but without six seconds of animated frames.
  Photo shuffle holds one decoded picture per screen between changes; it loads
  the next asynchronously when due, then releases the old one after the fade.

## Lock: never stuck, never two lockers

- `kuwai lock` asks the shell. If the shell is slow but already locking (its
  lock flag is there and its process runs), it waits for it instead of
  starting hyprlock beside it: Hyprland gives the lock to one client only,
  and the loser either aborts (hyprlock) or holds a request nobody answers.
- If hyprlock holds the lock anyway, the shell stands down after
  `Theme.lockClaimMs` (6 s) of asking: otherwise the next Super+L found the
  shell "already locked" and did nothing. While kuwai's own hyprlock holds a
  lock, `kuwai lock` leaves it be (the idle lock asked the shell again every
  21 s), and that hyprlock runs in a scope of its own, so restarting the
  shell or hypridle doesn't kill it and leave the session lock-dead.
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

## Lock: power and keys

The bottom-right corner of the lock screen holds a power button. It is drawn
only while the pointer is near, Tab is on it or its menu is open; otherwise it
is a hover zone and nothing else.

- **The menu** offers Turn off screens, Sleep, Hibernate (only when logind says
  yes), Restart and Shut down. `services/powerActions.mjs` holds the words, the
  marks and the rules for the lock and the login screen;
  `tests/shell/lock-power.test.mjs` keeps the island's panel on the same words.
- **Restart and Shut down ask first**, with Cancel focused. So does Sleep while
  agents are working.
- **What stands in the way** is said without a name: `kuwai-sleep can` reports
  states only, so the lock never learns which app or job it is.
- **Restarting from the lock** gives no more than the machine's power button
  does. With autologin on, either one ends at an unlocked desktop.
- **Turn off screens** (`Idle.darken`) covers the lock in black, then turns the
  screens off once input has been still for a second. Any input brings them
  back. The key that wakes them, here or after the idle timer, is swallowed with
  its repeats, so it never becomes part of the password.

| Key | On the lock |
|---|---|
| Any letter | Types the password, from anywhere; it closes the menu or the question |
| `Tab` / `Shift+Tab` | Password, player, notifications, power |
| `↓` / `↑` | With no password typed: into the notifications, newest or oldest first. `↓` past the last returns |
| Arrows, `Home`, `End` | Move inside the player, the notifications or the menu |
| `Enter` / `Space` | Presses what has the ring |
| `Delete` | Clears a notification that may be cleared while locked |
| `Esc` | Closes the menu, then returns to the password |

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

## What Screen Time counts

Screen Time (`bin/kuwai-screentime`, `lib/screentime/`) counts attention, not
an unlocked screen. `Idle` feeds it:

- Input counts. A still screen keeps counting for up to five minutes
  (`ATTENTION_GRACE_S`, the same five minutes Wellbeing calls a break), so a
  long read or a review is counted. When the quiet ends in idle, a lock, the
  saver or the screens going off, the whole quiet stretch is taken back, but
  never what a call or a watched video counted in it.
- A video counts with no input only while it is playing, its window is on a
  screen, and it is a video: something holds the screen awake, the window is
  fullscreen, or it is a video player. That time goes to the player, also
  when the focus is on another screen. Fullscreen on its own, a paused film or
  music in the background counts nothing.
- A call (microphone or camera in use, dictation aside) keeps counting.
- A focus held under three seconds (follow-mouse passing over a window, an
  empty workspace for a moment) stays with the app you came from. Dialogs,
  pickers, portals and the shell's own windows give their time to the app
  behind them.
- Agents count while one of them shows fresh work: a T3 run with activity in
  the last five minutes that isn't only waiting on its delegate, a hook entry
  from the last ten minutes whose process lives. Sleep stops them.
- "Work" is the share of time in development, design and writing apps among
  the apps with a category; apps with none are left out of the share.

## Pause automatic lock for a job

In **Power & Idle → Pause automatic lock**, choose which tasks can leave an
unlocked desktop accessible while you are away. The default is **Manual**.

| Choice | Jobs that can pause the idle timer |
| --- | --- |
| Manual | Commands you explicitly start with `kuwai caffeine run -- COMMAND [ARGS…]` |
| Tests | Manual commands, Kuwai rehearsals once they get a slot, release gates and promotion |
| All work | Tests plus active agent work, running T3 threads and system updates while on AC power |
| Lock, stay awake | None: the screen locks on its usual timer. The same work, tracked jobs and agents' own desktops hold off sleep instead, on AC power, for as long as they run |

For example, `kuwai caffeine run -- bun test` keeps the current session
awake for that test process and returns its exit status. `kuwai caffeine
jobs manual`, `kuwai caffeine jobs tests`, `kuwai caffeine jobs work` and
`kuwai caffeine jobs awake` choose the same policies as Settings. `kuwai caffeine status` shows the
active mode, policy and deadline. Standalone test runners need the explicit
wrapper unless Kuwai is tracking the agent that launched them.

The first active job starts a two-hour maximum. Overlapping jobs share that
deadline. Kuwai watches the specific process and its start time, without
collecting command arguments. A crash, exit or reused PID cannot keep the
hold alive. The last job to finish releases it. Closing the terminal counts
if that ends the process. A detached worker needs its own hold.

**Super+L** still locks immediately. A manual lock or `kuwai caffeine off`
ends the hold. Existing manual Caffeine settings take precedence. An idle
hold cannot unlock a session or bypass the lock before sleep. It does not mute
notifications. Process holds are never written to disk or renewed at login.
If the shell restarts, a process needs a new request. A live AC work signal
can start its own hold under All work. Use Manual on a shared desk.

**Lock, stay awake** is the one to pick when agents should go on while you are
away: locking doesn't drop their hold, they get a screen of their own
(`docs/AGENT-DESKTOP.md`), and T3 threads are read about once a minute behind
the lock, so the computer can sleep once the last one ends. An agent that died
without saying so stops counting within 40 minutes.
