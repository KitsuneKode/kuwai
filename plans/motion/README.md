# Motion audit of `shell/` (improve-animations)

- **Commit**: 69606e03 · branch `t3/kuwai-surface-motion-audit`
- **Effort**: standard. The eight AUDIT categories were run inline, not by fanned-out subagents. Every finding below was re-read at its file:line.
- **Non-interactive run**: the plans cover the findings ranked by leverage (8 plans). Nothing was edited under `shell/`.

## Phase 1: Recon

**Stack.** Quickshell (Qt 6.12 QML) on Hyprland 0.57. No web motion library. Motion uses five engines:

| Engine | Where | Notes |
|---|---|---|
| `Spring` (`shell/components/Spring.qml`) | island shape, panel swaps, gestures, highlights | semi-implicit Euler in 2 ms substeps; `FrameAnimation` runs only while `!settled`; retargeting keeps velocity; `settle()`, `snap(v)`; Reduce Motion settles at once |
| `Behavior { NumberAnimation }` | 89 geometry Behaviors (`width/height/x/y/scale/implicit*`) in `shell/` | ~50 are press scale, the documented fire-and-forget engine |
| Explicit `NumberAnimation` / `SequentialAnimation` | enters, pulses, loops | 23 with a fixed `from:` outside the owned files |
| `FluidHighlight`, `Segmented`, `SectionChips` | selection glides | Spring-driven, correct |
| `MultiEffect` via `layer.effect` | blur crossfades (`GlyphSlot`, `TextMorph`), shadows | 17 files with `layer.enabled`; only `IslandBar.qml:1251` sets `layer.smooth` |

**Tokens** (`shell/config/Theme.qml:417-430`, `:431-489`, `:576-596`):

- Curves: `easeOut [0.23,1,0.32,1]`, `easeInOut [0.77,0,0.175,1]`, `easeDrawer [0.32,0.72,0,1]`, `easeSine`, `easeLinear`, `easeIn` (2 uses, both exempt, see below), `easeCss`/`easeOutCss` (Sonner).
- Durations: `durInstant 80 · durExit 100 · durFast 140 · durBase 200 · durSettle 260 · durSlow 400 · durGentle 700`. Named aliases: `pressMs/exitMs/colorMs/microMs/glideMs = 140`, `enterMs/reflowMs = 200`, `hoverMs 80`, `menuInMs 140`, `menuOutMs 100`, `stackMs 400`, `sinkMs 500`, `unmountMs 200`, `morphMs 560`, `morphSmallMs 320`.
- Springs: `springFast {13300, 231}` (ζ≈1.00), `springModerate {3329, 115}` (ζ≈1.00), `springSlow {1069, 57.5}` (ζ≈0.88), `surfaceIn {300, 27.7}` (ζ≈0.80), `surfaceOut {560, 47.3}`, `surfaceKeyIn`, `surfaceKeyOut {900, 60}`.
- Press: `pressScale 0.97 · pressScaleRow 0.985 · pressScaleSmall 0.96`.
- Reduced motion: `Theme.reduceMotion` = prefs ∨ `KUWAI_REDUCE_MOTION=1` ∨ Hyprland animations off (`Theme.qml:544`). The live session has it **off** (`~/.local/state/kuwai/prefs.json`, `animations:enabled true`).

**Personality.** Calm at rest, physical in motion (kuwai-ui). Crisp and Apple-like: no bounce except `springSlow`'s 0.12 and two playful springs in `Capsules.qml`.

**Display.** The owner's laptop runs at **1.33×** (`Capsules.qml:38-41`). A layer texture drawn at a fractional position or scale is sampled nearest-neighbour unless `layer.smooth: true`.

**Frequency map.**

| Tier | Surfaces |
|---|---|
| 100+/day | Switcher stepping (Alt+Tab), launcher open/close (→ owned elsewhere), notch clock digit morph (`IslandClock` → `TextMorph`, every minute), island hover grow/shrink (→ IslandBar), press scale on rows and buttons |
| Tens/day | Notification peek, toasts, centre open, Controls drill-ins, Agents panel, Settings page switches, hover view, capsule hover cards |
| Occasional | Updates drill-in, Cleanup/Sweep tabs, alarm/device/output cards, OSD |
| Rare | Welcome/What's New, lock/greeter, screensaver |

## Phase 2–3: Findings (vetted)

Ordered by leverage (impact ÷ effort).

