# kuwai act: typed, verified desktop actions

Voice (shuush F10, later the wake word), Kuu and outside agents (Claude Code, Codex, T3 over MCP)
drive the desktop through one executor. The safety lives there, never in whoever wrote the plan.

## Contracts (`contracts/`, fixtures in `contracts/fixtures/`)

| Contract | What | Made by |
|---|---|---|
| `actions.v1` | the catalog: id, args (JSON Schema, `x-enum` slots filled from the live desk), tier 0–3, principals, undo kind, pre/post predicates, timeout, idempotent, reads_screen, sinks, the socket2 events a step waits for | `lib/kuwai_act_catalog.py` (the one table; `kuwai verbs` and `kuwai do` are generated from it) |
| `desk.v1` | monitors (ordinal left to right), workspaces (kuwai's 1–10 per screen), clients (titles wrapped `{"untrusted": true}`), focus, `session.v1`, privacy flags (`null` = unknown = set) | `lib/kuwai_desk.py` from `hyprctl -j` shapes |
| `plan.v1` | a request (`principal`, `steps`, optional `origin`, `wake`) and the stored plan (resolved steps, tier, fixed-string summary, hash) | `kuwai act plan` |
| `result.v1` | receipts, outcomes, and requests for clarification (`ask`) | `kuwai act apply` / `undo`, also `plan` / `check` for an ask |
| `session.v1` | + `open_panel` (additive) | `shell/services/KeyOwner.qml` |

## How a plan runs

1. **Plan**: every step must be in the catalog, its args in the live enums; the principal and tier pass the
   matrix below; privacy fails closed. `$origin` (monitor, workspace, window) is bound now, or taken from the
   caller's own `origin` (captured with `kuwai act state --origin` when the owner started speaking).
   Words (`laptop`, `left`, `right`, `focused`, `$origin.*`, ordinals) resolve at plan time.
2. **Apply** re-plans against the desktop now: if anything resolves differently nothing runs and the new plan
   comes back (`changed: true`). Then per step: snapshot, pre, act, wait for Hyprland's event (bounded by the
   step's timeout), post. A pre that fails is re-resolved once; if it still fails the plan stops. A post that
   fails puts back the plan's reversible steps and the focus/workspaces it started from while permission holds.
3. **Undo** (`kuwai act undo [id]`) walks the journal back. Windows a plan opened stay open (no closing in phase 1).

Only enumerated, pattern-checked values reach Hyprland's dispatch; everything else reaches a command as an argument.

## When the caller needs to act

**Ask.** A reference with multiple matches returns `ok: false`, `status: "ask"` and
`error: {code: "ask", say, step, field, candidates}`. See [the example](../contracts/fixtures/result.v1.ask.json).
The step index starts at zero. Each candidate has a stable desk `id` and a display `label`.
Labels use app IDs, workspace numbers and monitor names. They never contain titles or monitor descriptions.
Plan and check create no plan on an ask. Apply includes the original `plan_id`, which is now spent.
An ask or refusal runs no desktop effects. Get the owner's choice and submit a fresh request.

| `error.field` | When | How to use a choice |
|---|---|---|
| `window` | An app reference or `app.focus_or_open` matches multiple windows | Use the address in `args.window`. For `app.focus_or_open`, submit `window.focus` with that address. Candidates also include the monitor and absolute workspace ID. |
| `monitor` | A word such as `external` matches several outputs | Set `args.monitor` to the chosen connector ID. |
| `workspace` | Several existing per-screen workspaces have that local number and the monitor was omitted | Keep the local number and set `args.monitor` to the candidate's `monitor`. The candidate ID is the absolute workspace ID. |

**Stopped.** The executor rechecks principal, current catalog tier, wake scope, lease and privacy before
every write, including retries, follow-up focus, undo and automatic rollback. A replacement lease
cannot authorize the rest of a running plan or its rollback. If eligibility changes after
an effect, apply returns [`status: "stopped"`](../contracts/fixtures/result.v1.stopped.json) with the reason
in `error.code` (for example `privacy_sharing` or `lease_required`). An ambiguity that first appears
mid-plan also stops execution and carries the same `error.code: "ask"` and choices. Inspect the receipts
before planning the remaining work. A step with `partial: true` sent only part of a compound action.
No further effects run after a denial, including attempts to restore focus. A blocked automatic rollback
reports `undone.ok: false` and `undone.error`. Explicit undo returns `refused` before any write or
`undo_partial` after a write, with the policy error. It can be requested again once permission returns.

## Who may do what

| Tier | owner-voice / owner-key | kuu | agent:NAME |
|---|---|---|---|
| 0 read | yes | yes (never the screen) | yes |
| 1 navigation | yes (wake subset below) | suggests only | with a lease the owner grants (`kuwai act lease grant agent:NAME --ttl S`), 2 plans/s and 30 steps/min, paused after 3 failed posts in a row; never panels (they take the keyboard) or the lock |
| 2, 3 | refused in phase 1 (no confirmation cards yet) | never | refused |

A wake turn (`wake: true`) allows only `workspace.go`, `workspace.back`, `monitor.focus`, `window.focus`,
`app.open`, `app.focus_or_open`, `origin.return`, `media.control`, `volume.set`, `volume.step` and `volume.mute`.
All other actions, including locking, panels and window changes, are outside wake scope (`wake_capped`).
The normal principal, lease and privacy rules still apply.

Locked (or unknown): nothing above tier 0. Screen shared (or unknown): agents can't navigate, and get no window
titles. Screen readers (none in phase 1; `kuwai shots` for stored ones) need every flag known clear.

State: `~/.local/state/kuwai/act-audit.jsonl` (append-only, 0600, action ids and argument hashes, never text),
`act-journal.jsonl`, `act/plans/` (0700), `act/leases.json`, `act/rate.json`.

## Commands

```sh
kuwai act state [--origin] [--principal P]
kuwai act catalog [--principal P]
kuwai act plan '{"v":1,"principal":"owner-voice","steps":[{"action":"workspace.go","args":{"workspace":1,"monitor":1}},{"action":"app.open","args":{"app":"google-chrome"}},{"action":"origin.return"}]}'
kuwai act check JSON|-|PLAN_ID      # validate, store nothing
kuwai act apply PLAN_ID
kuwai act undo [PLAN_ID]
kuwai act journal
kuwai act serve                     # JSON lines: {"op":"plan","request":{…}} → one line each
kuwai mcp --agent claude            # desk_state, desk_ui, desk_actions, desk_plan, desk_apply, desk_undo
```

Never `kuwai act apply` on the owner's session from a test: the fake desktop (`tests/act/fakehypr.py`) and
`kuwai-sandbox-session scenario act-nav` are where it is proved.
