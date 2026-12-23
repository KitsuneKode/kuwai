---
name: kuwai-ui
description: Build, polish or review any kuwai shell surface in QML (the island and its panels, capsules, toasts, lock and login, the assistant). kuwai's design system (glass ladder, Geist/SF/Inter profiles, Phosphor, white-ink fills, Springs) plus Emil Kowalski and Apple fluid-interface rules translated to Quickshell, the 0 % idle-CPU traps, and how to prove it with bin/kuwai-rehearse. Use before writing or changing anything under shell/, or when something feels off, stutters, overlaps, clips at large text, or costs CPU at rest.
---

# kuwai UI

Sources of truth, in order: `shell/config/Theme.qml` (every token), `shell/config/Fonts.qml`
(profiles and tracking), `docs/DESIGN.md` (why), and the primitives in `shell/components/` and
`shell/components/ui/`. If Theme names a value, never type a literal: `bin/kuwai-tokens --check`
fails on any rise. Never add non-exempt code comments (`bin/kuwai-comments --check`, ADR-010):
clear names and ADRs carry the rationale.

The taste in one line: **calm at rest, physical in motion, honest in every state.**
Most of the time nothing moves. When something moves, it is because it came from somewhere,
changed state, or answered you — and it can always be caught mid-flight.

## 0. Order of work

1. **Name it.** State what the surface does, every state it can enter, and what moves and why
   (`animation-vocabulary` for the term). For a new visual direction, show 2–3 variants first.
2. **Compose from primitives.** Never hand-draw a button, chip, tab strip, card, notice, toggle,
   slider, highlight, scroll fade, or icon — use `shell/components/` and `shell/components/ui/`.
3. **Stage it.** Add scenes to `tests/ui/scenes.json`: typical, empty, loading, error, worst,
   plus high contrast, floating island, or dual-screen states where relevant.
4. **Break it** (§8), **measure it** (§7), **look at it** (§9).

## 1. Material & Layout

- **Four-step glass ladder**, ascending opacity: `glassTint` 74 % → `glassTintThick` 78 % →
  `glassTintElevated` 82 % → `glassIsland` 86 %. Pick via
  `Theme.materialSpec("thin" | "default" | "thick" | "elevated" | "island" | "solid")`, drawn by
  `GlassCard` (one SDF `ShaderEffect` pass). The island is always `glassIsland`; never raw black.
- **Surfaces inside glass:** `Theme.wash(0–5)` fills, `Theme.edge(0–5)` hairlines,
  `card`/`cardEdge`. Borders are structure; shadows are elevation. Images get `ImageEdge`.
- **Concentric radii:** `r1–r4` (8/12/16/22), outer = inner + padding
  (`Theme.innerRadius(outer, inset)`).
- **Spacing scale:** `s1–s5` (4/8/12/16/24). `s1 + 2` is not a step; if a layout needs off-scale
  fudging, fix the layout structure.
- **Discrete widths:** `panelS/M/L/XL` (460/640/800/980), heights capped by `panelMaxH`.
- **Text-scaled dimensions:** every length that holds text uses `Theme.sp(n)`. A text-bearing
  surface with zero `Theme.sp` calls is a bug waiting for Text size 200 %.
- **Scrollable lists:** every `Flickable` or `ListView` that can overflow pairs `ScrollFade` and
  `ScrollHint` (do not bind their `visible`; they track their list).
- **Nothing overlaps by accident:** reserve side column widths explicitly or cap variable text
  with `Math.min(implicitWidth, max)` + `elide` + `Tip`. Hit areas ≥ 40×40 in dense bars, never
  overlapping.
- **Hyprland layers:** name new layers `kuwai-<thing>` so blur, `ignore_alpha 0.3`, `xray 0`, and
  `no_anim` apply automatically from `hypr/kuwai/rules.lua`.

## 2. Colour and Ink

- **Text over glass:** `textPrimary/Secondary/Tertiary` (.96 / .72 / .56). Never below tertiary
  for readable copy.
- **Two appearances, one set of roles:** every colour comes from `Theme` and turns with
  `Settings.appearance`; a surface never asks the mode. No literal white or black: `Theme.ink(a)`,
  `shadow(a)`, `well(a)`, `scrim(a)`, `sheet(dark)`, `cutout`, `fillInk`; `legible(c)` for a foreign
  colour as text, `lively(c)` for one as a shape; `pictureInk` & co. on a photo (they never turn).
  Look at it both ways: `bin/kuwai-rehearse <panel> light/<panel>` (docs/DESIGN.md, Light and dark).
