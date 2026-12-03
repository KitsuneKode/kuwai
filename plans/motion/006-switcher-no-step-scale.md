# 006 — Switcher: no scale on keyboard stepping

- **Status**: TODO
- **Commit**: 69606e03
- **Severity**: MEDIUM
- **Category**: Purpose & frequency
- **Estimated scope**: 1 file, 2 lines removed

## Problem

The window switcher (Alt+Tab, `shell/modules/island/SwitcherPanel.qml`) is stepped by keyboard
dozens to hundreds of times a day. On every step, the card you leave shrinks to 0.97 and the
card you reach grows to 1 over a hand-typed 140 ms:

```qml
// shell/modules/island/SwitcherPanel.qml:68-76 — current
Rectangle {
    id: frame
    width: parent.width
    height: sw.shotH
    radius: 14
    color: Theme.wash(1)
    clip: true
    scale: card.on ? 1 : 0.97
    Behavior on scale { NumberAnimation { duration: Theme.reduceMotion ? 0 : 140; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
```

kuwai-ui §5: "High-frequency actions (**keyboard stepping**, typing, live search results, hover
washes) stay instant or use a ≤ `colorMs` colour/opacity change." AUDIT §1: 100+/day → no
animation. Holding Alt and tapping Tab fast makes two cards animate per keypress, chasing
the key. The selection is already shown by the accent ring
(`SwitcherPanel.qml:~88-89`, `border.width: card.on ? 2 : 1`, `border.color: card.on ? Theme.accent : Theme.edge(1)`),
which changes instantly.

## Target

No scale on the frame. The ring alone marks the selection, instantly. (Raycast/macOS
Cmd+Tab: the selection box moves, the icons don't resize.)

```qml
// target
Rectangle {
    id: frame
    width: parent.width
    height: sw.shotH
    radius: 14
    color: Theme.wash(1)
    clip: true
```

## Repo conventions to follow

- Keyboard selection elsewhere is a ring or a platter, never a resize: `FluidHighlight` (`ring: ap.keyboard`, `AgentsPanel.qml:340`).
- No code comments (ADR-010).

## Steps

1. `SwitcherPanel.qml:75`: delete `scale: card.on ? 1 : 0.97`.
2. `SwitcherPanel.qml:76`: delete the `Behavior on scale { … }` line.
3. `grep -n 'scale' shell/modules/island/SwitcherPanel.qml` prints nothing that depends on `card.on`.

## Boundaries

- Do NOT change the ring, the card size, the ListView, or `Switcher.qml`'s key flow.
- Do NOT add a replacement animation.
- If plan 008 runs later, skip its `SwitcherPanel.qml:76` step (the line no longer exists).

## Verification

- **Mechanical**: AGENTS.md checks (README). `bin/kuwai-tokens --check` reports fewer `durations` (the `140` literal goes; 17 at 69606e03). Run `bin/kuwai-tokens --update` to lower the baseline.
- **Rehearsal**: `TMPDIR=/var/tmp/kw-006 bin/kuwai-rehearse switcher`. The unselected cards are now
  full size; the selected card keeps its accent ring. 0 new faults (accept the changed frame only
  after looking at it: `--accept` is for the owner's review, not automatic).
- **Feel check** (sandbox: start it, `launch "$id" -- kitty` three times, then
  `input "$id" key ALT+TAB` repeatedly): stepping moves only the ring, instantly; nothing grows or
  shrinks between steps.
- **Done when**: no `scale` bound to `card.on` remains in `SwitcherPanel.qml`.