| # | Sev | Category | Location | Finding | Fix summary | Plan |
|---|---|---|---|---|---|---|
| 1 | **HIGH** | Interruptibility | `SettingsPanel.qml:128`, `SweepPanel.qml:10`, `WelcomePanel.qml:38-39` | A view swap "kicks" its Spring with `value = min(value, 0.4); target = 1`. The target is already 1, so no change signal fires and `settled` stays true. The Spring never runs: **the new page stays at 40 % opacity and 4.8 px low** until the next swap. Reproduced in isolation (Spring.qml with Theme stubbed, qml6 offscreen): `kicked 0.4 true` → `after800 value 0.4 settled true` | Replace `target = 1` with `settled = false` (verified: reaches 1 and settles) | **001** |
| 2 | MEDIUM | Accessibility, Cohesion | 30 press-scale bindings (list in 002), including the primitives `ControlTile.qml:49`, `Tile.qml:21`, `ActionMenu.qml:167`, `RestMark.qml:55`, `Segmented.qml:165` | Press scale not gated on `Theme.reduceMotion`, and hand-typed scales `0.9 / 0.92 / 0.94 / 0.95` where tokens exist (kuwai-ui §5: "always gated on `!Theme.reduceMotion`") | `scale: x.pressed && !Theme.reduceMotion ? Theme.pressScale… : 1` | **002** |
| 3 | MEDIUM | Purpose & frequency | `AgentsPanel.qml:396-402`, `AmbientGlow.qml:15-21` | Every working row breathes a brand-coloured glow (Claude `#d97757`, strength 0.85) on a 6.6 s infinite loop while the panel is open. DESIGN: "Arrivals that matter get one cue, never a loop"; orange means needs-you | Remove the glow from working rows | **003** |
| 4 | MEDIUM | Performance (raster quality) | `GlyphSlot.qml:21`, `TextMorph.qml:90,102`, `QuickIcon.qml:76`, `DeviceCard.qml:137`, `LinkRing.qml:26`, `LockView.qml:73,91`, `GreeterView.qml:133`, `LoginWelcome.qml:25,33`, `ScrollFade.qml:93` | `layer.enabled` on items that are scaled or moved sub-pixel while layered, with no `layer.smooth`. At 1.33× the texture is sampled nearest: digits in the notch clock step in whole pixels while they rise, glyph cross-fades shimmer | Add `layer.smooth: true` | **004** |
| 5 | MEDIUM | Interruptibility, Accessibility | `DisplayView.qml:83-85`, `UpdatesPanel.qml:97-98`, `:71` | View swaps restart a tween `from: 0` (a re-flash on every swap). UpdatesPanel also travels 14 px (above the `s2` = 8 limit), and **moves under Reduce Motion** (`go()` restarts `swap` unconditionally; `x: (1 - up.enter) * ±14`). The Controls swap also fires per keystroke from search (`DisplayView.qml:86-93`) | Drive both from a `springModerate` Spring with the kick from 001; 8 px travel; gate on reduce motion; no animation when search changes the module | **005** |
| 6 | MEDIUM | Purpose & frequency | `SwitcherPanel.qml:75-76` | Alt+Tab stepping scales every card 0.97 ↔ 1 over 140 ms (literal) on each keypress. Keyboard stepping stays instant (kuwai-ui §5); the accent ring already shows the selection | Delete the scale and its Behavior | **006** |
| 7 | LOW | Interruptibility, Accessibility | `CenterGroup.qml:36-37` | Group fold/unfold height is a 200 ms tween that restarts on every click and still glides under Reduce Motion (gated only on `center.instant`) | A `springModerate` Spring, gated on reduce motion | **007** |
| 8 | LOW | Cohesion & tokens | `NotifCard.qml:116-118` (500/200), `SwitcherPanel.qml:76` (140), `Tips.qml:65` (125/90), `KeySheet.qml:26` (140/90), `ChatSidebar.qml:20,60` (240/180/120), `AssistantOverlay.qml:568` (260), `DeclarativePanel.qml:220` and `ScrollHint.qml:56` (no easing = Linear), `SysMarks.qml:89` (enters from 0.92), `TrayMenu.qml:145` (14 px), `VoxTarget.qml:114-117` (pixel Springs on the 0.0005 default epsilon) | Hand-typed timings where tokens exist; linear width tweens; entry below the 0.95 floor; pixel Springs that run for extra frames | Swap in tokens; add `easeOut`; `epsilon: 0.25` | **008** |
| 9 | LOW | Interruptibility | `NotifPeek.qml:45-49` | A new peek restarts `pop` from a fixed 0.94; two arrivals within 200 ms jump. Rare, and the notch spring carries the arrival | No plan: fold into 001's kick pattern if touched | n/a |
| 10 | LOW | Purpose & frequency | `StatRing.qml:46` | Every ring's percent morphs digit by digit (blurred `TextMorph`, 320 ms + 25 ms stagger) on each 2 s `SystemStats` tick while the hover view or System is open | kuwai-ui endorses `TextMorph` for changing digits, so this is not re-litigated. Flagged for a feel-check only: a reading isn't an event | n/a |

### Cleared (looked at, by design or already right)

