# Login → session → lock: the statechart

Written 2026-12-05 from the code. Four machines hand over to each other:
the greeter (greetd starts a Hyprland of its own with `shell/greeter.qml`
on a session lock), the session start (`kuwai-session`, Hyprland, the shell's
unit), the shell's lock (`shell/modules/lock/Lock.qml`), and the sleep guard
(`bin/kuwai-sleepguard`). The handoff marks (`bin/kuwai-handoff-log`) follow
one login through them under `KUWAI_HANDOFF_ID`. Line numbers are this
branch's.

With the opt-in locked start ([BOOT.md](../BOOT.md)) the first login of a boot
skips the Greeter: greetd runs `session-start --locked`, Hyprland starts
locked, and the shell enters at Locking. Its marks are `compositor-up`,
`lock-up` and `first-unlock` under the id `locked-start`. No lock in 30 s, a
lock that can't be kept up, or a dead Hyprland leads to Greeter.

## Chart

```mermaid
stateDiagram-v2
    state Greeter {
        [*] --> Boot
        Boot --> SafeMode: 15 s with no ready/handoff, or Hyprland died
        SafeMode --> TextFallback: the same again (agreety)
        Boot --> Claiming: qs face up, lock requested
        SafeMode --> Claiming
        Claiming --> Ready: secure / write ready
        Claiming --> ClaimTimeout: 6 s not secure / Qt.quit
        ClaimTimeout --> Boot: compositor ends, next attempt
        Ready --> Dimmed: 30 s
        Dimmed --> ScreensOff: 60 s (typed password dropped)
        ScreensOff --> Suspended: 600 s battery, 1200 s AC
        Dimmed --> Ready: input
        ScreensOff --> Ready: input
        Ready --> Authenticating: submit
        Ready --> Countdown: submit while faillock counts
        Authenticating --> Challenge: PAM asks something else
        Challenge --> Authenticating: answer
        Authenticating --> Countdown: faillock message
        Countdown --> Ready: time up
        Authenticating --> Failed: authFailure / error
        Failed --> Ready
        Authenticating --> Leaving: readyToLaunch
        Leaving --> LaunchRequested: 1.1 s / Greetd.launch
        LaunchRequested --> Failed: 8 s no launched
        LaunchRequested --> Launched: launched / unlock, end compositor
        Ready --> Farewell: power hold
        Farewell --> Ready: 1.5 s (suspend) or 30 s
        Launched --> [*]: handoff file, compositor-start exits 0
    }
    Greeter --> Session: greetd runs session-start
    state Session {
        [*] --> Hyprland: mark user-session-exec
        Hyprland --> ShellStarting: hyprland.start, mark hyprland-start-hook
        ShellStarting --> ShellReady: loaded and unit active, mark shell-loaded
        ShellStarting --> ShellFailed: "Failed to load", mark shell-failed
        ShellStarting --> NoMark: 6 s, neither (no mark)
        ShellFailed --> ShellStarting: systemd restart
        ShellFailed --> Broken: 5 starts in 30 s / OnFailure
        Broken --> ShellStarting: a shell file changes
    }
    Session --> Greeter: hyprland.shutdown
    state ShellReady {
        [*] --> Unlocked
        Unlocked --> Locking: lock() (kuwai lock, flag at start)
        Locking --> Locked: secure
        Locking --> Recovering: 3 s not secure
        Recovering --> Locking: shell restarted (lock-recover)
        Recovering --> Hyprlock: second try in 30 s
        Locking --> StoodDown: 6 s and hyprlock runs
        Locked --> Checking: submit / PAM
        Locked --> Finger: fprintd enrolled
        Finger --> Checking: submit (aborts the finger run)
        Checking --> Locked: wrong / try again
        Checking --> LockedOut: faillock
        LockedOut --> Locked: time up
        Checking --> Leaving: success
        Finger --> Leaving: success
        Leaving --> Unlocked: unlockReleaseMs
        Leaving --> Locked: lock() again (sleep guard)
        Locked --> Resurfacing: monitor added
        Resurfacing --> Locking: a screen uncovered: restart
        Locked --> LockDead: shell crash
        LockDead --> Locking: new shell finds the flag
        Hyprlock --> Unlocked: hyprlock unlocked
        StoodDown --> Unlocked
    }
```

