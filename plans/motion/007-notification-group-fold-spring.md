# 007 — Notification group fold on a Spring

- **Status**: TODO
- **Commit**: 69606e03
- **Severity**: LOW
- **Category**: Interruptibility · Accessibility
- **Estimated scope**: 1 file, ~6 lines

## Problem

A notification group in the centre folds into a stack and unfolds on "N more" / "Show less".
Its height is a 200 ms tween:

```qml
// shell/modules/notifications/CenterGroup.qml:35-37 — current
width: ListView.view ? ListView.view.width : 0
height: header.height + 8 + (expanded ? (listLoader.item ? listLoader.item.height : 0) : first.height + peeks * 8)
Behavior on height { enabled: !(group.center && group.center.instant); NumberAnimation { duration: Theme.reflowMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
```

1. **Reduce Motion is ignored.** The Behavior is gated only on `center.instant` (an 80 ms window
   after a search keystroke, `CenterHost.qml:26-30`). DESIGN: under Reduce Motion "glides and the
   morph go".
2. **Unfold-then-fold mid-flight restarts a full 200 ms tween with no velocity.** The fold is
   the case kuwai-ui's engine table gives to `Spring`: "can be caught mid-flight … retargeted".

## Target

```qml
// target
width: ListView.view ? ListView.view.width : 0
readonly property real fullH: header.height + 8 + (expanded ? (listLoader.item ? listLoader.item.height : 0) : first.height + peeks * 8)
readonly property bool still: Theme.reduceMotion || (!!group.center && group.center.instant)
Spring { id: heightSpring; tier: Theme.springModerate; epsilon: 0.25; target: group.fullH; Component.onCompleted: settle() }
onFullHChanged: if (still) Qt.callLater(heightSpring.settle)
height: still ? fullH : heightSpring.value
```

- `Theme.springModerate` = `{ stiffness: 3329, damping: 115 }`: critically damped, lands exactly
  (DESIGN: "tabs, things that must land exactly").
- `epsilon: 0.25` is in pixels, so it settles on the frame it is within a quarter pixel.
- `Component.onCompleted: settle()` matters. `ListView` creates delegates lazily while you
  scroll, and without it every group scrolled into view would grow from 0.

## Repo conventions to follow

- Exemplar of a pixel Spring with a bound target and `settle()`:
  `shell/modules/island/DictationSatellite.qml:32`
  (`Spring { id: wv; …; epsilon: 0.25; target: sat.naturalW; Component.onCompleted: settle() }`).
- `Spring` comes from `qs.components` (already imported, `CenterGroup.qml:17`).
- No code comments (ADR-010). Keep the existing `// Header` line as is.

## Steps

1. `CenterGroup.qml:36-37`: replace the `height: …` line and the `Behavior on height { … }` line
   with the five target lines after `width:` (`fullH`, `still`, `Spring`, `onFullHChanged`, `height`).
2. Check that no other code reads the group's height expecting a tween:
   `grep -n 'Behavior on height' shell/modules/notifications/CenterGroup.qml` prints nothing.

## Boundaries

- Do NOT change what folds, the peek plates, or `expanded`/`canFold` logic.
- Do NOT change `CenterRow.qml` or `NotificationsView.qml`'s own `instant` handling.
- If the excerpt doesn't match, STOP and report.

## Verification

- **Mechanical**: AGENTS.md checks (README); `bin/kuwai-ui-test --case center-keys --backend x11 --output /var/tmp/kw-ck`
  and `--case center-clear` pass (they exercise the centre's list).
- **Rehearsal**: `TMPDIR=/var/tmp/kw-007 bin/kuwai-rehearse notifications`. `notifications/many`
  and `notifications/worst` show folded stacks at the same heights as at 69606e03 (0 new faults).
- **Feel check** (sandbox): open the centre (`input "$id" key SUPER+N`) with a group of 4 from one app
  (`launch "$id" -- sh -c 'for i in 1 2 3 4; do notify-send -a Mail "Message $i" body; done'`).
  Click "3 more", then "Show less" within 100 ms. The group turns around without restarting
  and lands exactly. Scroll a long list: groups entering the view don't grow. With Reduce Motion
  on (see 002), the group snaps open and shut.
- **Done when**: the group's height is a Spring value except under Reduce Motion or `instant`,
  and the center tests pass.
