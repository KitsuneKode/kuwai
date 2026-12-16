# Persistent display rollback and unified system sync

Display scale and refresh-rate edits start a 15-second rollback owned by the persistent `Display` service so switching Settings tabs or closing Settings never loses auto-revert; root-owned system pieces (greeter, `kuwai-auth` pin, units) report drift and sync in one command.

## Sub-features

- `display-persistent-rollback` keeps the 15s countdown alive across Settings tab changes and closes, showing an island Keep/Revert card when Settings closes.
- `display-snapshot-guard` preserves the original known-good display snapshot in `display.lua` if a second unconfirmed change is applied.
- `system-status-sync` reports drift via `kuwai system status --json` and syncs all drifted root pieces in one polkit/sudo prompt via `kuwai system sync --stable`.

## How to get to it (user POV)

- Open Settings → Displays, change a monitor's scale or refresh rate, then switch tabs or close Settings: the 15s Keep/Revert banner stays visible (in Settings or as an island card) and auto-reverts if unconfirmed.
- Open Updates panel (or run `kuwai system status`) to see greeter/root drift and run `kuwai system sync --stable`.

## Driving it with kuwai-sandbox-session

Preconditions:

- Sandbox `<id>` is running with `--monitors dual`.

- **Verify rollback state persistence.** Open Settings → Displays inside sandbox `<id>`, trigger a scale change, close Settings (`ipc <id> island close`), and capture the top island (`capture <id> --output HEADLESS-1 --out <evidence>/rollback-card.png`). Confirm the Keep/Revert card appears and auto-reverts after 15 s if untouched.
- **Verify unit & formal guarantees.** Run `bin/kuwai-verify-states`, `bun test tests/shell/display-rollback.test.mjs`, `lua tests/hypr/test_display_settings.lua`, and `python -m pytest -q -p no:cacheprovider tests/test_kuwai_system.py`.
- **Verify read-only system status.** Run `bin/kuwai system status --json` and `bin/kuwai system sync --stable --dry-run --json` (both unprivileged and read-only).
- **Proof.** Retain `rollback-card.png` and JSON stdout from `kuwai system status --json` and `--dry-run --json`.

## Gotchas

- Never run `kuwai system sync` without `--dry-run` in automated tests; real root sync requires user polkit authorization.
- Hardware monitor modes (`DP-3` HDR / 144Hz EDID) differ from headless virtual outputs; verify exact mode lists on hardware.
