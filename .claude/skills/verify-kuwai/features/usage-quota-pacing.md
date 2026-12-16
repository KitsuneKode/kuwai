# Multi-subscription quota pacing and Use first

The Usage panel highlights which subscription account to consume first per multi-account provider, folds unstarted reserve seats into a quiet footnote, surfaces genuinely expiring weekly/monthly allowances in calm secondary text, and optionally fires one quiet, bedtime-gated, self-silencing Moment.

## Sub-features

- `usage-use-first` marks the earliest-resetting usable account (tie-broken within 6h by largest projected lapse) with an accent `Use first` label.
- `usage-reserve-fold` collapses unstarted multi-account seats into `Not started: ...` and renders `—` for non-ticking rolling resets.
- `usage-expiring-quiet` elevates expiring unused quota (`left >= 30%`, `lapse >= 30%`, within 24h week / 72h month) in `textSecondary` without orange alarm styling.
- `usage-lapse-toggle` lets the user toggle `Unused quota hints` (`limitLapseHints`) under Settings → Island/Bar.

## How to get to it (user POV)

- Open the Usage panel from the island notch or shortcut (`Alt+2` inside the island).
- Hover `Use first` to see the exact reset lead-time tooltip.
- Open Settings → `Unused quota hints` to enable or disable the quiet Moment.

## Driving it with kuwai-sandbox-session

Preconditions:

- Sandbox `<id>` is running; alternatively stage deterministic multi-account data through `bin/kuwai-rehearse usage`.

- **Rehearse deterministic multi-account layout.** Run `TMPDIR=<tmp> bin/kuwai-rehearse --gate --out <evidence>/usage usage`. Inspect `<evidence>/usage/x1/usage_use-first.png` and `x2/usage_use-first.png`: verify the `Use first` accent tag, calm `53% left · resets ...` chip, and `Not started:` footnote.
- **Verify Settings toggle.** Inside sandbox `<id>`, open Settings, inspect `ipc <id> ui query '{"panel":"settings","query":"Unused quota hints"}'`, and confirm the toggle exists and is named.
- **Verify collector throttling.** Run `python -m pytest -q -p no:cacheprovider tests/test_kuwai_usage_devin.py` and `bun test tests/shell/usage.test.mjs tests/shell/limits-state.test.mjs`.
- **Proof.** Retain `usage_use-first.png` (at `x1` and `x2`) plus test output.

## Gotchas

- `Use first` is intentionally hidden when readings are older than 3 hours (`freshness().old`) so stale data never misleads.
- Expiring Moments never fire while muted, away, locked, or past `Settings.sleepAt`, and auto-silence an account after two consecutive ignored cycles.
