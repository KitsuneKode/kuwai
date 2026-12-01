# 008 — Timings from tokens, linear tweens eased, pixel Spring epsilons

- **Status**: TODO
- **Commit**: 69606e03
- **Severity**: LOW
- **Category**: Cohesion & tokens · Physicality · Cost
- **Estimated scope**: 11 files, 15 one-line edits

## Problem

Small drifts from the token system (`shell/config/Theme.qml:424-430`, `:431-489`, `:576-596`).
None is feel-breaking alone, but each is a place a future retune of the tokens misses.

| # | Location | Current (verbatim, trimmed) | Issue |
|---|---|---|---|
| 1 | `shell/modules/notifications/NotifCard.qml:116` | `Behavior on y { enabled: !card.swiping && !Theme.reduceMotion; NumberAnimation { duration: card.sinking ? 500 : Theme.stackMs; …` | `500` is `Theme.sinkMs` |
| 2 | `NotifCard.qml:117` | `Behavior on scale { enabled: !Theme.reduceMotion; NumberAnimation { duration: card.sinking ? 500 : Theme.stackMs; …` | same |
| 3 | `NotifCard.qml:118` | `Behavior on opacity { enabled: !card.swipingOut; NumberAnimation { duration: card.sinking ? 200 : card.removed ? Theme.unmountMs : Theme.stackMs; …` | `200` is `Theme.durBase` |
| 4 | `shell/modules/island/SwitcherPanel.qml:76` | `Behavior on scale { NumberAnimation { duration: Theme.reduceMotion ? 0 : 140; …` | `140` is `Theme.pressMs`. **Skip if plan 006 landed** (it deletes this line) |
| 5 | `shell/components/Tips.qml:65` | `… NumberAnimation { duration: tips.shown ? 125 : 90; …` | not tokens |
| 6 | `shell/components/KeySheet.qml:26` | `Behavior on opacity { NumberAnimation { duration: sheet.open ? 140 : 90; …` | not tokens |
| 7 | `shell/modules/assistant/ai/ChatSidebar.qml:20` | `NumberAnimation { duration: root.open ? 240 : 180; …` | not tokens |
| 8 | `ChatSidebar.qml:60` | `NumberAnimation { duration: root.open ? 180 : 120; …` | not tokens |
| 9 | `shell/modules/assistant/AssistantOverlay.qml:568` | `duration: Theme.reduceMotion ? 0 : 260` | `260` is `Theme.durSettle` |
| 10 | `shell/components/ui/DeclarativePanel.qml:220` | `Behavior on width { enabled: !Theme.reduceMotion; NumberAnimation { duration: Theme.quickMs } }` | no easing: Qt defaults to **Linear** on a UI width |
| 11 | `shell/components/ScrollHint.qml:56` | `Behavior on width { NumberAnimation { duration: Theme.quickMs } }` | Linear |
| 12 | `shell/modules/island/SysMarks.qml:89` | `NumberAnimation { target: limRow; property: "scale"; from: 0.92; to: 1; …` | Enters below kuwai-ui's floor ("Enter from ≥ 0.95 scale") |
| 13 | `shell/components/TrayMenu.qml:145` | `NumberAnimation { target: drift; property: "x"; from: 14; to: 0; …` | Travel above `s2` (8 px) and a literal |
| 14 | `shell/modules/voxtype/VoxTarget.qml:114-117` | `property Spring gx: Spring { tier: Theme.springSlow }` (and `gy`, `gw`, `gh`) | Pixel Springs on the default `epsilon: 0.0005` (`Spring.qml:20`), in **pixels**: each ring glide runs extra frames until it is within half a thousandth of a pixel. kuwai-ui §7: "always set `epsilon`" |

## Target

| # | Replace with |
|---|---|
| 1, 2 | `card.sinking ? Theme.sinkMs : Theme.stackMs` |
| 3 | `card.sinking ? Theme.durBase : card.removed ? Theme.unmountMs : Theme.stackMs` |
| 4 | `duration: Theme.reduceMotion ? 0 : Theme.pressMs` |
| 5 | `duration: tips.shown ? Theme.microMs : Theme.durExit` (140 / 100: AUDIT tooltips 125–200 ms; exits quicker) |
| 6 | `duration: sheet.open ? Theme.microMs : Theme.durExit` |
| 7 | `duration: root.open ? Theme.durSettle : Theme.exitMs` (260 / 140; the sidebar is a drawer, ≤ 300) |
| 8 | `duration: root.open ? Theme.enterMs : Theme.durExit` (200 / 100) |
| 9 | `duration: Theme.reduceMotion ? 0 : Theme.durSettle` |
| 10 | `NumberAnimation { duration: Theme.quickMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut }` |
| 11 | same as 10 |
| 12 | `from: 0.95` |
| 13 | `from: Theme.s2` |
| 14 | `Spring { tier: Theme.springSlow; epsilon: 0.25 }` for each of `gx`, `gy`, `gw`, `gh` |

Values: `sinkMs 500`, `stackMs 400`, `durBase 200`, `unmountMs 200`, `pressMs 140`,
`microMs 140`, `durExit 100`, `exitMs 140`, `durSettle 260`, `enterMs 200`, `quickMs 140`,
`easeOut [0.23, 1, 0.32, 1]`, `s2 8`.

## Repo conventions to follow

- Exemplar for an eased width: `shell/modules/island/UsagePanel.qml:228`
  (`Behavior on width { NumberAnimation { duration: Theme.reflowMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }`).
- Exemplar for a pixel Spring epsilon: `shell/modules/island/DictationSatellite.qml:32` (`epsilon: 0.25`).
- `bin/kuwai-tokens --check` must report fewer duration literals, never more.
- No code comments (ADR-010).

## Steps

Make each replacement in the table above, one line each, keeping indentation and every other
property on the line unchanged. For 14, edit the four `property Spring …` lines at `VoxTarget.qml:114-117`.

## Boundaries

- Do NOT change Sonner's curves (`Theme.easeCss`) or the 400 ms stack timing: DESIGN settles them.
- Do NOT touch `TextMorph`'s `stagger` (45) or `StatRing`'s (25): no token exists, out of scope.
- Do NOT edit owned files (`IslandBar/IslandRest/IslandSplit`, `clipboard/*`, `QuickLook`).
- If a line doesn't match, STOP and report that row; do the others.

## Verification

- **Mechanical**: AGENTS.md checks (README). `bin/kuwai-tokens --check` reports fewer `durations` (17 at 69606e03; rows 1–9 remove up to 13 duration literals). Lower the baseline with `bin/kuwai-tokens --update`.
- **Rehearsal**: `TMPDIR=/var/tmp/kw-008 bin/kuwai-rehearse popups voxring assistant system`. Stills are
  unchanged (0 new faults).
- **Feel check** (sandbox):
  - Toasts: `launch "$id" -- sh -c 'for i in 1 2 3 4; do notify-send "T $i"; sleep 0.2; done'`. The fourth
    toast makes the third sink exactly as before (500 ms, its opacity 200 ms).
  - Hover a few buttons with tips (`input … move`): a tip appears in 140 ms and leaves in 100 ms; the
    second tip in a row is instant (unchanged `instant` mode).
  - Scroll a long list in Settings: the scroll thumb's width change eases out instead of moving linearly.
  - Dictation ring (`voxring` scenes; in the sandbox, move the target window while a test take runs, if
    the dictation test hooks are available): after the ring glides, `bin/kuwai-check`'s idle-CPU line
    returns to 0 % within a second.
- **Done when**: every row is replaced (or reported as drifted), and the tokens check's `durations` count is lower.
