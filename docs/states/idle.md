# Idle: the statechart

Written 2026-12-05 from the code, not from the docs. The times and the holds
are in [`docs/IDLE.md`](../IDLE.md); the short chart in
[`docs/design/STATES.md`](../design/STATES.md#idle-away-from-the-machine) is
the version for people. This one has every state the code can be in,
including the ones nobody planned, and the line that moves it.

Inputs (at least eight): no input for N seconds (one compositor idle
notification per step, `IdleStep`), the power source, Caffeine, the
inhibitors (D-Bus through `kuwai-inhibit`, Wayland straight to the
compositor), a fullscreen window, media playing, a call (mic or camera,
dictation aside), a screen share, dictation, work running (agents, T3,
updates), Omarchy's stay-awake file, the idle owner (shell or hypridle), the
lock, and the screens' real power state (`hyprctl monitors`).

## Chart

```mermaid
stateDiagram-v2
    [*] --> Owner
    state Owner {
        [*] --> ShellOwns
        ShellOwns --> HandingOff: idleOwner = hypridle
        HandingOff --> HypridleOwns: start ok and is-active ok
        HandingOff --> ShellOwns: start or is-active failed (ownerError)
        HypridleOwns --> ShellOwns: idleOwner = shell (at once, then stop hypridle)
        HypridleOwns --> ShellOwns: is-active fails (5 s check)
    }

    state ShellOwns {
        [*] --> Active
        Active --> SaverUp: saver time, saverWhen = always
        SaverUp --> Active: any input
        Active --> Dimmed: dim time
        SaverUp --> Dimmed: dim time
        Dimmed --> Active: any input / Dim.up()
        Dimmed --> Fading: fade time (lock - 15 s)
        Active --> Fading: fade time (no dim step)
        Fading --> Active: any input / fade lifts, lockSoon stopped
        Fading --> Locking: 15 s / kuwai lock
        Active --> Held: a hold appears
        Dimmed --> Held: a hold appears / Dim.up()
        Fading --> Held: a hold appears / fade lifts
        Held --> Active: the hold ends (every step counts again from now)
        Held --> FadingAnyway: lockAnyway - 15 s, hold that can be left behind
        FadingAnyway --> Active: any input
        FadingAnyway --> Locking: 15 s / kuwai lock
        Active --> Locking: Super+L, lid, loginctl lock-session, sleep
        Held --> Locking: Super+L, lid, loginctl lock-session, sleep

        state Locking {
            [*] --> Asked
            Asked --> Secure: compositor confirms (secure)
            Asked --> StoodDown: 6 s and hyprlock runs
        }
        Secure --> LockedRest: lockSaver untouched
        Secure --> ScreensOff: lockedOff untouched
        LockedRest --> ScreensOff: lockedOff untouched
        LockedRest --> Secure: any input
        ScreensOff --> Secure: any input (Hyprland wakes DPMS)
        Secure --> [*]: password
        StoodDown --> Active: input (hyprlock unlocked)
        Active --> ScreensOffUnlocked: off time, Lock = Never
        ScreensOffUnlocked --> Active: any input
        Locking --> Asleep: sleep time on battery (locked first)
        Asleep --> Secure: resume
    }
```

Edge states the chart folds in (each has its own rows below):

- **Rearm**: a step's time changes (power source, a Setting, Caffeine,
  a hold). `IdleStep` disables and re-enables its monitor, which counts from
  now; a step that was idle is not idle any more.
- **Shell restarted**: every monitor counts from the restart; Dim puts the
  saved levels back; the lock comes back from its flag; Screen Time's flags
  are rewritten from scratch.
- **Hyprlock holds the lock while the shell runs** (`StoodDown`): the shell
  thinks the session is unlocked.
- **Monitor added or removed**: Saver re-reads DPMS; Dim and the lock
  re-surface on new outputs.

## Transitions

