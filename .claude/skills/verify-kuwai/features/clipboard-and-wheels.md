# Clipboard, wheel pickers, focus rings, and scrollbars

Every wheel picker commits high-res mouse/touchpad scrolls immediately with full-column hit targets, focus rings appear only on keyboard navigation, scrollbars expose a 24 px track-clickable target, sliders take immediate resting wheel input, and pressing Enter on an empty off-state Clipboard enables collecting cleanly.

## Sub-features

- `wheel-scroll-click` commits discrete and pixel-delta wheel scrolls without bounce-back and hits the rendered row accurately across the full column width.
- `focus-ring-keyboard-only` hides `FocusRing` on mouse clicks (`FocusVia`) and shows it immediately on Tab/arrow navigation.
- `scroll-hint-24px` offers a 24 px wide grab/click track that jumps smoothly and respects Flickable margins and `originY`.
- `clipboard-empty-enter` turns clipboard history on cleanly without a ReferenceError when pressing Enter on the empty disabled shelf.

## How to get to it (user POV)

- Open Calendar → Timers or Alarms and scroll or click anywhere in the Hours/Minutes/Seconds columns (including over `h`, `min`, `s`).
- Click a control with the mouse (no white focus ring); press `Tab` (focus ring appears).
- Drag or click along any panel's right-edge scrollbar, or scroll directly over a brightness/volume slider.

## Driving it with kuwai-sandbox-session

Preconditions:

- Sandbox `<id>` is running with `selftest <id>` green.

- **Rehearse Calendar Timers & Clipboard.** Run `TMPDIR=<tmp> bin/kuwai-rehearse --gate --out <evidence>/input calendar clipboard`. Confirm `0 wrong`, `0 small-target`, and inspect `calendar_timers-wheel.png`.
- **Verify interactive keyboard/pointer flows.** Run `bin/kuwai-sandbox-session scenario --id <id> keyboard-panels --out <evidence>/kbd-panels` and verify `logs <id> --errors` reports zero `ReferenceError` or `TypeError` lines.
- **Verify pure math & regression suites.** Run `bun test tests/shell/island-input-ergonomics.test.mjs tests/shell/tick-hub.test.mjs`.
- **Proof.** Retain `calendar_timers-wheel.png`, sandbox scenario logs, and bun test output.

## Gotchas

- `ScrollHint` hides its `MouseArea` whenever `opacity === 0` so invisible scrollbars never fail hit-target checks or steal edge clicks.
- Clicking a slider while its parent Flickable is actively scrolling intentionally passes the wheel through to the page until the scroll settles.
