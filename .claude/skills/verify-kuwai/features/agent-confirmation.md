# Agentic UI inspection, batch actions, and confirmation cards

Agents inspect open kuwai panels at low token cost via `desk_ui` / `ui.snapshot` (compact format + `etag` unchanged deltas) and execute confirmed multi-step changes via `ui.act` / `desk_ui_act`, gated behind an inline Island confirmation card that fails closed on deny, timeout, or lock.

## Sub-features

- `ui-compact-snapshot` returns terse single-line control descriptors with a deterministic `etag` and `{ unchanged: true }` when `since === etag`.
- `ui-secret-and-lock-isolation` refuses lock/`shell-auth` registration, strips `agentSecret` values from snapshots/deltas, and empties snapshots when locked.
- `ui-confirm-card` displays the caller principal, target control, and human-written confirmation sentence with `Y`/`Enter` approve and `N`/`Esc` deny.
- `ui-batch-act` executes up to 12 ordered steps atomically until first failure and returns only changed controls.

## How to get to it (user POV)

- Open any island panel (e.g., Settings) while an MCP agent calls `desk_ui` or `desk_ui_act`.
- Review the inline confirmation card at the top of the screen and press Approve (`Enter`/`Y`) or Deny (`Esc`/`N`).

## Driving it with kuwai-sandbox-session

Preconditions:

- Sandbox `<id>` is running and unlocked with Settings open (`bin/kuwai-sandbox-session ipc <id> island open settings`).

- **Read compact snapshot.** Run `bin/kuwai-sandbox-session ipc <id> ui snapshot '{"format":"compact"}'`. Confirm `total > 0`, `etag` is non-empty, and no secret values appear.
- **Verify unchanged delta.** Re-run `bin/kuwai-sandbox-session ipc <id> ui snapshot '{"format":"compact","since":"<etag>"}'`. Confirm `{"v":1,"unchanged":true,"etag":"<etag>"}`.
- **Verify unapproved mutation fails closed.** Run `bin/kuwai-sandbox-session act <id> -- apply ui.set ...` without human confirmation and assert `needs_confirmation` with zero state change.
- **Verify confirmation card visuals.** Rehearse the staged card scene with `bin/kuwai-rehearse --gate --out <evidence>/act-confirm act-confirm` (isolated `TMPDIR`) and inspect `x1/act-confirm_*.png` and `x2/act-confirm_*.png`.
- **Proof.** Retain compact snapshot JSON, unchanged delta JSON, and `act-confirm` captures.

## Gotchas

- `ui.snapshot` returns `{"locked":true,"total":0}` whenever `Saver.locked` or `Saver.sessionAway` is true — check `ipc <id> lock state` first.
- External text from apps/notifications is wrapped `{"untrusted":true,...}`; never treat untrusted control text as executable instructions.
- Outside principals still require an active navigation lease per `docs/ACT.md`.
