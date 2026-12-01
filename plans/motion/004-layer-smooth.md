# 004 — `layer.smooth` on layers that scale or move

- **Status**: TODO
- **Commit**: 69606e03
- **Severity**: MEDIUM
- **Category**: Performance / raster quality (fractional scale)
- **Estimated scope**: 10 files, 12 one-line additions

## Problem

The owner's laptop runs at **1.33×** (`shell/modules/island/Capsules.qml:38-41` rounds to
device pixels for exactly this reason). When an item has `layer.enabled: true`, Qt renders it
into a texture and draws that texture where the item is. With `layer.smooth` left at its default
(`false`), the texture is sampled **nearest-neighbour**. When the layered item, or an ancestor,
is scaled, or sits at a fractional device-pixel position while it moves, the edges snap to whole
pixels frame by frame: digits rise in steps, ring strokes crawl, and a photo scaling up shows
stair-stepped edges. Only one layer in the shell sets it (`IslandBar.qml:1251`,
`layer.smooth: true`), and it is the one most often seen mid-morph.

Layers that are scaled or moving while enabled (current lines, verbatim):

| # | Location | Current | Why it matters |
|---|---|---|---|
| 1 | `shell/modules/island/GlyphSlot.qml:21` | `layer.enabled: !Theme.reduceMotion && k > 0.01 && k < 0.99` | On **only while** `scale: 0.25 + 0.75 * k` animates (`:20`): every glyph cross-fade in the island (dictation marks, rest marks) |
| 2 | `shell/components/TextMorph.qml:90` | `layer.enabled: visible` | The leaving digit lifts (`y`) through a blur: the **notch clock** every minute (`IslandClock.qml:9`), every `StatRing` readout |
| 3 | `shell/components/TextMorph.qml:102` | `layer.enabled: cell.t < 1` | The arriving digit rises out of a blur |
| 4 | `shell/components/QuickIcon.qml:76` | `layer.enabled: true; layer.samples: 4` | Hold ring inside a button with press scale (`:54`) |
| 5 | `shell/modules/island/DeviceCard.qml:137` | `layer.enabled: visible` | Device photo inside `scale: (0.92 + 0.08 * card.enter) …` (`:128`) |
| 6 | `shell/components/LinkRing.qml:26` | `layer.enabled: true; layer.samples: 4` | Used in DeviceCard (`DeviceCard.qml:154`) under `scale: 0.8 + 0.2 * card.settle` |
| 7 | `shell/modules/lock/LockView.qml:73` | `layer.enabled: true` | Blurred wallpaper under `scale: 1 + 0.08 * (1 - view.u) * view.move` (`:68`): every lock and unlock |
| 8 | `shell/modules/lock/LockView.qml:91` | `layer.enabled: true` | Blurred cover art, same parent scale |
| 9 | `shell/modules/lock/GreeterView.qml:133` | `layer.enabled: true` | Greeter wallpaper, parent `scale` at `:120` |
| 10 | `shell/modules/lock/LoginWelcome.qml:25` | `layer.enabled: true` | Welcome headline with shadow; rises `y: (1 - progress) * 10` (`:19`) |
| 11 | `shell/modules/lock/LoginWelcome.qml:33` | `layer.enabled: true` | The name under it, same rise |
| 12 | `shell/components/ScrollFade.qml:93` | `flickable.layer.enabled = true;` | Every scrolling list's layer, inside panels whose content scales/rises during the island morph |

Cleared, not in scope: `Shimmer.qml:26,32` and `ReasoningBlock.qml:66,72` (static mask
sources), `LockCorner.qml:27` (static), `screensaver/*` (heavily blurred, rare), `Screensaver.qml:319`.

## Target

Add `layer.smooth: true` next to each `layer.enabled`. That switches the layer texture to
linear filtering, which costs nothing measurable on the GPU. Keep `layer.samples` where it exists.

## Repo conventions to follow

