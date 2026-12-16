# kuwai verification feature map

This directory is the maintained user-POV verification map for kuwai. Read this index before driving kuwai, then follow the feature file matching your change.

## Baseline preconditions

- Confirm host qualification once: `bin/kuwai-sandbox-session doctor` (`"qualified": true`).
- Boot an isolated headless Hyprland + Quickshell session from the checkout under test:
  `bin/kuwai-sandbox-session start --worktree <path> --monitors dual` (or `--monitors single`).
- Wait for the island layer to map: `bin/kuwai-sandbox-session wait <id> --layer kuwai-islandbar`.
- Never drive the owner's live desktop pointer, keyboard, focus, or media. Use `bin/kuwai-sandbox-session` for every interactive journey; keep live-session checks strictly read-only (`bin/kuwai-check`, `bin/kuwai system status`).
- Store proof artifacts outside the sandbox temp dir (e.g. under `~/.cache/kw/verify-<run-id>/` or the session scratch folder) so `bin/kuwai-sandbox-session stop <id>` never deletes the evidence.

## Driving conventions

- Prefer `bin/kuwai-sandbox-session ipc <id> ...`, `bin/kuwai-sandbox-session act <id> ...`, and `bin/kuwai-sandbox-session scenario --id <id> <name>` over raw pixel coordinates.
- When sending pointer/keyboard input, run `bin/kuwai-sandbox-session selftest <id>` first to prove pointer placement is accurate within 2 px.
- Verify side effects (state dumps, `desk_ui` snapshots, config files, Hyprland JSON, logs) alongside visual captures.
- Always run `bin/kuwai-sandbox-session stop <id>` in cleanup (even after failed attempts) and verify proof files remain on disk afterward.

## Proof and skip reporting

- Capture both the action and the resulting state, not only the final frame.
- UI proof includes a `capture` PNG (with `--layers` when layering matters) and an IPC/UI snapshot dump.
- CLI/IPC proof includes the exact command, JSON stdout, and exit code.
- Hardware-only surfaces (`DP-3` HDR, `eDP-1` backlight, PipeWire audio hardware, PAM greeter login) cannot be driven in the headless sandbox; mark them explicitly as hardware-only instead of claiming sandbox coverage.

## Feature entry contract

Each feature file has an H1 title, a one-paragraph user-facing summary, and four H2 sections in order:
1. `Sub-features`
2. `How to get to it (user POV)`
3. `Driving it with kuwai-sandbox-session`
4. `Gotchas`

## Features

- [Island notch, fullscreen layers & paused media](island-notch.md)
- [Agentic UI inspection, batch actions & confirmation cards](agent-confirmation.md)
- [Multi-subscription quota pacing & Use first](usage-quota-pacing.md)
- [Persistent display rollback & system sync](settings-display-rollback.md)
- [Clipboard, wheels, focus rings & scrollbars](clipboard-and-wheels.md)
- [Multi-monitor moves & mixed-DPI screenshots](multi-monitor-and-system-sync.md)
