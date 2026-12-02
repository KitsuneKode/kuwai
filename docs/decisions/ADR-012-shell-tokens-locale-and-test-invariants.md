# ADR-012: Shell Design Tokens, Locale Formatting, and Test Harness Invariants

- **Status:** Accepted
- **Date:** 2026-11-29
- **Context:** Extracted from decision-record comments across `shell/config/` and `tests/` per [ADR-010](ADR-010-comment-ban-and-ratchet.md).

## 1. Shell Surface Ladder, Sizing, and Accent Colour Math (`shell/config/Theme.qml`, `TipClock.qml`, `Paths.qml`)

### Decision
- **Four-step ascending glass ladder**: Surface opacity steps strictly monotonically (`panelBg` 74%, `surfaceBg` 78%, `pillBg` 82%, `dockBg` 86%) over the `#0b0b0f` desktop ground so nested chrome never flattens into a single tone.
- **Menus on the island's glass**: Menus, tooltips and confirmations use `GlassCard { level: "menu" }` (the island's near-black at 86%, a 0.12 sheen, a crisp `menuEdge` line) rather than the lighter `elevated` glass, so their tertiary text keeps 4.5:1 even over a white window with nothing blurred (`tests/shell/glass-and-fill.test.mjs`). This replaces the opaque `menuSurface` of the first version.
- **Four fixed island panel widths**: Every island panel snaps to one of four discrete widths (`460`, `640`, `800`, `980`) so switching tabs or panels does not trigger erratic sideways morphing.
- **Text-scale growth (`Theme.sp(n)`)**: Any length that holds text scales through `Theme.sp(n)` rather than a raw pixel constant, growing proportionally with the user's text-size setting.
- **Minimum output geometry guard (`Theme.screenSize()`)**: Output geometry clamps against a `320px` floor so transiently zero-sized Wayland outputs during hotplug or wake never collapse panel anchors or divide by zero.
- **Vivid accent HSL clamping and single live transition**: Wallpaper- and palette-derived accents clamp saturation (`S >= 0.62`) and lightness (`L` in `0.62..0.74`) so tinted indicators stay legible on dark glass. `Theme.accent` commits atomically while `Theme.accentLive` interpolates across colour changes via a single `ColorAnimation`.
- **Fluid Functionalism motion tiers and Dynamic Island spring physics**:
  - Springs are grouped into `fast`, `moderate`, and `slow` tiers solved for ~0.1% settle (`ζ · ω · d ≈ 6.9`); exit transitions use quicker easing tweens rather than lingering springs.
  - The Dynamic Island uses an underdamped grow spring (`ζ = 0.8`, ~1.5% give) and critically damped shrink/keyboard transitions so closing or typing never overshoots.
  - Working rings share one 3-second `stepClock` beat so multiple active agents pulse in phase instead of creating visual jitter.
- **Toast stack physics**: Notification cards follow Sonner stack parameters (`368px` width, `14px` gap, 3 visible cards, `0.05` scale step per depth level), elastic wrong-way drag resistance `d / (1.5 + |d| / 20)`, and a `45px` distance / `0.11 px/ms` velocity dismiss threshold.
- **Warm tooltip window (`TipClock.qml`)**: A shared 400 ms warm window lets adjacent icon tooltips appear immediately when skimming a toolbar without re-paying the initial hover delay.
- **Per-instance lock sentinel (`Paths.qml`)**: Lock state files live under `XDG_RUNTIME_DIR` scoped by Hyprland instance signature so concurrent or restarted sessions never collide.

### Rationale
Encoding these invariants once in `shell/config/` keeps every panel visually consistent and lets `bin/kuwai-tokens --check` and `tests/shell/theme-recolour.test.mjs` enforce them mechanically.

---

## 2. Zero-`QTranslator` i18n and Locale-Driven Date Formatting (`shell/config/tr.mjs`, `Tr.qml`, `dates.mjs`, `Dates.qml`)

### Decision
- **No `QTranslator` / no `Intl` dependency**: Quickshell 0.3.2 does not expose `QTranslator`, and Qt's QML JavaScript engine lacks `Intl`, `Intl.PluralRules`, ES lookbehind, spread in some positions, and regex named capture groups.
- **Catalogue-driven translation (`tr.mjs`, `Tr.qml`)**: Translations load from per-language JSON catalogues keyed by English source text, implement CLDR plural rules directly in pure ES-safe JS, and perform plain-text placeholder substitution only. External untrusted strings (window titles, notifications, feed items) are never passed through translation lookup.
- **Qt-derived locale date skeletons (`dates.mjs`, `Dates.qml`)**: Human-facing date formats are sliced from Qt's own `Qt.locale().dateFormat(Locale.LongFormat / ShortFormat)` strings, preserving field-owned suffixes (such as CJK `年`/`月`/`日`) and lighter inter-field separators. Machine-facing keys and filenames always stay ISO `yyyy-MM-dd`.
- **`pragma Singleton` placement**: Quickshell 0.3.2 stops scanning pragmas at the first `{`, so `pragma Singleton` must remain on line 1 of singleton QML files.

### Rationale
Deriving skeletons from Qt's locale tables avoids maintaining hand-written date patterns for dozens of locales while staying compatible with Qt's QML JS engine constraints.

---

## 3. Shell Stability and Visual Test Harness Invariants (`tests/`)

### Decision
- **Never restart the shell while locked (`tests/shell/stability.test.mjs`)**: Output-wake and hotplug handlers must not restart the shell while the lock surface holds `ext-session-lock-v1`; restarting kills the lock client and triggers Hyprland's "lock screen died" fallback.
- **Cache `Quickshell.iconPath` through `NotifAdapters` (`tests/shell/stability.test.mjs`)**: Repeated uncached icon lookups trigger a Qt `QIconLoader::findIconHelper` crash under churn; all shell icon lookups route through the cached adapter.
- **Prevent display sleep while agents work on AC (`tests/shell/stability.test.mjs`)**: Keeping external outputs awake during active AC agent runs avoids Hyprland monitor-disconnect workspace shuffling.
- **Defer `ScrollFade` layer teardown (`tests/shell/resource-lifecycle.test.mjs`)**: Detaching active Qt Quick shader layers synchronously during view destruction crashes the scene graph; teardown is deferred cleanly.
- **Single `mpvpaper '*'` screensaver decoder with persistent CPU fallback (`tests/test_livewall_playable.py`, `tests/shell/resource-lifecycle.test.mjs`)**: Running one wildcard decoder avoids multiplying VRAM across monitors, and `filmOnCpu` persists once hardware decode fails so the screensaver never loops on a broken VAAPI path.
- **Local assistant compaction framing (`tests/agent/test_compact.py`)**: `hermes3` compaction summaries are injected as an opening user/assistant exchange rather than a second system message (measured 5/5 vs 0/5 reliable tool-calling retention).
- **Rehearsal harness pre-wake and worst-case ground (`tests/ui/rehearse.qml`, `bin/kuwai-rehearse`)**:
  - `rehearse.qml` pre-wakes every singleton service before scene 0 so seed files settle before the first screenshot.
  - Rehearsal renders panels against a `#ffffff` background so 94%-opaque dark island chrome is judged against worst-case bright wallpaper contrast.
  - `/*SCENES*/` and `/*SERVICES*/` in `tests/ui/rehearse.qml` are literal template substitution tokens injected at runtime by `bin/kuwai-rehearse` and must remain intact.
