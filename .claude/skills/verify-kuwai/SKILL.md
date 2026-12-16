---
name: verify-kuwai
description: Drive and prove the kuwai shell (the island/notch, its panels, capsules, the launcher, wallpaper changes, agents) on the live Hyprland session without touching the user's pointer, keyboard, focus or media. Use after changing anything under shell/, bin/kuwai-*, greeter/ or hypr/kuwai, before promote, and whenever a claim "it works" needs evidence (screenshots, 60 fps frames, logs, state dumps).
---

# Verify kuwai

## Prefer the sandbox
For anything compositor-coupled or interactive, boot the worktree inside
`bin/kuwai-sandbox-session` (`docs/AGENT-OS.md`) instead of poking the live session:
drag, swipe, hover timing, keyboard-grabbing panels, the launcher, the lock UI,
multi-monitor/mixed-DPI layouts, and `hypr/` Lua reloads all run there safely with real
`wlr-layer-shell`, real virtual pointer/keyboard input, and real `grim` captures.
`kuwai-sandbox-session selftest ID` proves the pointer lands within 2 px first;
`kuwai-sandbox-session scenario notch` (or `bluetooth-forget`) runs the notch's
real-pointer checks in one command and keeps a capture per step.

Keep live-session checks only for hardware and host-bound surfaces that do not exist in
the sandbox: DP-3 HDR, eDP-1's physical panel, real media/PipeWire, real agent prompts,
and the final `bin/kuwai-check` before `bin/kuwai promote`.

## Live session rules (the user is at the machine)
The user works in the same session while you test. Rules that came from real incidents: never move the
pointer (follow_mouse moves focus), never type text (ydotool/wtype), never open a keyboard-grabbing panel
for a screenshot, never pause/play their media. Everything below is read-only or uses the shell's own
test hooks. Use `qs list --all --json` to find the running shell. Set `shellDir` to the
directory containing its `shell.qml` and define `q() { qs ipc -p "$shellDir" call "$@"; }`.

## Launch
Stable (`~/.local/share/kuwai`) has `devWatch` off and exposes only `test compile` on the
`test` IPC target. It moves only with `bin/kuwai promote` (runs `kuwai-check`).
Dev checkouts load the full `TestHook` and watch files while unlocked. Saving a file there
reloads the active dev shell. The other `q test` calls below and `bin/kuwai-check --shots`
require that full hook. For isolated captures on either channel, `bin/kuwai-rehearse`
stages scenes directly through `tests/ui/rehearse.qml` without calling live IPC.

Ready = the log's last reload line is `Configuration Loaded`:
`qs log -p "$shellDir" | grep -nE "Reloading|Failed to load|caused by|Configuration Loaded" | tail -3`
A failed reload keeps the previous shell running. Check the log and touch the file to retry in a dev checkout.
Bringing many files in at once (`git apply`, a merge, a checkout) races **both** watchers. The shell's reload can start
while a folder is half-written and fail with `module "qs.modules.<x>" is not installed`; Hyprland reloads `hypr/` the
same way and can stop half-configured (2026-11-17: 74 of 270 binds until a clean reload; bd218bb guards a missing
module now). Change `hypr/` one file at a time and check `hyprctl binds -j | jq length` and `hyprctl configerrors`
after; for `shell/`, `touch shell/shell.qml` once the write is done and read the log again.

## Rehearsal: one at a time, only what changed
`bin/kuwai-rehearse` pictures and judges panels in its own sandbox (`docs/design/REHEARSAL.md`).
A job runs `bin/kuwai-rehearse --changed` (the scenes its branch can move) or prefix filters
(`bin/kuwai-rehearse usage calendar`), never the full gate; the coordinator runs the full gate
(`--gate`) once per landing. Before starting one, `pgrep -af kuwai-rehearse`; give it its own
`TMPDIR` and `--out` (under `~/.cache/kw/<you>/`) and remove only those, by exact path. Never stop
another agent's run. Runs take a slot: one full and one targeted run on the machine at a time; a
run that finds its pool full waits and says `waiting for a rehearsal slot (N running: <out dirs>)`
(`--no-wait` exits 75 instead). Everything it starts runs at nice 10, idle I/O. A summary line
`flaky  <scene> | … (passed on retry)` is not a fault, but say so in your report.

## Doctor (before driving, and after anything surprising)
- `bin/kuwai check` — load, orphans, idle owner, memory budget, CPU at rest (median of 5 s, want < 5 %),
  compile of every module and component, token ratchet.
