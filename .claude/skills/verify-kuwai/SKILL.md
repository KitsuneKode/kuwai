---
name: verify-kuwai
description: Verify kuwai shell, helper, greeter and Hyprland changes with sandbox journeys, rehearsal, logs and authorized hardware checks. Use before promotion.
---

# Verify kuwai

## Choose the right environment

Follow AGENTS.md for worktrees, live-session limits, checks and slots. Never
move the live pointer (follow_mouse changes focus), type synthetic text, open
keyboard-grabbing panels or control media. Use `bin/kuwai-sandbox-session`
for interactive tests, even on dev. See `docs/AGENT-OS.md`. Run `selftest ID`
first (≤2 px). Scenarios such as `notch` and `bluetooth-forget` capture each
step. Always stop your sandbox by ID, never with `--all`.

Only authorized host checks can prove physical panels, DP-3 HDR, PipeWire,
real prompts or the final `bin/kuwai-check` before promotion. Use
`qs list --all --json` to identify the running tree. Set shellDir to the
folder containing shell.qml. Stable exposes only `test compile`. Both
channels support isolated rehearsal. Use this function for safe queries.

```sh
kuwai_query() { qs ipc -p "$shellDir" call "$@"; }
```

Ready = the log's last reload line is `Configuration Loaded`:
`qs log -p "$shellDir" | grep -nE "Reloading|Failed to load|caused by|Configuration Loaded" | tail -3`
A failed reload keeps the previous shell running. Check the log and touch the file to retry in a dev checkout.
Bringing many files in at once (`git apply`, a merge, a checkout) races **both** watchers. The shell's reload can start
while a folder is half-written and fail with `module "qs.modules.<x>" is not installed`; Hyprland reloads `hypr/` the
same way and can stop half-configured (2026-11-17: 74 of 270 binds until a clean reload; bd218bb guards a missing
module now). Change `hypr/` one file at a time and check `hyprctl binds -j | jq length` and `hyprctl configerrors`
after; for `shell/`, `touch shell/shell.qml` once the write is done and read the log again.

## Verify the journeys

Use AGENTS.md for the rehearsal commands. Inspect the sheet, report flaky
retries, and remove only your run by exact path. For authorized host checks,
`bin/kuwai-check` covers load, orphans, idle, RAM, compile and tokens. Aim for
under 5% CPU at rest over five seconds. Inspect `island state`,
`islandbar-<SCREEN> dump` and `lock state` with kuwai_query. Verify unlocked
before promotion.

Run these arguments after `bin/kuwai-sandbox-session ipc ID`. Use the
sandbox output name. TestHook requires a dev tree.

| Journey | IPC arguments |
|---|---|
| Hover | `islandbar-HEADLESS-1 hover glance` (also full, off) |
| Preview without focus | `test preview agents HEADLESS-1` |
| Fake agents and timer | `test agentStates working,waiting`, `test timer 120 test` |
| Wallpaper | `wallfx play PATH`, `wallfx stats` |
| Compile | `test compile RELATIVE_QML` |
| Peeks and cards | `test peek HEADLESS-1 short false`, `test moment agent Demo Done`, `test card alarm Demo` |
| Settings and switcher | `test settings N`, `test switcher` (previews may appear black in captures) |

Use the Agents panel with a fixture for Allow/Deny. Never answer a real
request as a test. See [agent confirmation](features/agent-confirmation.md).

## Evidence
- Stills: `grim -o DP-3 file.png` (eDP-1 screencopy can return the previous frame on this hybrid GPU;
  prefer DP-3). Crop with `magick … -crop WxH+X+Y`.
- Motion: start the recorder **before** changing state (starting a capture folds an open island):
  `gpu-screen-recorder -w DP-3 -f 60 -o rec.mp4 & echo $! > rec.pid`, drive, `kill -INT "$(cat rec.pid)"`
  (by PID: the owner may be recording with Reaper, which runs the same program). Then
  `ffmpeg -ss … -t … -i rec.mp4 -vf "crop=W:H:X:Y,fps=40" f/%02d.png` and find the change by sampling a
  region's mean (`magick f.png -crop … -colorspace gray -format '%[fx:mean]' info:`); read the frames.
- Logs: the `qs log` lines after the last `Configuration Loaded` (TypeError/ReferenceError are real).
- Keep evidence in the session scratchpad; drive pointer, drag, swipe, hover timing,
  keyboard-grabbing panels and multi-monitor in `bin/kuwai-sandbox-session` and attach
  the capture, and note what only exists on real hardware (the login screen, DP-3 HDR,
  real media, real agent prompts).

## Cleanup and coverage

In the sandbox clear only staged fixtures with `test clear`, `island close`
and `islandbar-HEADLESS-1 hover off`. Stop only your recorder by PID and
restore changed state, including wallpaper. Say what remains unverified.

Keep [feature journeys](features/README.md) current. Run
`bin/kuwai-verify-states --self-test` for ActConfirm, DisplayRollback, Dismiss,
ControlsRegistry and IdleLadder (verify-kuwai-formal).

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
- **Agents hook path:** a staged `kittymux/bin/mux-ask` request appears (`~/.local/state/kittymux/asks`),
  the panel and fixture hook agree on the answer.
- **Bar:** after any theme or colour-mode switch, `pgrep -x waybar` is empty 12 s later.