## Transitions

| From | Event | Guard | Action | To | Code |
|---|---|---|---|---|---|
| (greetd) | default session | — | run dir, attempt loop | Boot | `greeter/compositor-start:22-29` |
| Boot | 15 s no `ready`/`handoff`, or Hyprland died | — | `kill -KILL`, next attempt with `KUWAI_GREETER_SAFE_MODE=1` | SafeMode | `greeter/compositor-start:30-38` |
| SafeMode | the same | attempt 2 | `cleanup`, `agreety` | TextFallback | `greeter/compositor-start:41-46` |
| Boot | `hyprland.start` | — | `greeter/start` → `qs -p greeter.qml` | Claiming | `greeter/hyprland.lua:3-5`, `greeter/start:31-50` |
| Claiming | `secure` | `KUWAI_GREETER_RUN` | `start --ready` | Ready | `shell/greeter.qml:251-253` |
| Claiming | 6 s | `locked && !secure` | `Qt.quit()` | ClaimTimeout | `shell/greeter.qml:267-275` |
| Ready | idle 30 / 60 / 600–1200 s | `watchIdle` | dim; DPMS off and password dropped; `systemctl suspend` | Dimmed / ScreensOff / Suspended | `shell/greeter.qml:215-245` |
| Ready | submit | password, no countdown, not checking | `createSession` | Authenticating | `shell/greeter.qml:77-95` |
| Authenticating | `authMessage` | other prompt | `challenge` | Challenge | `shell/greeter.qml:136-142` |
| Authenticating | `authFailure` / `error` | — | `fail()`: stop timers, `cancelSession` | Failed → Ready | `shell/greeter.qml:96-111`, `:144-145` |
| Authenticating | `readyToLaunch` | — | `leaving`, `handoff` 1.1 s | Leaving | `shell/greeter.qml:146-153` |
| Leaving | 1.1 s | — | `Greetd.launch([session], [KUWAI_HANDOFF_ID])`, `launchAck` 8 s | LaunchRequested | `shell/greeter.qml:162-170` |
| LaunchRequested | 8 s | — | `fail()` | Failed | `shell/greeter.qml:171` |
| LaunchRequested | `launched` | none | `locked = false`, `start --handoff`, `quitAnyway` 3 s | Launched | `shell/greeter.qml:154-160` |
| Launched | `--handoff` | — | `handoff` file, `hyprctl exit` | (greetd starts the session) | `greeter/start:6-9`, `greeter/compositor-start:40` |
| Session | greetd | — | mark `user-session-exec`, locale from `~/.config/locale.conf` or `/etc/locale.conf` when `LANG` is unset (`hypr/kuwai/locale.lua` again at each config load), `kuwai-session` | Hyprland | `greeter/session-start`, `bin/kuwai-session` |
| Hyprland | `hyprland.start` | not the sandbox | mark `hyprland-start-hook`, session env, `kuwai-shell` | ShellStarting | `hypr/kuwai/startup.lua:14-43` |
| ShellStarting | `start_unit` | — | prepare, env, sleep guard, screen time, restart the unit | (waits 6 s) | `bin/kuwai-shell:198-216` |
| ShellStarting | "Failed to load" in the log | — | mark `shell-failed` | ShellFailed | `bin/kuwai-shell:219-224` |
| ShellStarting | loaded and active | — | mark `shell-loaded` | ShellReady | `bin/kuwai-shell:225-229` |
| ShellStarting | 6 s neither | — | message, no mark | NoMark | `bin/kuwai-shell:232-233` |
| ShellFailed | 5 starts in 30 s | — | `OnFailure`: relock if flagged, Waybar, hypridle | Broken | `systemd/kuwai-shell.service:28-30`, `bin/kuwai-shell:71-88`, `:162-165` |
| any | `hyprland.shutdown` | — | stop kuwai units, unset env | Greeter | `hypr/kuwai/startup.lua:7-12`, `bin/kuwai-session-env` |
| Unlocked | `kuwai lock` | kuwai's hyprlock holds a confirmed lock | nothing | (stays) | `bin/kuwai-ctl:567-569` (fixed here) |
| Unlocked | `kuwai lock` → `lock lock` | — | reset, faillock tally, fprintd check, flag, `locked = true` | Locking | `bin/kuwai-ctl:570`, `shell/modules/lock/Lock.qml:59-77` |
| Unlocked | shell starts | flag exists | `lock()` | Locking | `Lock.qml:87-91` |
| Locking | `secure` | — | recover stamp cleared, entrance | Locked | `Lock.qml:36` |
| Locking | 3 s | not secure | `kuwai-lock-recover` | Recovering | `Lock.qml:331-339` |
| Recovering | — | no hyprlock, flag, no stamp in 30 s | stamp, restart the shell | LockDead → Locking | `bin/kuwai-lock-recover:13-30` |
| Recovering | — | stamp under 30 s | hyprlock fallback, in its own scope | Hyprlock | `bin/kuwai-lock-recover:22-27`, `lib/fallback-lock.sh:24-52` (scope: fixed here) |
| Locking | 6 s | hyprlock runs | `unlocked()` (flag removed) | StoodDown | `Lock.qml:340-355` |
| Locked | submit / finger | — | PAM run (`pamSession.mjs` generation) | Checking / Finger | `Lock.qml:127-184` |
| Checking | `completed` success | live generation | `leaving`, `release` | Leaving | `Lock.qml:204-217` |
| Checking | failure / MaxTries | live | error, recount, finger again in 1.5 s | Locked / LockedOut | `Lock.qml:222-229`, `:98-121` |
| Leaving | `unlockReleaseMs` | — | `unlocked()`, welcome back or the tapped notification | Unlocked | `Lock.qml:49-56`, `:79-84` |
| Leaving | `lock()` | `leaving` | stop `release`, enter again | Locked | `Lock.qml:60-62` |
| Locked | `monitoradded` | — | `relockWait` 2 s → `resurface()` | Resurfacing | `Lock.qml:357-363`, `:266-280` |
| Locked | shell dies | — | Hyprland keeps the lock (`allow_session_lock_restore`), systemd restarts the shell | LockDead → Locking | `hypr/kuwai/system.lua:15-16`, `Lock.qml:87-91` |
| Hyprlock | hyprlock exits 0 | flag unchanged | flag removed | Unlocked | `lib/fallback-lock.sh:44-49` |
| (sleep guard) | `PrepareForSleep(true)` | — | `kuwai lock --wait` until the budget runs out, then release the delay | Asleep | `bin/kuwai-sleepguard:69-78` |
| (sleep guard) | `PrepareForSleep(false)` | lock was missed | hold again, lock, tell | Locked | `bin/kuwai-sleepguard:80-91` |