- `q island state` (which panel is open where), `q islandbar-<SCREEN> dump` (why an island is in a state).
- `q lock state` must be `unlocked` before promote.

## Drive (test hooks; no keyboard focus is taken)
| Want | Call |
|---|---|
| Hover glance / full view on a screen | `q islandbar-DP-3 hover glance\|full\|off` |
| A panel shown without keyboard focus | `q test preview <panel> DP-3` … then `q island close` |
| Fake agent states (pinned against kittymux's heartbeats) | `q test agentStates "working,waiting"` … `q test clear` |
| Allow/Deny for a pane as the Agents panel does | `q test answerKey <paneKey> allow\|deny` |
| A live activity in the notch | `q timer start 2m "test x"` (cleared by `q test clear`) |
| A wallpaper change | `q wallfx play <path>` / `q wallfx stats` |
| Compile one file in the live engine | `q test compile <path relative to shell/>` |
| Peeks, moments, cards, settings pages | `q test peek DP-3 short`, `q test moment`, `q test card alarm x`, `q test settings N` |
| The switcher's scope, choice and list (a capture shows it black: previews stay out of screen shares) | `q test switcher` |

## Evidence
- Stills: `grim -o DP-3 file.png` (eDP-1 screencopy can return the previous frame on this hybrid GPU;
  prefer DP-3). Crop with `magick … -crop WxH+X+Y`.
- Motion: start the recorder **before** changing state (starting a capture folds an open island):
  `(gpu-screen-recorder -w DP-3 -f 60 -o rec.mp4 &)`, drive, `pkill -INT -x gpu-screen-reco`. Then
  `ffmpeg -ss … -t … -i rec.mp4 -vf "crop=W:H:X:Y,fps=40" f/%02d.png` and find the change by sampling a
  region's mean (`magick f.png -crop … -colorspace gray -format '%[fx:mean]' info:`); read the frames.
- Logs: the `qs log` lines after the last `Configuration Loaded` (TypeError/ReferenceError are real).
- Keep evidence in the session scratchpad; drive pointer, drag, swipe, hover timing,
  keyboard-grabbing panels and multi-monitor in `bin/kuwai-sandbox-session` and attach
  the capture, and note what only exists on real hardware (the login screen, DP-3 HDR,
  real media, real agent prompts).

## Cleanup
`q test clear` (fake agents, test timers, peeks), `q island close`, `q islandbar-DP-3 hover off`; stop any
recorder you started (`pkill -INT -x gpu-screen-reco`, never by a broader pattern). Restore anything you
changed for the test (a wallpaper: play the original back).

## Feature map (maintained user-POV journeys)
The full user-POV feature verification map lives in [`features/README.md`](features/README.md) (one file per major surface with `Sub-features`, `How to get to it (user POV)`, `Driving it with kuwai-sandbox-session`, and `Gotchas`). For exhaustive formal verification of kuwai's critical state machines (`ActConfirm`, `DisplayRollback`, `Dismiss`, `ControlsRegistry`, `IdleLadder`), run `bin/kuwai-verify-states --self-test` (documented in `.claude/skills/verify-kuwai-formal/SKILL.md`). Use `/maintain-verification-skill` to keep the feature map in step as kuwai evolves.

Quick surface checklist:
- **Capsules:** their content always sits inside the outline, after a count or badge changes too
  (grim the capsule row at 2×).
- **Island rest/glance/full:** centre click opens full; capsules bud from the edge, icon arrives after;
  state change swaps content without a blank frame or a full-strength first frame.
- **Sections:** Agents/Usage/System/Cleanup strip lit on the current one; Alt+1–4 switch in place.
- **Cleanup:** big number = report's unusedTokens; nothing clipped at the island's ceiling.
- **System:** LinkedBar parts sum ≤ used memory; legend and dots light together.
- **Media:** titles cleaned (`bun test tests/shell/media-text.test.mjs`); a film's frame only for the
  window whose title is the track.
- **WallFx:** `wallfx stats` lastRun "revealed N s"; `awww query` shows the new picture on every screen.
- **Agents hook path:** a real `kittymux/bin/mux-ask` request appears (`~/.local/state/kittymux/asks`),
  `test answerKey` returns "answered through the hook", the hook prints the decision.
- **Bar:** after any theme or colour-mode switch, `pgrep -x waybar` is empty 12 s later.
