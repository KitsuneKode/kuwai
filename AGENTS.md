# Working on kuwai (for coding agents)

kuwai is a Hyprland desktop: `hypr/` (the session, Lua, Hyprland 0.57) and
`shell/` (the island, panels, notifications, lock, login face; Quickshell/QML).
`bin/` and `lib/` are its helpers, `greeter/` and `system/` the two parts that
need root, `tests/` the suites. `refs/` holds other projects' clones for
reading only: never edit, never copy code from a GPL one.

## Read first

- `docs/DESIGN.md` and `shell/config/Theme.qml`: the design system. Never type a
  size, duration or colour Theme already names (`bin/kuwai-tokens --check`).
- `.claude/skills/kuwai-ui/SKILL.md`: how every surface is built (motion,
  gestures, type, states, cost).
- `.claude/skills/verify-kuwai/SKILL.md`: how to prove a change on the live
  session without touching the owner's pointer, keyboard, focus or media.
- `docs/design/REHEARSAL.md`: how a panel is looked at before the session sees
  it. A new panel or a new state gets a scene in `tests/ui/scenes.json`.
- `docs/PLAN-kuwai.md`, `docs/PLAN-launch.md`: what is in flight and in what order.

## The live session is the owner's

Check which tree the running shell uses. Stable has `devWatch` off and exposes
only `test compile` on the `test` IPC target. Dev checkouts load the full
`TestHook` for `bin/kuwai-check --shots` and watch files while unlocked.
Saving under the active dev tree's `shell/` reloads the desktop. Work in
`.worktrees/<name>/`, check there, then bring the change over in one go.
`bin/kuwai-rehearse` stages its own scenes in isolation on either channel.

- Never type synthetic text, move the pointer, open a keyboard-grabbing panel,
  or play/pause media to test. Use `qs ipc -p shell call test …` and `grim`.
- To drive the shell with a real pointer, keyboard, layer-shell, several
  monitors or a `hypr/` change, use `bin/kuwai-sandbox-session`
  (`docs/AGENT-OS.md`), not the live session.
- A failed reload keeps the old shell running and says so only in the log
  (`qs log -p shell | grep -nE "Failed to load|Configuration Loaded" | tail -2`).

## Checks (all must pass before a change is done)

```sh
python -m pytest -q -p no:cacheprovider tests      # helpers, updater, installer, greeter, security lints
bun test                                           # shell logic (bunfig.toml scopes it to this repo)
for t in tests/hypr/test_*.lua; do lua "$t"; done  # Hyprland config logic
bin/kuwai-tokens --check                            # literals never go up
bin/kuwai-comments --check                          # comments never go up (docs/decisions/ADR-010-comment-ban-and-ratchet.md)
bin/kuwai-omarchy-ratchet --check                   # Omarchy is named only in its adapter (docs/OMARCHY.md)
bin/kuwai-check                                     # the running shell: load, orphans, idle, memory, CPU, compile
bin/kuwai-rehearse --changed --gate                 # the scenes your change can move, pictured and judged (then open the sheet)
```

A job runs `bin/kuwai-rehearse --changed` or prefix filters (`bin/kuwai-rehearse
usage calendar`), never the full gate; the coordinator runs the full gate
(`bin/kuwai-rehearse --gate`) once per landing. One rehearsal runs on the
machine at a time: a run takes a slot (`full` or `targeted`, one each) and
waits, saying who holds it, when its pool is full (`--no-wait` exits 75
instead). Check `pgrep -af kuwai-rehearse` before you start one, give it its
own TMPDIR and `--out`, and never stop another agent's run.

## Rules that came from real failures

- The shell is `kuwai-shell.service`: start, restart and stop it with `kuwai
  restart` / `kuwai stop` (or `bin/kuwai-shell`), never `qs kill`, `killall qs`
  or a bare `qs` (that loads `~/.config/quickshell`, not kuwai). systemd
  restarts it within a second and stops everything it started with it.
- What the shell opens for the user (an app, a link, a file, a terminal) goes
  through `Apps.open` / `Apps.run` / `Apps.launch` (`shell/services/Apps.qml`),
  so a shell restart never closes it. `tests/session/test_shell_unit.py`.
- Text from outside the shell goes in a `Label`, or a `Text` with
  `textFormat: Text.PlainText`. Markup is built only from escaped strings.
- A value reaches a command as an argument (`["sh", "-c", script, "sh", value]`),
  never pasted into the script.
- Links are opened only after `Links.safeLink` (`shell/services/links.mjs`: the
  web and mail; `Turn.safeLink` is the same function). `tests/security/test_links.py`.
- A surface that isn't showing isn't mapped (1×1 or a `LazyLoader`); a helper
  that isn't needed isn't running; a streaming helper starts under
  `setpriv --pdeathsig`.
- Nothing under `greeter/` or `system/` runs as root what a user-writable file
  can change.
- A length that holds text is `Theme.sp(n)` (it grows with Text size); a
  message never names a helper, an exit status or a path.
- Commit only when asked; the stable channel moves only with `bin/kuwai promote`.
- Five agents each ran the full rehearsal at once (2026-12-03): eight minutes
  apiece, load 10–20, a slow desktop and agent providers failing their health
  probe. Hence the slots and `--changed` above; a rehearsal and everything it
  starts run at nice 10 in the idle I/O class.
- Never delete run folders by glob in a shared temporary folder (`rm -rf
  ~/.cache/kw/tmp/kuwai-rehearsal-*`): other sessions' live runs are in it, and
  theirs crash with a missing `runtime.log`. Give a run its own TMPDIR or
  `--out` and remove only that; finished runs are reaped by
  `lib/kuwai_leftovers.py`, which never touches a folder whose owner lives.
- Tests never reach the live session: `tests/conftest.py` gives each run its
  own runtime folder and dead bus addresses, and stops the run if `systemctl
  --user` or a bus still answers. Fake every session helper a test runs, and
  start its environment from nothing rather than `{**os.environ}`.