## Findings

1. **The shell retried a lock hyprlock held, every ~21 s, all night.**
   Fixed; the same finding as `idle.md` 1 (`bin/kuwai-ctl:567-569`, test in
   `tests/test_fallback_lock.py`).
2. **kuwai's hyprlock fallback died with whichever service started it,
   leaving the session lock-dead with no flag.** Fixed. `fallback_lock_start`
   used `setsid -f`, which doesn't leave the caller's cgroup. Started by
   `kuwai-lock-recover` it lived in `kuwai-shell.service` (`KillMode=
   control-group`, `SIGKILL`, `systemd/kuwai-shell.service:52-53`); started by
   hypridle's `lock_cmd` (the shell broken) it lived in `hypridle.service`.
   Six seconds later the shell stood down and removed the lock flag
   (`Lock.qml:350-355`). The next `kuwai restart`, update, crash, or the
   returning shell stopping hypridle (`Idle.qml:31-35`) killed hyprlock:
   Hyprland's "lock screen died" screen, and the new shell, finding no
   flag, didn't lock again; a TTY or five untouched minutes (the idle lock)
   got you out. Now the fallback runs in a scope of its own
   (`systemd-run --user --scope`) whenever the user manager answers, and as
   before when it doesn't. Test:
   `tests/test_fallback_lock.py::test_the_fallback_lock_lives_in_its_own_scope_so_no_restart_kills_it`.
