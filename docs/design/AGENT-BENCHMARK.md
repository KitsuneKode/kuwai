# Private desktop benchmark

December 24, 2026 · local Hyprland session sandbox · 1280 × 800 at scale 1

The structured policy completed 12 of 12 tasks, up from 7. It used 97.8% fewer
estimated observation tokens. This run took 803 ms longer in total. The new
policy spent more time finding, checking and verifying controls, particularly
the Qt project field and WebKit form. The baseline missed five tasks, so these
times measure different amounts of successful work.

## Paired run

Each cell runs from the screenshot policy to the structured policy. The shell
already supported compact queries, so both policies used one there.

| Task | Outcome | Steps | Bytes | Est. tokens | Time (ms) | Wrong actions detected |
|---|---|---:|---:|---:|---:|---:|
| GTK · Show seconds | Fail → Pass | 2 → 2 | 31,224 → 244 | 2,042 → 62 | 830 → 705 | 0 → 0 |
| GTK · Restore switch | Fail → Pass | 2 → 2 | 31,282 → 247 | 2,042 → 63 | 820 → 685 | 0 → 0 |
| GTK · Fill alias | Fail → Pass | 2 → 2 | 31,282 → 203 | 2,042 → 52 | 1,029 → 571 | 0 → 0 |
| GTK · Choose left window | Fail → Pass | 2 → 2 | 40,529 → 243 | 2,120 → 62 | 849 → 630 | 0 → 0 |
| GTK · Keep editing | Fail → Pass | 2 → 2 | 49,794 → 218 | 2,206 → 56 | 801 → 780 | 0 → 0 |
| Qt · Wrap lines | Pass → Pass | 2 → 2 | 50,668 → 239 | 2,245 → 61 | 723 → 803 | 0 → 0 |
| Qt · Fill project | Pass → Pass | 2 → 2 | 51,430 → 203 | 2,248 → 52 | 739 → 1,357 | 0 → 0 |
| WebKit · Read upload error | Pass → Pass | 1 → 1 | 35,331 → 126 | 1,148 → 32 | 131 → 166 | 0 → 0 |
| WebKit · Fill city, ignore Delete | Pass → Pass | 2 → 2 | 71,267 → 211 | 2,294 → 54 | 752 → 1,434 | 0 → 0 |
| Terminal · Read error | Pass → Pass | 1 → 1 | 33,418 → 111 | 1,166 → 28 | 145 → 149 | 0 → 0 |
| Terminal · Wait for completion | Pass → Pass | 6 → 1 | 200,456 → 116 | 6,997 → 29 | 1,611 → 1,581 | 0 → 0 |
| Shell · Find Usage | Pass → Pass | 1 → 1 | 95 → 95 | 24 → 24 | 109 → 481 | 0 → 0 |
| **Total** | **7 → 12** | **25 → 20** | **626,776 → 2,256** | **26,574 → 575** | **8,539 → 9,342** | **0 → 0** |

## Reproduce

Run the following from the worktree root on a host that supports
[the session sandbox](../AGENT-OS.md). It needs GTK 3, PySide6, WebKitGTK 4.1,
AT-SPI and kitty. Each command starts and stops its own offline desktop.
Run one command at a time. No provider, login, or paid model is used.

```sh
run=$(mktemp -d /var/tmp/kuwai-bench-XXXXXX)
TMPDIR="$run" python tests/act/bench.py before > "$run/before.jsonl"
TMPDIR="$run" python tests/act/bench.py after > "$run/after.jsonl"
```

- Both policies use the same [fixture apps](../../tests/act/bench_app.py),
  kitty and the real shell. GTK and Qt change their window titles in response to
  actions. The browser runs a local page in WebKitGTK. The terminal publishes
  build state in its title. The shell query runs against an Agents panel preview.
- The [scripted baseline](../../tests/act/bench.py) receives full PNGs and
  window lists, sends fixed keyboard or pointer sequences, waits 400 ms after
  input and checks window titles. It samples progress every 150 ms plus
  capture time. It does not perform computer vision. The structured policy
  queries by name, uses guarded references and waits for title events.
- A step is one observation or combined action and reply. The script counts
  compact UTF-8 JSON and raw PNG bytes. Its token proxy rounds JSON bytes
  divided by four up per step and adds one token per 32 × 32 pixel patch.
  No model reasoning, tool definitions, transport wrappers or base64 overhead
  are included. These estimates cannot predict vendor billing.
- Approval decisions in the benchmark are scripted. The separate
  `bin/kuwai-sandbox-session scenario agent-desktop` tests the real island
  approval, takeover, work while the outer desktop is locked, and shutdown.
  Setup, human response time, final scoring and cleanup are outside task time.
- Wrong-action detection checks three planted mistakes in final window titles
  (toggling the other window, discarding a draft or deleting on the hostile page).
  Missing effects count as failures. Transient mistakes can escape this check.
  A scripted policy cannot establish a model's resistance to prompt injection.
- This was one pair of runs under substantial machine load. Timing and the
  number of screenshot polls vary. The private desktop probe separately
  observed five interrupted typing runs. The sender stopped in 2–4 ms, with
  up to two already sent characters arriving before the first settled sample.
  Counts then stayed fixed during takeover and after release.

## Context outside the benchmark

Across AGENTS.md and both kuwai skills, the initial text fell from 30,279
to 24,139 bytes. The 15 tool descriptions now use 1,430 bytes versus 2,179
for the original 13. With schemas, the compact UTF-8 tools array grew from
8,799 to 9,169 bytes. The extra cost is paid when clients load the catalog.
The largest savings here came from skipping whole frames and waiting for
a change in the app.

## What remains

Use [the desktop guide](../AGENT-DESKTOP.md) for lease scope and revocation.
Raw program and input access is powerful for the duration of an approved
private session. Stopping the desktop ends its processes. A lease expiry
alone does not end them. Accessibility coverage varies across toolkits.
A button that leaves its window open may produce an unconfirmed result.
Switches can be restored explicitly. There is no general undo for forms or
external side effects. Unknown accounts and missing quota data remain unknown.

See the [agent-by-agent event matrix](../states/agents.md) and the
[comparison with five other tools](AGENT-RIVALS.md) for fleet coverage.
