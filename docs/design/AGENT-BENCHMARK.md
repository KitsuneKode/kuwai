# Private desktop benchmark

## Several steps in one call, December 25, 2026

Six fixed tasks, 20 runs each, on one offline desktop, through the real MCP server. A script makes the calls an agent
would and answers the approvals, so no model and no person is timed. *Before* is commit `cf8a3138`.

| Task | Calls | Approvals | Tokens | Seconds | Right and the same |
|---|---:|---:|---:|---:|---:|
| Calculator, 7 × 6 | 10 → 1 | 5 → 1 | 1,047 → 43 | 6.74 → 0.95 | 20 → 20 of 20 |
| Change a setting, read it back (Qt) | 3 → 1 | 1 → 1 | 157 → 42 | 1.17 → 0.13 | 20 → 20 |
| Fill a form and save | 7 → 1 | 5 → 1 | 416 → 100 | 4.13 → 0.43 | 20 → 20 |
| Find a file and open it | 5 → 2 | 2 → 2 | 233 → 124 | 3.30 → 0.50 | 20 → 20 |
| A menu command | 4 → 1 | 0 → 1 | 2,214 → 40 | 1.89 → 0.11 | 20 → 20 |
| Confirm a dialog | 5 → 2 | 2 → 2 | 265 → 97 | 2.75 → 0.27 | 20 → 20 |
| **All six** | **34 → 8** | **15 → 8** | **4,332 → 446** | **19.98 → 2.39** | |

| Paid once | Before | After |
|---|---:|---:|
| Definitions of the 15 tools, and the guide | 1,861 | 1,512 |
| One `desk_actions` with 151 apps installed | 10,198 | 232 |
| First look at the calculator | 260 | 76 |
| First look at 24 files | 507 | 203 |

Tokens are characters divided by four, of what a client hands to the model. Counted with OpenAI's `o200k_base` the six
tasks go from 4,976 to 556. A picture counts one token for each 32 × 32 pixels.

What was wrong before, by size:

1. **A button that worked was reported as a failure** unless its window closed, after a full second. Three in a row
   paused the lease, so 7 × 6 on a calculator couldn't be done without asking for a new one. Now any visible change
   confirms a press. No change is `cannot tell`, and still counts towards the pause.
2. **`desk_actions` repeated the whole list of apps** for each of eight arguments.
3. **Codex never saw a picture.** Our answers had both `structuredContent` and text. Asked with a stand-in for the model
   service, Claude Code 2.1.358 and Codex 0.180.0 show the model only the structured part, so nobody paid twice, but
   Codex drops the picture with the text. The protocol asks for structured content only with an output schema, and we
   have none. Answers are text and pictures now. Neither client shows a model the titles or annotations of tools.
4. **Every look started a new Python** and read the accessibility library in. One reader stays now, listens for events
   and ends after a minute. A look takes about 40 ms where it took 300 to 500.

```sh
python tests/act/agent_bench.py                # 20 runs, about a minute, exit 1 if one is wrong or differs
python tests/act/agent_bench.py --way single   # the same tasks, one change per call
```

The script knows the names of the controls. A model that doesn't needs one look first. Names (`e5`) and tags are new in
each run and are compared by the order they appear in. The scripted clock leaves a minute between runs, because 30
steps a minute stays the limit. The times were taken on a busy machine.

### Next to blood-computer-use

[blood-computer-use](https://github.com/robzilla1738/blood-computer-use) (MIT) drives Mac apps with six tools. We took
the ideas, not code: a line per control, several steps in one call, an answer with only what changed, waiting for a
named control to appear, and pictures last.

| | blood-computer-use | kuwai |
|---|---|---|
| Where it works | the person's own apps | a desktop of its own, without the person's files or logins |
| What is asked | by the button's name (*Send*, *Delete*), or never in `full` | every change, once for all its steps |
| Between the yes and the act | a control in a menu is found again by name | every control must still be exactly what the card showed |
| The same request sent twice | we found no guard against it | the first answer, nothing is done again |
| Scripts for apps | AppleScript | none |

[Playwright's MCP server](https://github.com/microsoft/playwright-mcp) also gives text with refs. [A11y-Compressor](https://arxiv.org/abs/2605.00551)
reports 22% of the tokens and better results from a compact list, and [UIFormer](https://arxiv.org/abs/2512.13438) 49 to 56% fewer.

### Left out, because it would cost safety

- **Asking only about risky buttons.** Names lie, and an app can call its Delete button anything.
- **Approving a control that isn't there yet**, such as Delete in a dialog that the first step opens. The card can't
  show what nobody has seen, so a dialog costs a second approval.
- **Following a control that was rebuilt under the same name.** It is refused, and the agent looks again.
- **A standing yes for a whole app**, and scripts inside apps.
- **Leaving out the mark on untrusted words** in the short answers. It is about ten tokens.

## Structure instead of pictures, December 24, 2026

Local Hyprland session sandbox · 1280 × 800 at scale 1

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
Switches can be restored explicitly. There is no general undo for forms or
external side effects. Unknown accounts and missing quota data remain unknown.

See the [agent-by-agent event matrix](../states/agents.md) and the
[comparison with five other tools](AGENT-RIVALS.md) for fleet coverage.