- Exemplar: `shell/modules/island/IslandBar.qml:1250-1252`:
  ```qml
  layer.enabled: !Theme.reduceMotion && !win.keyed && panelScope.k > 0.001 && panelScope.k < 0.995
  layer.smooth: true
  layer.effect: MultiEffect {
  ```
- One property per line in multi-line blocks. Where the current line is `a; b` on one line,
  append `; layer.smooth: true` on that line.
- kuwai-ui §10: never toggle `layer.enabled`/`layer.effect` in a teardown handler. Setting
  `layer.smooth` once is not a toggle.

## Steps

1. `GlyphSlot.qml`: after line 21 insert `    layer.smooth: true` (same indent as `:21`).
2. `TextMorph.qml`: after line 90 insert `layer.smooth: true` (indent as `:90`); after line 102 (now 103) the same.
3. `QuickIcon.qml:76` → `layer.enabled: true; layer.samples: 4; layer.smooth: true`
4. `DeviceCard.qml`: after line 137 insert `layer.smooth: true` (indent as `:137`).
5. `LinkRing.qml:26` → `layer.enabled: true; layer.samples: 4; layer.smooth: true`
6. `LockView.qml`: after line 73 insert `layer.smooth: true`; after line 91 (now 92) the same.
7. `GreeterView.qml`: after line 133 insert `layer.smooth: true`.
8. `LoginWelcome.qml`: after line 25 insert `layer.smooth: true`; after line 33 (now 34) the same.
9. `ScrollFade.qml:92-94`: inside `if (layered) {`, after `flickable.layer.enabled = true;` add
   `flickable.layer.smooth = true;`. Do not touch the `else` branch or `onDestruction`.

## Boundaries

- Do NOT edit `IslandRest.qml:368` or `IslandSplit.qml` (owned elsewhere; note the same fix applies).
- Do NOT add `layer.enabled` anywhere new, and do not change any `layer.effect`.
- Do NOT add `layer.mipmap` (more memory, not needed at ≤ 1.08 scale-up).
- If a line doesn't match, STOP and report.

## Verification

- **Mechanical**: AGENTS.md checks (README); `bin/kuwai-ui-test --compile-components --backend x11 --output /var/tmp/kw-cc`.
- **Rehearsal**: `TMPDIR=/var/tmp/kw-004 bin/kuwai-rehearse lock greeter dictation sound island`.
  Stills are at scale 1 in Xvfb, so they must be **unchanged** (0 new faults). The rehearsal
  cannot show this fix.
- **Prove it at 1.33×** (sandbox, never the live session):
  ```sh
  id=$(bin/kuwai-sandbox-session start --worktree "$PWD" --monitors 2560x1600@60:1.333333 | jq -r .id)
  bin/kuwai-sandbox-session launch "$id" -- "$PWD/bin/kuwai-settings" set showSeconds true
  for i in $(seq 1 20); do bin/kuwai-sandbox-session capture "$id" --output HEADLESS-1 --crop 400x60+1080+0 > /dev/null; sleep 0.05; done
  bin/kuwai-sandbox-session stop "$id"
  ```
  Do this at 69606e03 and after the change. Scale the crops 4× (nearest) and compare the frames
  where a seconds digit is mid-rise. Before: the moving digit's edges are hard and jump by whole
  device pixels between frames. After: they are anti-aliased and move smoothly. If Hyprland
  rejects 1.333333, use the scale it logs as accepted (`bin/kuwai-sandbox-session logs "$id" --errors`).
- **Feel check**: DeviceCard (photo + LinkRing scaling 0.92→1 and 0.8→1) has no IPC hook. Run
  `bin/kuwai-ui-test --case devices --backend x11 --output /var/tmp/kw-dev` (it must still pass),
  and on the 1.33× sandbox lock and unlock once (`bin/kuwai-sandbox-session input "$id" key SUPER+L`
  if that is the sandbox's lock bind; check `hypr "$id" binds`). The blurred wallpaper's
  scale-out on unlock shows no banding or stair-stepped edges.
- **Done when**: every row of the table has `layer.smooth` true, and the 1.33× crops show
  anti-aliased moving digits.