- **The "~72 Behaviors that restart from zero".** A QML `Behavior` without `from:` starts from the *current* value; it does not jump to zero. What it loses is velocity, and the full duration restarts on a retarget. About 50 of the 89 are press scale (the right engine per kuwai-ui's table). The content-driven ones that matter are CenterGroup (007) and the swaps (005). The rest are data readouts (`SystemPanel.qml:210` core bars, `DeviceList.qml:165` meter), gated reflows (`WifiList.qml:128`, `DisplayView.qml:311`), or the assistant module (rare).
- **`Theme.easeIn`**: `Lock.qml:323` (a 14 s idle dim, ambient, not a response) and `LevelMeter.qml:81` (a peak-hold falling under "gravity"). Both exempt.
- **OSD** (`Osd.qml:700-702`, `:971-974`): enters and leaves from the current value on `hudInMs/hudOutMs`, rubber-bands at the limit. Right.
- **Toast stack** (`NotifCard.qml`, Sonner port): DESIGN settles 400 ms `ease`, sink 500, swipe velocity 0.11. Only the literals are flagged (008).
- **Notch menu** (`NotchMenu.qml:56`): `menuInMs/menuOutMs`, from the current `k`. Right.
- **Tooltips** (`Tips.qml`): an `instant` mode exists for the second and later tips. Right.
- **Spring tiers**: ζ computed above; no overshoot except where documented.
- **`MeetingMark` paused orange, `Capsules.qml:208` special-workspace bounce (ζ≈0.41)**: documented choices.

### Missed opportunities (additive)

1. **Agents rows re-sorting.** When a row changes state (working → needs you) it changes rank (`AgentsPanel.qml:162`). The list uses a keyed `ScriptModel { objectProp: "key" }` (`:327`), so a re-sort arrives as a *move*. The list has `remove` and `displaced` transitions (`:330-333`) but no `move`, so the row that moved jumps to its new slot while the rows around it glide. Candidate: `move: Transition { NumberAnimation { property: "y"; duration: Theme.reduceMotion ? 0 : Theme.reflowMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeInOut } }`, the same values as `displaced`. Feel-check it first in the sandbox (`test agentStates`).
2. None else worth a plan. The shell already animates its spatial seams (island morphs, drill-ins, cards).

## Owned elsewhere (not audited for plans)

| File / area | Note to its owner |
|---|---|
| `shell/modules/island/IslandBar.qml` | **Shrink/exit paths.** `sw`/`sh` (`:674-675`) pick `grow`/`shrink` tier per axis by direction, so a morph that widens while it gets shorter rides two different springs and the shape skews mid-flight. Choose one tier for both axes from the overall intent (panel opening = grow). `Spring` tier switches mid-flight change stiffness without touching velocity: fine, but check the hover-out → shrink case in slow motion |
| `shell/modules/island/IslandRest.qml` | `:368` layer + MultiEffect blur while `scale: 0.97 + 0.03 * actReveal`, no `layer.smooth` (same fix as plan 004). `:994` waveform height Behavior (same as MediaPanel's) |
| `shell/modules/island/IslandSplit.qml` | 1 `layer.enabled` without `layer.smooth`; hover card fade is `menuOutMs` easeOut (right) |
| Launcher process/port modes (`LauncherPanel.qml` `!` mode), `ClipboardPanel.qml` and `clipboard/*`, `QuickLook.qml` | Not audited. `ClipCard.qml:268` press scale 0.92 ungated, `ClipboardPanel.qml:1128,1393,1459` press Behaviors: same pattern as plan 002 |

## Plans

| # | Title | Severity | Status | Files |
|---|---|---|---|---|
| [001](001-wake-swap-springs.md) | Wake the swap Springs that never run | HIGH | TODO | 3 |
| [002](002-press-scale-reduce-motion.md) | Gate every press scale on Reduce Motion, from tokens | MEDIUM | TODO | 25 |
| [003](003-agents-working-rows-no-glow.md) | Working agent rows: no breathing brand glow | MEDIUM | TODO | 1 |
| [004](004-layer-smooth.md) | `layer.smooth` on layers that scale or move | MEDIUM | TODO | 10 |
| [005](005-view-swaps-on-a-spring.md) | Controls and Updates view swaps on a Spring | MEDIUM | TODO | 2 |
| [006](006-switcher-no-step-scale.md) | Switcher: no scale on keyboard stepping | MEDIUM | TODO | 1 |
| [007](007-notification-group-fold-spring.md) | Notification group fold on a Spring | LOW | TODO | 1 |
| [008](008-motion-tokens-cleanup.md) | Timings from tokens, linear tweens eased, pixel Spring epsilons | LOW | TODO | 11 |

**Order**: 001 → 006 → 003 → 002 → 004 → 005 → 007 → 008.

**Dependencies**: 005 uses the kick pattern 001 introduces (005 inlines it, so either order works, but land 001 first so there is one pattern). 008 touches `SwitcherPanel.qml:76`, which 006 deletes; if 006 landed first, skip that line in 008. 002 and 008 both touch `NotifCard.qml`, on different lines.

**Every plan ends with the repo's checks** (AGENTS.md):

```sh
python -m pytest -q -p no:cacheprovider tests      # with a short TMPDIR: TMPDIR=/tmp/kp
bun test
for t in tests/hypr/test_*.lua; do lua "$t"; done
bin/kuwai-tokens --check && bin/kuwai-comments --check && bin/kuwai-omarchy-ratchet --check
bin/kuwai-ui-test --compile-components --backend x11 --output /var/tmp/kw-cc
TMPDIR=/var/tmp/kw-gate bin/kuwai-rehearse --gate
```

Work in a worktree (`.worktrees/<name>/`), never the live checkout: saving under `shell/` there reloads the owner's desktop.
