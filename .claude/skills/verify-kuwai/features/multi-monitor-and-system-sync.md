# Multi-monitor moves and mixed-DPI screenshots

Window and workspace monitor transfers wrap cleanly on dual-monitor setups without silently renumbering other workspaces, and Reaper's freeze-shot picker tracks Hyprland global cursor coordinates so dragging across mixed-DPI monitors (`1.333x` ↔ `1.0x`) never clips or cancels.

## Sub-features

- `monitor-move-ergonomic` moves the active window or active workspace to the next/previous monitor with clean wrapping on 2-monitor layouts and preserves layout order.
- `screenshot-mixed-dpi-drag` drags freely across `eDP-1` (`2560x1440 @ 1.333x`) and `DP-3` (`2560x1440 @ 1.0x`) without coordinate drift or surface-leave cancellation.

## How to get to it (user POV)

- Use the directional or next/previous monitor keybindings from `docs/manual/keybindings.md` (`Super+Ctrl+Alt+Arrow` or next/previous screen shortcuts) to move a window or workspace across displays.
- Press the screenshot bind (`Print` / `Super+Ctrl+K`) and drag a selection box within a fractional-scale monitor or across the monitor seam.

## Driving it with kuwai-sandbox-session

Preconditions:

- Sandbox `<id>` is running with `--monitors dual` (mixed-DPI if configured).

- **Verify Lua monitor & workspace rules.** Run `lua tests/hypr/test_monitor_keys.lua`, `lua tests/hypr/test_monitor_moves.lua`, and `lua tests/hypr/test_nav_keys.lua`.
- **Verify multi-monitor sandbox transitions.** In sandbox `<id>`, launch two windows, dispatch monitor moves, and compare `bin/kuwai-sandbox-session hypr <id> workspaces` and `clients` before and after to prove no unrelated workspace IDs were shifted.
- **Verify Reaper mixed-DPI crop math.** Run `cargo test -p reaper-overlay --quiet` in `~/Projects/reaper` (covers `mixed_dpi_cross_monitor_drag_preserves_full_extent_both_directions`).
- **Proof.** Retain `workspaces`/`clients` JSON before/after and test stdout.

## Gotchas

- Live fractional-scale `grim`/`screencopy` quirks on Intel+NVIDIA hybrid GPUs (`eDP-1` @ 1.333x + `DP-3` @ 1.0x) must be spot-checked on real hardware when changing capture code; sandbox uses software/i915 headless outputs.
