# Island notch, fullscreen layers, and paused media

The top island shows rest status, expands on hover or click into panels, tucks strictly beneath fullscreen windows (leaving only the corner privacy dot when mic/camera is active), keeps paused media accessible, and pins Shortcuts on a solo `Super` long-press.

## Sub-features

- `notch-rest-expand` hovers and clicks the notch to open and close panels cleanly.
- `notch-fullscreen-hide` drops the resting island beneath fullscreen windows even when mic/camera is active, while `PrivacyOverFilm` displays the corner privacy dot.
- `notch-paused-media` keeps a paused MPRIS player reachable for hover preview and click/pull-down into `MediaPanel` until closed or dismissed.
- `notch-super-hold` opens `KeysPanel` pinned after a solo `Super` hold and closes on release only when another key was pressed during the hold.

## How to get to it (user POV)

- Hover or click the top center notch on any monitor.
- Toggle fullscreen on an active window (`Super+F`).
- Pause active media and hover or click the notch media pill.
- Hold `Super` alone for ~900 ms to open Shortcuts; press `Esc` or tap `Super` to close.

## Driving it with kuwai-sandbox-session

Preconditions:

- Sandbox `<id>` is running with `kuwai-islandbar` mapped and `selftest <id>` passing.
- `bin/kuwai-sandbox-session logs <id> --errors` shows zero QML/JS runtime errors.

- **Run built-in notch & hover journeys.** Run `bin/kuwai-sandbox-session scenario --id <id> notch --out <evidence>/notch` and `bin/kuwai-sandbox-session scenario --id <id> hover-cards --out <evidence>/hover`. Both exit `0` and save per-step captures.
- **Verify fullscreen layering.** Launch a window inside the sandbox, toggle fullscreen via Hyprland dispatch, and inspect `bin/kuwai-sandbox-session hypr <id> layers` plus `bin/kuwai-sandbox-session capture <id> --output HEADLESS-1 --layers --out <evidence>/fullscreen.png`. Confirm `kuwai-islandbar` is NOT on overlay layer `3` at rest.
- **Verify keyboard panels & Shortcuts persistence.** Run `bin/kuwai-sandbox-session scenario --id <id> keyboard-panels --out <evidence>/kbd`. Confirm `KeysPanel` stays mapped until explicitly dismissed (`Esc`).
- **Proof.** Retain `<evidence>/notch/*.png`, `<evidence>/fullscreen.png`, and `bin/kuwai-sandbox-session logs <id> --errors` JSON output.

## Gotchas

- Never use `bin/kuwai-sandbox-session` against `HYPRLAND_INSTANCE_SIGNATURE` from the host; always pass the sandbox `<id>`.
- Hover previews include a brief pointer-bridge grace delay; wait ~250 ms after moving away before asserting a hover card closed.
- Starting a host screen recorder folds an open island on the live desktop; inside the sandbox use `capture` / `record` instead.