| From | Event | Guard | Action | To | Code |
|---|---|---|---|---|---|
| ShellOwns | `Settings.idleOwner` changes | `ownerCommand`, `ownerCheck` idle | `systemctl --user start/stop hypridle` | HandingOff | `shell/services/Idle.qml:31-37`, `:59` |
| HandingOff | start exited | attempt still wanted, code 0 | `ownerCheck` (is-active) | HandingOff | `Idle.qml:38-47` |
| HandingOff | is-active exited | code 0 | `confirmedOwner = "hypridle"`; `enabled` false | HypridleOwns | `Idle.qml:48-52`, `:30` |
| HandingOff | start or is-active fails | — | `ownerError`, `confirmedOwner = "shell"` | ShellOwns | `Idle.qml:40-44`, `:51` |
| HypridleOwns | `idleOwner = shell` | — | `confirmedOwner = "shell"` first, then stop hypridle | ShellOwns | `Idle.qml:32` |
| HypridleOwns | 5 s check | hypridle inactive | `confirmedOwner = "shell"` | ShellOwns | `Idle.qml:64-71`, `:51` |
| any | `enabled` changes | — | own sleep guard and `lock-session` listener follow it | — | `Idle.qml:261` |
| Active | `saverAfter` idle | `saverWhen = always`, no hold, not fullscreen, not dictating | saver shows | SaverUp | `shell/modules/screensaver/Screensaver.qml:35-49`, `idleLadder.mjs:68-74` |
| Active, SaverUp | dim step idle | `steps.dim > 0` (no hold) | `Dim.down()`, keyboard light 0 | Dimmed | `Idle.qml:151-161`, `shell/services/Dim.qml:37` |
| Dimmed | input | — | `Dim.up()`, keyboard light restored | Active | `Idle.qml:158` |
| Dimmed | dim step disabled (a hold, a rearm, hypridle) | `down` | `Dim.up()` | Held / Active | `Idle.qml:160` |
| Active, Dimmed | fade step idle | `steps.lock > 0` | `fading = true`, `lockSoon` = lead | Fading | `Idle.qml:163-170`, `:183-193` |
| Fading | input | — | `warning` false: `fading = false`, `lockSoon.stop()` | Active | `Idle.qml:181`, `:184` |
| Fading, FadingAnyway | `lockSoon` | still `warning` | `kuwai lock` unless `Saver.locked` | Locking | `Idle.qml:194`, `:162` |
| Active | a hold appears | Caffeine, awake or watching | `ladder()` zeroes the unlocked steps; their monitors disable | Held | `Idle.qml:85-102`, `idleLadder.mjs:59-63`, `shell/services/IdleStep.qml:10-12` |
| Held | anyway step idle | `lockAnyway > 0`: not Caffeine, not watching, Lock not Never | fade, then lock | FadingAnyway | `Idle.qml:171-178`, `idleLadder.mjs:55` |
| Held | the hold ends | — | the steps come back and count from now | Active | `IdleStep.qml:12` |
| any unlocked | Super+L, lid, `loginctl lock-session`, sleep | never held | `kuwai lock` | Locking | `Idle.qml:279-286`, `hypr/hypridle.conf:16-17`, `bin/kuwai-sleepguard` |
| Locking | `kuwai lock` | kuwai's hyprlock fallback holds a confirmed lock | nothing: already locked | (stays) | `bin/kuwai-ctl:567-569` (fixed here) |
| Locking | `kuwai lock` | shell answers | `Lock.lock()`: `locked = true`, `Saver.locked = true` | Asked | `bin/kuwai-ctl:570`, `shell/modules/lock/Lock.qml:59-77`, `:35` |
| Locking | `kuwai lock` | shell down, no flag | hyprlock fallback | (hyprlock) | `bin/kuwai-ctl:576-584`, `lib/fallback-lock.sh` |
| Asked | `secure` | — | entrance, recover stamp cleared | Secure | `Lock.qml:36` |
| Asked | 3 s not secure | — | `kuwai-lock-recover` (exits if hyprlock runs) | Asked | `Lock.qml:331-339`, `bin/kuwai-lock-recover` |
| Asked | 6 s not secure | hyprlock runs | `unlocked()`: `locked = false` | StoodDown | `Lock.qml:340-355` |
| Secure | lockRest idle | `steps.lockSaver > 0` | still saver inside the lock surface | LockedRest | `Idle.qml:223-229` |
| Secure, LockedRest | lockedOff idle | not `screensHeld` | DPMS off, `screensDone = true` | ScreensOff | `Idle.qml:230-246`, `idleLadder.mjs:182` |
| ScreensOff | input | — | Hyprland wakes DPMS (`key_press_enables_dpms`); the step un-idles; `screensStep` sends "on" | Secure | `hypr/kuwai/system.lua:6-7`, `Idle.qml:242-246` |
| ScreensOff | work starts on AC | `idleScreensWhileWork` | DPMS on | Secure | `Idle.qml:195`, `:247` |
| Secure | password | — | `unlocked()`, `Saver.locked = false`, settling 8 s | Active | `Lock.qml:79-84`, `Saver.qml:25` |
| Active | off step idle | Lock = Never | DPMS off | ScreensOffUnlocked | `Idle.qml:215-222`, `idleLadder.mjs:66` |
| Locked | sleep step idle | no Caffeine, not working, no music (10 s grace) | `kuwai lock --wait && kuwai sleep` | Asleep | `Idle.qml:248-260` |
| Rearm | a step's `after` changes | `wanted` | monitor off and on: counts again from now | (step not idle) | `IdleStep.qml:12` |
| Shell restarted | shell starts | Dim's file exists | `Dim.up()` | Active | `Dim.qml:125` |
| Shell restarted | shell starts | lock flag exists | `lock()` | Locking | `Lock.qml:88-91` |
| Shell restarted | shell starts | screens off | left off (`screensStep` gives "") | ScreensOff | `Idle.qml:242-246` (fixed here) |
| any | `monitoradded`/`removed`, `dpms` | — | `probeDpms()` → `screensOff`, `outputOff` | — | `Saver.qml:48-69` |

