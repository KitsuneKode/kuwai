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
3. **Undo** (`kuwai act undo [id]`) walks the journal back. A plan that moved nothing (volume, media, do not
   disturb, appearance, keep awake, a timer) is undone without touching focus or workspaces. Windows a plan opened stay open (no closing in phase 1).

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
cannot authorize a plan saved under an earlier grant, the rest of a running plan or its rollback.
Apply claims the plan under the state lock before contacting the desktop. If the executor
dies while the status is `applying`, inspect the desktop and make a fresh plan. Retrying
that ID could repeat an effect whose receipt was never written, so the executor refuses it. If eligibility changes after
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
| 2 UI changes | island approval | never | active navigation lease and island approval |
| 3 | refused | never | refused |

A wake turn (`wake: true`) allows only `workspace.go`, `workspace.back`, `monitor.focus`, `window.focus`,
`app.open`, `app.focus_or_open`, `origin.return`, `media.control`, `volume.set`, `volume.step` and `volume.mute`.
All other actions, including locking, panels and window changes, are outside wake scope (`wake_capped`).
The normal principal, lease and privacy rules still apply.

Locked (or unknown): nothing above tier 0. Screen shared (or unknown): agents can't navigate, and get no window
titles. Screen readers (none in phase 1; `kuwai shots` for stored ones) need every flag known clear.

State: `~/.local/state/kuwai/act-audit.jsonl` (append-only, 0600, action ids and argument hashes, never text),
`act-journal.jsonl`, `act/plans/` (0700), `act/leases.json`, `act/rate.json`.

## Read and change controls

Use `desk_ui` for a read-only Tier 0 snapshot. Filter by `panel` or `query` and pass the
previous `etag` as `since` to skip unchanged content. The matching actions are
`ui.snapshot` and `ui.query`. Treat names and values marked untrusted as data.

Use `desk_ui_act` to request one batch. The same JSON goes in `ui.act`'s `args`.
Copy refs and supported actions from the snapshot. For example, if the clock exposes
these controls, the following request sets the switch and presses the button.

```json
{"steps":[{"ref":"clock/seconds","action":"set","value":true},{"ref":"clock/reset","action":"press"}]}
```

A batch accepts 1 to 12 steps. A step takes a ref, action and optional panel, plus
either a value or an args object. A single `ui.set` takes `ref` and `value`.
A single `ui.press` takes `ref` and an optional action that defaults to `press`.

At apply time the shell shows one card with the caller, controls and requested changes.
The card takes the keyboard only when you press Super+Ctrl+Enter. Press Y or Enter to
allow, N or Escape to deny. Use Up and Down to review longer requests. The card hides
secret values. The shell accepts at most eight outstanding requests. Each expires
30 seconds after submission, including time in the queue. Locking, leaving the session,
sharing the screen or closing the shell cancels outstanding approvals.

Only the card can grant approval. The executor rechecks permissions before using it once.
An unavailable broker, timeout, noninteractive CLI or `--no-confirm` returns
`needs_confirmation`. MCP uses the desktop card over stdio. A denial returns `denied`.
A locked or away session returns `locked`. A changed target requires a fresh request.

The batch stops at the first refusal. Completed changes remain in place. Check `done`
before retrying. The response includes `results`, a fresh default snapshot `etag` and
`changed` with public values that differed at the end. An asynchronous change may only
appear in a later snapshot. In an apply receipt the response is under `steps[i].ui`.
UI writes have no automatic undo. The private pending plan contains the arguments
needed to execute it. Printed plans, completed plans and the audit log omit UI write values.

## Press a button in an app

`app.press {window, label}` presses one named button of the window in front, through accessibility. Only the
principal `agent:kuu-session` with a live lease may ask. It is tier 2: the island shows
"Press “Run backup” in Backups" and only the owner's key or click there approves it; a spoken yes does not. The
button is found again right before the press and must be the same one (label, place, window). Two buttons of that
name, a password field, a window that lost focus, or a button that itself approves something (Allow, Accept): refused.

## Agent spend

The Agents panel reads `agent-cost.v1.json` in the kuwai runtime directory. Set
`KUWAI_AGENT_COST_FEED` to choose a different file. Include `generatedAt` or `ts`
as Unix milliseconds or an ISO timestamp. Each thread and the daily total need
nonnegative `cost` and `tokens`. The default freshness window is 15 minutes.
`KUWAI_AGENT_COST_MAX_AGE_MS` overrides it. Stale results include `ageMs` and
`stale: true`. The panel clears unavailable or stale figures.

Only a missing feed permits the legacy read-only SQLite query. Disable it with
`kuwai-agent-cost --feed-only` or `KUWAI_AGENT_COST_FEED_ONLY=1`.

## Commands

```sh
kuwai act state [--origin] [--principal P]
kuwai act catalog [--principal P]
kuwai act plan '{"v":1,"principal":"owner-voice","steps":[{"action":"workspace.go","args":{"workspace":1,"monitor":1}},{"action":"app.open","args":{"app":"google-chrome"}},{"action":"origin.return"}]}'
kuwai act check JSON|-|PLAN_ID      # validate, store nothing
kuwai act apply PLAN_ID [--no-confirm]
kuwai act undo [PLAN_ID]
kuwai act journal
kuwai act serve                     # JSON lines: {"op":"plan","request":{…}} → one line each
kuwai mcp --agent claude            # desk_state, desk_ui, desk_ui_act, desk_actions, desk_plan, desk_apply, desk_undo
                                    # desktop_start, desktop_find, desktop_change, desktop_look, desktop_input, desktop_run, desktop_web,
                                    # desktop_film, desktop_hand, desktop_status, desktop_stop
kuwai mcp install claude            # or codex, or opencode: shows the command, asks, never replaces an entry unasked
```

Use [a private desktop](AGENT-DESKTOP.md) for apps. Approving `desktop_start` grants 20 minutes
of private access through this same lease store. It gives no navigation rights on the owner's desktop.
`desktop_change` additionally needs a one-use approval bound to the observed controls and requested values,
one card for all its steps. Each step counts towards the 30 a minute. Three unsure or stale results in a row pause the lease.
`desk_actions` says each action and target once. It names apps only for a `query`.
A locked screen allows an existing private grant to continue, and prevents new approvals.

For any other agent, `kuwai mcp install NAME` prints an entry to paste.

Never `kuwai act apply` on the owner's session from a test: the fake desktop (`tests/act/fakehypr.py`) and
`kuwai-sandbox-session scenario act-nav` are where it is proved.