- **One meaning per colour:** accent = where you are; green = done/ok; orange = needs-you/warning;
  red = error/out/critical; yellow = HDR/caffeine. Privacy dots: orange = mic, green = camera.
- **Primary & danger fills carry white ink** at ≥ 4.5:1 WCAG AA: `Theme.blueFill` (`#0071e3`) and
  `Theme.redFill` (`#d72621`) with `Theme.contrastInk(fill)`. Never use bright system blue/red as
  a white-ink button fill. At most one primary CTA per view.
- **Tints:** `Qt.alpha(tone, Theme.tintChip)` for chips and `Theme.tintNotice` for notices — not
  ad-hoc alpha values.
- **Severity changes material** (wash + edge + chip), not just one word's colour.

## 3. Type

- **Always `Label`.** Bare `Text` is permitted only inside low-level primitives; any external or
  untrusted string in a `Text` must set `textFormat: Text.PlainText`. `Label` handles family
  resolution, optical size, tracking, `Theme.textScale`, and `NativeRendering`.
- **Never hardcode a font family.** `Fonts.qml` resolves live profiles (`auto` → installed SF Pro
  Rounded / SF Pro → installed Inter → bundled static Geist → system; plus explicit `geist`,
  `inter`, `system`, and mono/clock profiles). Bundled Geist splits weights into separate families
  (`Kuwai Geist 400–700`) so Qt never mis-maps a variable font across sizes.
- **Scale & weight:** `tCaption 11 · tFootnote 12 · tSub 13 · tBody 14 · tCallout 15 ·
  tHeadline 16 · tTitle3 19 · tTitle2 22 · tTitle1 26`; weights `wRegular 400 · wMedium 510 ·
  wSemibold 590 · wBold 700`. Nothing below 11 px; no weight under 400 below 18 px.
- **Selection never shifts layout:** a selected item must not wrap or change line count when
  highlighted; prefer ink + fill over changing font weight on wrapping rows.
- **Changing numbers:** `tabular: true` / `Theme.numeralFeatures(rounded, true)`; animated digits
  use `RollingNumber` or `TextMorph`.
- **Truncate with a way back:** `elide: Text.ElideRight` (`ElideMiddle` for paths) plus a `Tip`
  with the full string. Use real typography (`…` `·` `–` `→` `’`), never `...` or `--`.
- **Product copy only:** plain, short, one English (US spelling and sentence case consistently),
  no permanent tutorial lines, and never expose helper names, exit statuses, CLI flags, or file
  paths in UI text.

## 4. Icons

- **Phosphor first**, via `Icon { name; style; size; color; active }`. `style: "auto"` uses Bold
  at ≤ 16 px and Regular above; `fill` for selected/active state; `duotone` for hero or section
  marks. `active` drives the single icon transition (outline → fill over `microMs`).
- **Primitives accept `icon:` (Phosphor name).** Legacy `glyph:` codepoints route automatically
  through `Icons.phosphorForNerd`; new code never introduces Nerd Font PUA literals.
- **`Theme.fontGlyph` (Nerd Font)** is reserved strictly for the Glyphs picker, terminal previews,
  and documented gaps in `icons.mjs`. A Nerd glyph next to a Phosphor icon on the same surface is
  a finding.
- **Icons scale with text:** size via `Theme.sp(...)` or the paired `Label`'s pixel size token,
  never a bare literal like `14`.

## 5. Motion

**Gate first:** animate only to show origin, confirm a state change, or give tactile feedback.
High-frequency actions (keyboard stepping, typing, live search results, hover washes) stay instant
or use a ≤ `colorMs` colour/opacity change. Motion is never the sole indicator of state.

**Choose the engine:**

| When the value… | Use |
|---|---|
| can be caught mid-flight (pointer, gesture, retargeted panel, moving selection) | `Spring` (`components/Spring.qml`) — retargeting preserves velocity |
| is the island shape growing or shrinking | `Spring` with `surfaceIn/Out` (pointer) or `surfaceKeyIn/Out` (keyboard) |
| is a highlight gliding across rows or tabs | `FluidHighlight` / `SectionChips` / `Segmented` (`springFast`/`springModerate`) |
| is fire-and-forget (press scale, colour, one-shot rise, fade) | `Behavior` + `NumberAnimation`/`ColorAnimation` using tokens below, **no fixed `from:` on interruptible swaps** |
| loops (shimmer, breathe, spin) | tween with `running` gated strictly on visibility and need |

