# 001 — Wake the swap Springs that never run

- **Status**: TODO
- **Commit**: 69606e03
- **Severity**: HIGH
- **Category**: Interruptibility (a broken Spring kick)
- **Estimated scope**: 3 files, 3 one-line edits

## Problem

Three panels animate a view swap (Settings page, Sweep tab, What's New group) with a
`Spring` whose `target` is always `1`. To replay the fade/rise they push the value down and
set the target again:

```qml
// shell/modules/island/SettingsPanel.qml:116-129 — current
Spring {
    id: pageSpring
    tier: Theme.springModerate
    target: 1
    epsilon: 0.005
    Component.onCompleted: settle()
}
onCurrentChanged: {
    scrollTo.stop();
    pageFlick.contentY = 0;
    if (!query) sideFlick.reveal(current);
    markLater.restart();
    if (!Theme.reduceMotion) { pageSpring.value = Math.min(pageSpring.value, 0.4); pageSpring.target = 1; }
}
```

```qml
// shell/modules/island/SweepPanel.qml:10-11 — current
onTabChanged: if (!Theme.reduceMotion) { tabSpring.value = Math.min(tabSpring.value, 0.4); tabSpring.target = 1; }
Spring { id: tabSpring; tier: Theme.springModerate; target: 1; epsilon: 0.005; Component.onCompleted: settle() }
```

```qml
// shell/modules/island/WelcomePanel.qml:32-40 — current
function pickGroup(name) {
    if (activeGroup === name) return;
    firstEntryDone = true;
    activeGroup = name;
    flick.contentY = 0;
    if (Theme.reduceMotion) return;
    swapSpring.value = Math.min(swapSpring.value, 0.4);
    swapSpring.target = 1;
}
```

`Spring.qml` only starts its `FrameAnimation` when `settled` is false, and it sets
`settled = false` only in `onTargetChanged`:

```qml
// shell/components/Spring.qml:24-27, :67-70 — current
onTargetChanged: {
    if (Theme.reduceMotion) settle();
    else settled = false;
}
…
readonly property FrameAnimation ticker: FrameAnimation {
    running: !s.settled
    onTriggered: s.step(frameTime)
}
```

Assigning `target = 1` when it is already `1` emits no change signal. The Spring stays
settled at **0.4**, so the new page is drawn at 40 % opacity and `(1 − 0.4) × Theme.s2 = 4.8 px`
low (`SettingsPanel.qml:405-406`, `SweepPanel.qml:33-34`, `WelcomePanel.qml:17-18`) until the
next swap. Reproduced in isolation: Spring.qml with the `Theme` references stubbed, run with
`qml6` offscreen, kicked this way, logs `value 0.4 settled true` 800 ms later. The owner's
session has motion on (`~/.local/state/kuwai/prefs.json` `reduceMotion: false`, Hyprland
`animations:enabled true`), so this hits every Settings section change.

## Target

Wake the Spring without touching `target`, and keep its velocity, so a swap mid-swap turns
around seamlessly:

```qml
pageSpring.value = Math.min(pageSpring.value, 0.4);
pageSpring.settled = false;
```

Verified the same way: `kicked 0.4 false` → `after800 value 1 settled true`.

## Repo conventions to follow

- Springs: `shell/components/Spring.qml`. `settled` is a public, writable property.
- Exemplar of a swap that does run: `shell/modules/notifications/CenterContent.qml:245-253`
  (`swapT.snap(0); swapT.target = 1;`). It works because `snap` moves the target. Do **not** copy
  it here: `snap` zeroes velocity and starts from 0, which flashes on rapid switching.
- No code comments (`bin/kuwai-comments --check`, ADR-010).

## Steps

1. `shell/modules/island/SettingsPanel.qml:128`: replace
   `if (!Theme.reduceMotion) { pageSpring.value = Math.min(pageSpring.value, 0.4); pageSpring.target = 1; }`
   with
   `if (!Theme.reduceMotion) { pageSpring.value = Math.min(pageSpring.value, 0.4); pageSpring.settled = false; }`
2. `shell/modules/island/SweepPanel.qml:10`: replace
   `{ tabSpring.value = Math.min(tabSpring.value, 0.4); tabSpring.target = 1; }`
   with
   `{ tabSpring.value = Math.min(tabSpring.value, 0.4); tabSpring.settled = false; }`
3. `shell/modules/island/WelcomePanel.qml:39`: replace `swapSpring.target = 1;` with
   `swapSpring.settled = false;`
4. Search for any other instance and fix it the same way:
   `grep -rnE '\.value *= *Math\.min' shell --include='*.qml'`. At 69606e03 there are exactly
   the three above.

## Boundaries

- Do NOT change `Spring.qml` (other callers rely on `onTargetChanged` semantics).
- Do NOT change the 0.4 floor, the tier or the epsilon.
- Do NOT touch `IslandBar.qml`, `IslandRest.qml`, `IslandSplit.qml` (another job owns them).
- If a line doesn't match the excerpt (drift since 69606e03), STOP and report.

## Verification

- **Mechanical**: the AGENTS.md check list (see `plans/motion/README.md`). `bin/kuwai-ui-test --compile-components --backend x11 --output /var/tmp/kw-cc` passes.
- **Rehearsal**: `TMPDIR=/var/tmp/kw-001 bin/kuwai-rehearse settings sweep welcome`. These
  scenes stage one page each and must stay unchanged (0 new faults).
- **Prove the bug and the fix** (sandbox, never the live session):
  ```sh
  id=$(bin/kuwai-sandbox-session start --worktree "$PWD" --monitors single | jq -r .id)
  bin/kuwai-sandbox-session ipc "$id" test settings 1
  bin/kuwai-sandbox-session wait "$id" --layer kuwai-islandbar --settled
  bin/kuwai-sandbox-session ipc "$id" test settings 3
  sleep 1
  bin/kuwai-sandbox-session capture "$id" --output HEADLESS-1 --layers
  bin/kuwai-sandbox-session stop "$id"
  ```
  Before the fix (run it once at 69606e03), page 3's heading and rows are visibly dim. After the
  fix they are at full ink, matching a page opened fresh (`test settings 3` from closed).
- **Feel check** (sandbox with `input key`): step through Settings sections with ↓ quickly
  (5 presses in a second). Each page fades/rises in from where the last one was, never
  flashing to 0, and the last one lands at full opacity. Under `KUWAI_REDUCE_MOTION=1` pages
  change instantly.
- **Done when**: no `\.target = 1;` follows a `.value = Math.min(` anywhere in `shell/`, and
  the sandbox capture shows page 3 at full ink.