3. **Locking can have no exit.** Not fixed (trigger not reproduced). The 3 s
   and 6 s timers fire once on the rising edge of `locked && !secure`
   (`Lock.qml:331-345`). If `kuwai-lock-recover` gives up (no flag, line 14;
   hyprlock missing or failing, lines 25-26) and no hyprlock runs, the shell
   stays `locked && !secure`: the island hides (`Saver.locked`), Super+L does
   nothing (`lock()` returns at line 60), `kuwai lock --wait` fails, and
   every sleep waits out logind's delay and then says it wasn't locked. Only
   a shell restart leaves it, and that relocks from the flag. Fix shape: a
   last step that gives the lock up (`unlocked()` with a notification) when
   nothing holds it after `lockClaimMs`.
4. **Standing down never ends a PAM conversation in flight.** Not fixed.
   `listen()` starts the fingerprint run at `lock()`, before `secure`
   (`Lock.qml:127-143`); `unlocked()` and the stand-down never abort it. So
   fprintd stays claimed while hyprlock is the locker; `talking` stays true,
   so the next `lock()` skips `listen()`; `asked` isn't reset by `lock()`; a
   later touch completes it and plays the welcome back with nothing locked.
   Rarer now that finding 1 is fixed. The decision fits `pamSession.mjs`.
5. **A login's handoff id follows every later restart, and some outcomes
   leave no mark.** Not fixed (observability). `write_env` keeps
   `KUWAI_HANDOFF_ID` (`bin/kuwai-shell:177`, `:202`), so a recover restart
   or `kuwai restart` appends another `shell-loaded` under the login's id;
   the 6 s timeout (`:232-233`) writes nothing. Reading the handoff log, a
   login that never loaded looks like one that did, later.
6. **A session that exits at once returns to the greeter in silence.** Not
   fixed (design). The greeter keeps nothing of the last launch
   (`shell/greeter.qml:46`); only the journal and the handoff log tell.
7. **`onLaunched` has no guard.** Speculative. After `launchAck`'s `fail()`
   cancelled the session (`shell/greeter.qml:171`, `:110`), a late
   `launched` would still unlock and end the compositor (`:154-160`) under
   the error. Whether Quickshell can emit it after `cancelSession` is
   unconfirmed.
8. **The 3 s recovery restarts a lock that is only slow.** Speculative.
   `claimGuard` is `lockClaimMs / 2` (`Lock.qml:333`, `Theme.qml:565`); a
   lock asked while every screen is DPMS-off (Lock set to Never, then the
   sleep step's `kuwai lock --wait`, `Idle.qml:257`) may not be confirmed in
   3 s.
9. **Another session's `Lock()` locks this one.** `lockSignal` watches
   logind's whole bus for `Session.Lock ()` with no object path
   (`Idle.qml:282`). Low impact on a one-seat laptop.
10. **The flag is written by a process.** Speculative. `lockMarker.request(true)`
    starts `sh` just before `locked = true` (`Lock.qml:70-71`); a crash in
    those milliseconds leaves Hyprland locked with no flag, so the new shell
    doesn't take it back.
11. **Doc drift.** `Lock.qml`'s header says Quickshell's crash handler
    restarts the shell (systemd does; `QS_DISABLE_CRASH_HANDLER=1`) and that
    the flag exists while locked (not while hyprlock holds it).
    `docs/IDLE.md` says `kuwai lock` waits for a slow shell; without
    `--wait` it returns at once. The runtime folder's fallback differs
    between `shell/config/Paths.qml` and the shell scripts (only matters
    without `XDG_RUNTIME_DIR`).
12. Until the sleep guard starts (`bin/kuwai-shell:208`), a sleep from the
    menu right after login isn't guarded; the lid is
    (`hypr/kuwai/resilience.lua:99`).
