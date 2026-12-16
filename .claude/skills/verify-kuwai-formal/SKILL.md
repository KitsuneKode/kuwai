---
name: verify-kuwai-formal
description: Exhaustively model-check kuwai's highest-risk state machines (ActConfirm, DisplayRollback, Dismiss stack, ControlsRegistry security, and IdleLadder) directly against the real .mjs code. Use before landing changes to agent confirmation, display rollback, modal dismissal, UI control exposure, or idle/lock timing.
---

# Formally verify kuwai state machines

`bin/kuwai-verify-states` runs bounded exhaustive breadth-first search (BFS) and Cartesian state-space verification directly on kuwai's production `.mjs` modules (no separate hand-maintained model that drifts from the code). A single run checks **3,480 reachable states** across **22 safety and liveness invariants** in under 200 ms.

## When to run

Run this whenever a change touches any covered file below:

```sh
bin/kuwai-verify-states --self-test
```

Pass `--json` for machine-readable output. Exit code `0` means every invariant held AND every seeded mutation self-test failed as expected.

## Covered files, properties, and harms prevented

| State machine | Covered file & functions | Plain-English promise | Harm prevented if broken | Bounds & assumptions |
|---|---|---|---|---|
| **Agent Confirmation Broker** | `shell/services/actConfirm.mjs` (`createRequest`, `createBroker`: `submit`, `active`, `approve`, `deny`, `denyAll`, `expire`, `poll`, `consumeApproved`) | Queue stays ≤ 8, at most one FIFO head is active, an approved request is consumed at most once, expired requests never execute, and locking/going away denies every pending and approved request. | An agent replaying an old approval, flooding the prompt queue, or mutating the desktop while locked/away. | Exhaustive BFS up to depth 5 over `{submit, fill(10), approve, consume, deny, lock, away, timeout}` (`489` states). |
| **Display Rollback** | `shell/services/displayRollback.mjs` (`beginRollback`, `tickRollback`, `confirmRollback`, `revertRollback`) | Subsequent unconfirmed edits never clobber the original known-good screen snapshot; every active rollback terminates in ≤ 15 ticks reverting all pending screens; confirm/revert leave empty state. | A bad monitor scale/refresh rate locking the user out of a readable display permanently. | Exhaustive BFS up to depth 5 across 2 monitors (`eDP-1`, `DP-3`) and `{scale, rate, reset, tick, confirm, revert}` (`337` states). |
| **Modal Dismissal Stack** | `shell/services/dismiss.mjs` (`createStack`: `push`, `close`, `handleEscape`, `handleOutside`, `handleFocusOut`) | Escape reaches only the top layer (a declining layer blocks propagation), outside press closes at most one layer without leaking clicks unless `passThrough: true`, and focus never restores to a dead item. | Escape closing two surfaces at once or leaking past a clearing search field; focus vanishing into dead widgets. | Exhaustive BFS up to depth 4 over 4 layer profiles (`panel`, `field`, `menu`, `locked`) (`190` states). |
| **Controls Registry Security** | `shell/services/controlsRegistry.mjs` (`createRegistry`: `register`, `snapshot`, `invoke`) | Lock and `shell-auth` surfaces never register; locked snapshots are always empty; `agentSecret` never leaks in `json`, `compact`, or `etag`; `agentHidden` never appears; `agentConfirm` blocks unapproved agent mutations; `since === etag` returns exact unchanged delta. | Secret/password leakage to MCP agents, lock-screen interaction, or unapproved destructive actions. | Exhaustive Cartesian product over `5 surfaces × secret × hidden × confirm × locked × approved` (`160` states). |
| **Idle & Lock Ladder** | `shell/services/idleLadder.mjs` (`ladder`, `fadeLead`) | Whenever Lock is enabled (outside timed presentation/watching), either `lock` or `lockAnyway >= lock` fires; `lockSaver` always precedes `lockedOff`; `fade` leads `lock` by exactly `fadeLead`; battery saver-off suppresses both `saver` and `lockSaver`. | Laptop staying permanently unlocked while an app holds awake, or screensaver trying to render after monitors turn off. | Exhaustive Cartesian product over all `2^6 × 3 × 3 × 2 × 2 = 2,304` hardware/policy configurations. |

## What this does NOT cover

- QML visual layout, Wayland compositor timing, D-Bus races, or Hyprland IPC delivery (covered by `bin/kuwai-sandbox-session`, `bin/kuwai-rehearse`, and `tests/act/`).
- Sequences deeper than the stated BFS depth (5 for `actConfirm`/`displayRollback`, 4 for `dismiss`) or multi-process concurrency in `lib/kuwai_act.py`.

## Reading a failure

When an invariant fails, `bin/kuwai-verify-states` prints the invariant name, the exact detail, and the shortest counterexample trace in the code's own operation names:

```text
✗ actConfirm: VIOLATED replay_consumed (id=...) after 42 states
  counterexample: submit -> approve -> consume -> consume
```

1. **Real bug vs. intentional contract change:** replay the printed trace by hand against the covered `.mjs` file. Never weaken an invariant to make a real bug pass.
2. **If a contract intentionally changed:** update both the invariant in `bin/kuwai-verify-states` AND its matching mutation in `--self-test` so the updated property is still proven able to fail.
3. **Verify on a seeded break:** confirm `bin/kuwai-verify-states --self-test` reports `mutation caught` for every state machine.

## Coverage sync record

- **Last confirmed in sync with code:** `d9f5afa4` (verified 2026-12-16)
- **Wired into CI:** `.github/workflows/shell-check.yml` (`chat-state` job runs `bin/kuwai-verify-states --self-test`) and `tests/shell/formal-states.test.mjs` (`bun test`).
- After editing any covered file, re-run `bin/kuwai-verify-states --self-test` and advance the sync commit above only after confirming the properties still describe the code faithfully. Use `/maintain-formal-verification-skill` to keep this record aligned after wider refactors.
