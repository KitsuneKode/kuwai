# 005 — Controls and Updates view swaps on a Spring

- **Status**: TODO
- **Commit**: 69606e03
- **Severity**: MEDIUM
- **Category**: Interruptibility · Accessibility
- **Estimated scope**: 2 files, ~10 lines

## Problem

Two panels animate a view swap with a tween that restarts from a fixed `from: 0`. Each swap
re-flashes from invisible, and a second swap mid-swap jumps back to 0 instead of turning around.

**Controls** (Wi-Fi / Bluetooth / VPN drill-ins):

```qml
// shell/modules/notifications/DisplayView.qml:83-94 — current
property real swap: 1
onModuleChanged: { flick.contentY = 0; swapIn.restart(); }
NumberAnimation { id: swapIn; target: view; property: "swap"; from: Theme.reduceMotion ? 1 : 0; to: 1; duration: Theme.enterMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut }
Connections {
    target: view.center
    function onQueryChanged() {
        if (!view.shown || view.center.query === "") return;
        const bt = view.btDevices.some(d => view.center.matchesText(d.name));
        const wifi = !!view.wifiDevice && view.wifiDevice.networks.values.some(n => view.center.matchesText(n.name));
        view.module = bt && !wifi ? "bluetooth" : "wifi";
    }
}
```

`onQueryChanged` sets `module` from the search field, so typing that flips between a Bluetooth
match and a Wi-Fi match **replays the swap per keystroke**. DESIGN: "Searching snaps results
instantly (no choreography between keys)."

**Updates** (list / packages / review / run):

```qml
// shell/modules/island/UpdatesPanel.qml:71 — current
function go(v) { if (v !== "review" && v !== "run") installing = false; view = v; swap.restart(); }
// :96-98 — current
// Drill-in: the new view drifts 14 px in from the side it came from.
property real enter: 1
NumberAnimation { id: swap; target: up; property: "enter"; from: 0; to: 1; duration: Theme.enterMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut }
// :210, :713, :759, :973 — current
x: (1 - up.enter) * -14
x: (1 - up.enter) * 14
x: (1 - up.enter) * 14
x: 22 + (1 - up.enter) * 14; y: 20
```

Three more faults here: `go()` restarts the tween **under Reduce Motion**, so the view still travels
14 px; 14 px is above kuwai-ui's "≤ `s2` travel" (8); and `14` is a literal.

## Target

kuwai-ui §6: "*View swap* (tabs, Settings pages, filter chips): drive opacity + `s1`–`s2` rise from
a single `Spring` (`springModerate`) so rapid switching turns around seamlessly instead of
flashing." Same kick as the Settings page swap after plan 001: push the value down to at most
0.4 and wake the Spring with `settled = false` (not `target = 1`, which never fires; see 001).

Spring tier `Theme.springModerate` = `{ stiffness: 3329, damping: 115 }` (critically damped),
`epsilon: 0.005`, floor `0.4`, travel `Theme.s2` (8 px).

```qml
// target — DisplayView.qml
property bool quietSwap: false
readonly property real swap: Theme.reduceMotion ? 1 : Math.max(0, Math.min(1, swapSpring.value))
Spring { id: swapSpring; tier: Theme.springModerate; target: 1; epsilon: 0.005; Component.onCompleted: settle() }
onModuleChanged: {
    flick.contentY = 0;
    if (Theme.reduceMotion || quietSwap) { swapSpring.settle(); return; }
    swapSpring.value = Math.min(swapSpring.value, 0.4);
    swapSpring.settled = false;
}
```

```qml
// target — UpdatesPanel.qml
function go(v) {
    if (v !== "review" && v !== "run") installing = false;
    view = v;
    if (Theme.reduceMotion) return;
    enterSpring.value = Math.min(enterSpring.value, 0.4);
    enterSpring.settled = false;
}
readonly property real enter: Theme.reduceMotion ? 1 : Math.max(0, Math.min(1, enterSpring.value))
Spring { id: enterSpring; tier: Theme.springModerate; target: 1; epsilon: 0.005; Component.onCompleted: settle() }
```

## Repo conventions to follow

- Exemplar (after plan 001): `shell/modules/island/SettingsPanel.qml:116-129` and `:405-406`:
  ```qml
  opacity: Theme.reduceMotion ? 1 : Math.max(0, Math.min(1, pageSpring.value))
  transform: Translate { y: Theme.reduceMotion ? 0 : (1 - Math.max(0, Math.min(1, pageSpring.value))) * Theme.s2 }
  ```
- `Spring` is in `qs.components` (both files already import it).
- No code comments (ADR-010). The one at `UpdatesPanel.qml:96` names 14 px; delete it (it's
  existing, and it becomes wrong).

## Steps

1. `DisplayView.qml:83-85`: replace the three lines (`property real swap: 1`, `onModuleChanged…`,
   `NumberAnimation { id: swapIn … }`) with the DisplayView target block above.
2. `DisplayView.qml` `onQueryChanged` (`:88-93`): replace
   `view.module = bt && !wifi ? "bluetooth" : "wifi";` with
   `view.quietSwap = true; view.module = bt && !wifi ? "bluetooth" : "wifi"; view.quietSwap = false;`
3. Confirm nothing else writes `view.swap`: `grep -nE '\bswap *=' shell/modules/notifications/DisplayView.qml`
   must print only the new `readonly property` line.
4. `UpdatesPanel.qml:71`: replace the one-line `go` with the multi-line `go` above.
5. `UpdatesPanel.qml:96-98`: delete the comment line and the `NumberAnimation { id: swap … }`,
   and replace `property real enter: 1` with the `readonly property real enter …` and `Spring { id: enterSpring … }` lines above.
6. `UpdatesPanel.qml:210` → `x: (1 - up.enter) * -Theme.s2`; `:713` and `:759` → `x: (1 - up.enter) * Theme.s2`;
   `:973` → `x: 22 + (1 - up.enter) * Theme.s2; y: 20`.
7. `grep -nE 'swap\.|up\.enter *=' shell/modules/island/UpdatesPanel.qml` must print nothing.

## Boundaries

- Do NOT change what is shown in each view, or the `visible` bindings.
- Do NOT touch `CenterContent.qml`'s own tab swap (`swapT`, it works).
- Do NOT change `22` in `:973` (layout margin, not motion).
- If any excerpt doesn't match, STOP and report.

## Verification

- **Mechanical**: AGENTS.md checks (README). `bin/kuwai-tokens --check` must not go up (the removed `Theme.enterMs` tween was already a token).
- **Rehearsal**: `TMPDIR=/var/tmp/kw-005 bin/kuwai-rehearse controls updates`. Every scene ends
  settled, so the stills match 69606e03 (0 new faults). A still at 40 % opacity means the
  Spring didn't wake (the 001 bug): fix that before going on.
- **Feel check** (sandbox, `bin/kuwai-sandbox-session start --worktree "$PWD"`):
  - Open Controls (`input "$id" key SUPER+CTRL+ALT+W`), click Wi-Fi's chevron, then Back, then
    Bluetooth's chevron, three clicks within half a second. Each view fades and rises from wherever
    the last one was, with no flash to empty.
  - Type in the Controls search a name that matches a Bluetooth device, then one that matches a
    network: the list changes **instantly**, no fade per key.
  - Open Software Update, go into Packages and back quickly: an 8 px drift, turning around.
  - With Reduce Motion on (prefs.json `reduceMotion: true` in the sandbox home, see 002), the same
    clicks change views with **no travel**, only the swap.
- **Done when**: no `from: 0` swap tween remains in either file, the search swaps instantly, and
  Updates doesn't move under Reduce Motion.