### Screen Time's feed (a chart of its own)

| From | Event | Guard | Action | Code |
|---|---|---|---|---|
| Counting | 10 s quiet | — | `stQuietSince = now - 10 s` | `Idle.qml:288-296` |
| Counting | 300 s quiet | not in a call | `idle on --backdate` (the quiet stretch, or since a call or video stopped counting) `--watching` a shown video | `Idle.qml:298-303`, `:334-351`, `screentime.mjs:667-678` |
| Counting | lock, saver, screens off | — | `idle on` and `lock on`, backdated, but never past what a call or a watched video was counting | `Idle.qml:343`, `:354` (fixed here) |
| Idle | input | not away | `idle off` | `Idle.qml:347-349` |
| any | call or watched video stops | — | `stHeldUntil = now` | `Idle.qml:306-307` (was the call alone) |

## Findings

Ranked by what they cost the owner. "Fixed" means a change and a replay test
on this branch.

1. **A lock that hyprlock already holds made the shell retry it every 21 s,
   all night.** Fixed. `Lock.qml:340-355` stands the shell down when hyprlock
   holds the session lock, which sets `Saver.locked` false. Idle's lock step
   is still idle (nobody touched anything), so `onLockedChanged` →
   `syncWarning()` (`Idle.qml:238`) fades again and calls `kuwai lock` 15 s
   later; the shell asks, fails, stands down after 6 s, and so on. Each turn
   runs `faillock`, `fprintd-list`, `hyprctl switchxkblayout`, writes the lock
   flag and flips Screen Time's lock flag. Scenario: the shell restarts while
   you close the lid (an update, a crash, a hot reload), the sleep guard's
   `kuwai lock --wait` finds no shell and starts the hyprlock fallback, the
   shell comes back while you're away. `kuwai lock` now returns at once when
   kuwai's own hyprlock holds a confirmed lock (`bin/kuwai-ctl:567-569`).
   Test: `tests/test_fallback_lock.py::test_a_lock_hyprlock_already_holds_is_not_asked_of_the_shell`.
   Left: a hyprlock that kuwai didn't start (run by hand, Omarchy's own
   `omarchy-lock-screen`) has no pid file or log to confirm it, so that loop
   remains for it (owner decision, finding 6).