- **Spring tiers:** `springFast` (highlights, fades), `springModerate` (tabs/swaps, critically
  damped), `springSlow` (large morphs, subtle bounce). Exits step one tier quicker.
- **Tween tokens:** `enterMs` 200 · `exitMs` 140 (exits are always quicker than entrances) ·
  `pressMs` 140 · `colorMs` 140 · `hoverMs` 80 · `reflowMs` 200 · `microMs` 140 · `handoffMs` 30 ·
  `shimmerMs` 1300. Curves: `Theme.easeOut` (arrivals/responses), `Theme.easeInOut` (on-screen
  moves), `Theme.easeDrawer` (edge drawers). Never ease-in on UI. Nothing interactive over 300 ms.
- **Spring API:** set `tier`, `target`, `epsilon` (in the value's units so it actually settles).
  Use `settle()` to initialize a bound target without motion; `snap(v)` breaks bindings (drag
  only). Clamp opacity if a spring can slightly overshoot `1.0`.
- **Tactile feel:** press scale `Theme.pressScale` (0.97) / `Theme.pressScaleRow` (0.985) /
  `Theme.pressScaleSmall` (0.96) / `Theme.pressScaleHold` (0.92). The tokens carry Reduce Motion
  (they are 1 there), so a call site is only `scale: area.pressed ? Theme.pressScale : 1`. In on
  `pressMs`, out on `pressReleaseMs` (`duration: area.pressed ? Theme.pressMs : Theme.pressReleaseMs`):
  a quick press, a softer release. Enter from ≥ 0.95 scale
  and ≤ `s2` travel (never from `0`). In-place updates pulse (`1.02`) rather than re-entering.
  Exit along the axis of entry; rubber-band at boundaries.
- **Reduced motion (`Theme.reduceMotion`):** Springs settle immediately; every custom travel or
  scale tween must check it. Opacity fades and colour changes remain.

## 6. Choreography

- **The island is one body.** Panel size rides the island spring; panel content reveals from shape
  progress (`win.reveal`, `fitIn`), never an independent clock. Mid-transition blur exists only
  while morphing; panels do not stack a second entrance on top of the island morph.
- **Inside a panel, one move per change:**
  - *Selection* glides (`FluidHighlight` / `SectionChips` platter); content stays still.
  - *View swap* (tabs, Settings pages, filter chips): drive opacity + `s1`–`s2` rise from a single
    `Spring` (`springModerate`) so rapid switching turns around seamlessly instead of flashing.
  - *Phase swap* (Skeleton → rows, rows → EmptyState): cross-fade in a stable footprint.
  - *Destructive removal*: fade over `exitMs`, collapse height on a Spring, reflow siblings over
    `reflowMs` (`ListView` `remove`/`displaced`) so the outcome is unmistakable.
  - *Search results* snap instantaneously with zero per-keystroke choreography.
- **Stagger** is reserved for rare ceremonies (What's new, first run): `handoffMs` steps, ≤ 4
  items, first entry only — never on routine lists, never on re-filtering.
- **Gestures:** track 1:1 (`spring.snap` in `DragHandler.onTranslationChanged`), sample release
  velocity with `Fling`, seed the release spring with that velocity, and derive linked fades from
  position. Dismiss on `Theme.swipeThreshold` or `Theme.swipeFlick`; damp wrong-way drag with
  `Theme.swipeDamp` (models: `NotifCard.qml`, `IslandBar.qml`).

## 7. Cost: 0 % CPU at Rest

`bin/kuwai-check` enforces the rest budget. Never reintroduce what broke it before:
- Never attach a `Behavior` to a high-rate signal (PipeWire peaks, media positions): sample on a
  ≤ 30 Hz `Timer` and assign directly.
- Share one beat (`Theme.stepEvery` with `stepUsers++`) instead of per-item timers.
- Every `FrameAnimation` and `Spring` must settle (never bind target to current value; always set
  `epsilon`).
- Never keep a live `ShaderEffectSource` or `layer.enabled` over an animating child: snapshot with
  `live: false` + `scheduleUpdate()` on transitions only.
- Gate watchers, peak monitors, and pollers on visibility. Streaming helpers start under
  `setpriv --pdeathsig KILL --`; one-shot `Process` instances clean up on exit. Prefer `FileView`
  `watchChanges` or D-Bus signals over polling timers.
- Any surface not currently shown is unmapped (`LazyLoader` or 1×1).

## 8. Break It (`break-ui`, kuwai edition)

Before calling any surface done, verify it against worst-case inputs:
- **Text size 100 / 120 / 200 % (`--scale`)**: zero clipping, zero overlap, icons scale with text.
- **Extreme strings**: 200-char notes, deep paths, CJK titles, emoji app names, 1-char and empty
  strings.
- **Cardinality**: 0, 1, 2, and 40 items; `+N` overflow; 12 accounts; dual screens with mixed DPI.
- **Every state**: loading (`Shimmer`), empty (one sentence + action), stale (age shown),
  unavailable (once, never rows of dashes), error (what happened + retry), armed/confirming, busy.
- **Themes & accessibility**: light accent themes (verify ≥ 4.5:1 button ink), high contrast,
  reduced motion, keyboard Tab/Space/Enter + `FocusRing`, screen-reader `Accessible` names.
- **Rapid interruption**: click tabs/chips 5× fast, hover in/out mid-grow, open/close mid-morph.
- **Fullscreen**: only `Settings.notifFullscreen` items promote to overlay; nothing reserves space.

## 9. Prove It

```sh
RUN=$(mktemp -d /var/tmp/kuwai-XXXXXX)                 # one folder per run; remove only this one
TMPDIR="$RUN" bin/kuwai-rehearse <panel> --scale 2 --out "$RUN/panel"   # inspect sheet.png yourself
TMPDIR="$RUN" bin/kuwai-rehearse --changed --gate --out "$RUN/changed"  # the scenes your change can move (a job never runs the full gate)
bin/kuwai-tokens --check && bin/kuwai-comments --check && bin/kuwai-brand --check
bun test ./tests ./shell && python -m pytest -q -p no:cacheprovider tests
bin/kuwai-ui-test --compile-components
bin/kuwai-check                                        # live load, compile sweep, idle CPU, RAM, orphans
```

On a live session (`verify-kuwai` skill): use `qs ipc -p <shell> call test …` and `grim`. Never
move the pointer, type synthetic text, open keyboard-grabbing panels, or touch media. After every
save, confirm `Configuration Loaded` in `qs log`: a failed reload silently keeps the old shell.
Always state what you could not verify (real pointer drag/hover timing, login screen, hardware).

## 10. Traps That Shipped

- **Never add an inline `component Foo:`** inside an existing QML file — Quickshell's live reload
  rejects it (`"Foo is not a type"`, commit `b9d401d5`). Put every new component in its own `.qml`
  file (e.g., `IconGlyph.qml`).
- **Never name a property `data`** on an `Item`/`FocusScope` — it shadows the children list. Use
  `report`, `model`, or `info`.
- **`implicitWidth` on `Text`/`Label` is read-only in Qt 6.12** — size the container instead.
- **Missing imports (`QtQuick.Effects`, `Quickshell.Io`)** fail only at reload/compile time;
  `bin/kuwai-loadtest` misses lazily compiled files, so rely on `kuwai-check`'s compile sweep and
  `bin/kuwai-ui-test --compile-components`.
- **`Spring.snap(v)` breaks target bindings** — use `settle()` for bound targets.
- **Never reset start values on an animation's first tick** — set them synchronously in the change
  handler before starting the animation to prevent a 1-frame flash.
- **Never toggle `layer.enabled`/`layer.effect` inside the handler that triggered teardown/resize**
  — defer via an owned `Timer` (`ScrollFade.settle`), or Qt 6.12 crashes (`center-keys` test).
- **Never bind `visible` on `ScrollFade`/`ScrollHint`** — let them follow their `Flickable`.
- **HyDE theme switches restart Waybar** — re-apply with `kuwai bar apply` after 3 s / 10 s.
- **Security & lifecycle invariants:** external text uses `Label` or `Text.PlainText`; links go
  through `Links.safeLink`; command arguments are passed as argv items (never shell-interpolated);
  user-launched apps/links/files go through `Apps.open`/`Apps.run`/`Apps.launch`.