2. **A lock, the saver or the screens going off during a call or a watched
   video took back time Screen Time had counted.** Fixed. `stHeldUntil` was
   set only when a call *ended* (`onInCallChanged`), so a lock *during* a call
   backdated over the whole call (up to an hour), and a watched video never
   set it. Scenario: 40 min on a call with no keyboard, close the lid with a
   monitor attached: `lock on --backdate 2400` removes the call. Now the
   backdate is 0 while a call or a shown video is counting, and stops at the
   moment either stopped. Test: `tests/shell/screentime.test.mjs` "a lock or
   saver during a call or a watched video never takes back what was counted".
3. **A shell restart while the screens were off turned them all back on.**
   Fixed. `syncScreens()` woke the screens when `Saver.screensOff`, whoever
   had turned them off; a new shell has `screensDone = false` and a lockedOff
   monitor that isn't idle yet, so the lock coming back from its flag
   (`Lock.qml:88-91` → `onLockedChanged`) woke every screen for 20 min (2 on
   battery). A reload from the live checkout at night is enough. The shell
   now wakes only screens it turned off; Hyprland itself wakes them on any
   key or pointer (`hypr/kuwai/system.lua:6-7`). Test:
   `tests/shell/idle-ladder.test.mjs` "screens off: the shell wakes only…".
4. **A film in a window that holds the screen through Wayland (mpv, imv,
   some browsers) is locked at the hour.** Not fixed (owner decision). The
   compositor honours Wayland inhibitors for the steps that respect them,
   but the shell only knows D-Bus holds (`bin/kuwai-inhibit`), so `watching`
   (`Idle.qml:85`) is false for a windowed mpv, and the anyway step
   (`respectInhibitors: false`, `Idle.qml:171-178`) fades and locks at 60
   min mid-film. `docs/IDLE.md` says a film playing holds the lock. Hyprland
   0.57 reports `inhibitingIdle` per window in `hyprctl clients -j`; reading
   it costs a `hyprctl` call, which the shell has avoided at rest. A one-shot
   check when the anyway fade starts would do.
5. **Under a hyprlock the shell stood down for, the screens never go off.**
   Not fixed. `lockedOff` and `lockRest` need `Saver.locked`
   (`Idle.qml:223-234`), which the stand-down set false, and the unlocked
   off step exists only with Lock set to Never. The fade layer stays on
   (black, under hyprlock) until input. Fix shape: Lock records "hyprlock
   holds it" at stand-down (`Saver.lockedElsewhere`, cleared when hyprlock
   exits) and Idle treats it as locked.
6. **A hyprlock kuwai didn't start still loops (finding 1).** Owner decision:
   treating any running hyprlock as "locked" in `kuwai lock` would also
   trust a hung one, and the sleep guard relies on `kuwai lock --wait`'s
   answer before suspending.
7. **A change of power source while dimmed lights the screens.** Not fixed.
   Unplugging (or a power cut) changes `steps.dim`; `IdleStep` rearms
   (`IdleStep.qml:12`), which disables the dim step, and
   `onEnabledChanged` calls `Dim.up()` (`Idle.qml:160`): every screen back
   to full for the battery's dim time (1 min), then down again. The lock
   also starts counting again from the change. Guarding on `rearming` alone
   would leave the screens dimmed if input comes during the new count;
   needs a small design.
8. **After a resume with no input, the idle steps may not fire again.**
   Speculative. Hyprland's idle timers stop in suspend; if a step was
   already idle before sleep and nothing touches the machine after a wake
   (a wake alarm, lid open without a key), `isIdle` never changes, so the
   sleep step's `onIsIdleChanged` (`Idle.qml:253`) doesn't run and a laptop
   on battery stays awake. Not reproduced; needs the sandbox and a fake
   resume.
9. **Doc drift.** `shell/services/Dim.qml` says the screensaver's
   ten-minute dim calls `down()`/`up()`; nothing but Idle does
   (`grep -rn "Dim\.down" shell`). The saver's long step is
   `screensaverLongMins` (a clock on black, `Screensaver.qml:262-270`).

Screensaver logic (no visual change, other jobs own the file):
`Screensaver.qml:38-49` keeps the saver's own step `wanted` only while
`!Activities.voxBusy`, so a dictation that starts while the saver is up
disables the step; `isIdle` false then runs the wake branch and can set
`wakeGrace` with nobody there. Harmless (250 ms), noted for the owner of
that file.
