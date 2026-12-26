# kuwai — states, type, motion, and the road to 9.5

Written 2026-11-05. Measured on the live shell, not guessed. Preview of the
target behaviour: `island-states.mp4` (one loop: rest → banner → loading →
error on the row → retry → progress → success → rest), source in
`stageshow-island/`.

## Where we are (measured)

| Fact | Number | Target |
|---|---|---|
| QML files / lines | 161 / 33.9k | — |
| Distinct font sizes | 25 | 9 (the scale below) |
| Literal durations vs tokens | 188 vs 183 | 0 literal outside Theme |
| Raw hex colours outside `config/` | 84 (3 most common now tokens) | 0 |
| `Qt.rgba(...)` literals | 381 | surfaces/inks from Theme |
| Panels with a loading skeleton | 3 (Updates, Agents, Clipboard) | every panel that waits |
| Shell memory after ~8 hot reloads | 488 → 672 MB | ≤ 450 MB, flat |

The reload number is the important one: each Quickshell reload leaves
~25–30 MB behind. Agents editing the live tree reload it dozens of times a
day — that is most of the "memory leak" you feel. The `stable` worktree
exists for exactly this; the live shell must run from it.

## The state system (every surface, same rules)

| State | Shows | Rules |
|---|---|---|
| **Rest** | clock, one count chip per waiting thing | The chip is the memory; banners are said once. |
| **Banner / peek** | what happened + one action | Grows out of the notch. Never more than one action button. |
| **Loading** | skeleton at the content's own geometry | Appears only after 150 ms (no flash), stays ≥ 400 ms once shown, breathes (opacity 1↔0.55, 1.4 s). Never a centred spinner in an empty panel. |
| **Empty** | one quiet line + the next useful action | "Nothing to update · Check now", not a blank card. |
| **Error** | on the thing that failed, in orange, with Retry beside it | Never a modal, never a separate summary card, never a stale failure after a restart (the bug in the screenshot). Words say what failed and what to do. |
| **Progress** | in the notch (ring + step) | The panel folds into the notch; work continues without holding a panel open. |
| **Success** | said once (≤ 1.7 s), green check, then gone | No "Unlocked" + "Welcome back" twice: one moment per event. |

## Type scale (`Theme.t*`)

10 caption · 11 footnote · 12 sub · 13 body · 14 callout · 15 headline ·
18 title3 · 20 title2 · 24 title1 (displays scale from the screen). Hierarchy
comes from colour (Primary .96 / Secondary .72 / Tertiary .50) and one
weight step (Medium → Semibold) **before** size. Numbers that change use
tabular figures. Migrating files onto the tokens is per-module work, not a
blind replace (`size:` also means icon size).

## Motion

- **Open:** shape springs (surfaceIn, ~3% overshoot when growing); content
  fades/unblurs in 160 ms late, once the shape is mostly there. From a key it
  is there from the first frame and grows with the shape.
- **Close:** content out first (90 ms), shape follows 110 ms later,
  critically damped. Closing is faster than opening.
- **Keyboard-driven and repeated actions:** no entrance animation.
- **State swaps inside a control:** every state stays mounted in one cell and
  crossfades (no pop-in, no width jump).
- **Overshoot** only after a flick or for a moment you plugged in.
  The lock stack's arrival no longer overshoots (2026-11-08); OutBack remains
  only on the lock's swipe snap-back (a flick) and its padlock shackle.
- **Reduce motion:** fades only.

## The clipboard shelf: who moves it, and when

The shelf (`shell/modules/clipboard/ClipboardPanel.qml`, the `ListView`
`shelf`) has two things that move: the **selection** (`selKey`, and `curKey`
derived from it by `ClipState.pick`) and the **position** (`contentX`).
Fixed 2026-12-04: a new search left the first card flush against the strip's
edge (`positionViewAtBeginning` ignores `leftMargin`). The strip then did not
count as being at its start, so ScrollFade faded its left 18 px and swallowed
the card's edge and ring. Proof: `clipboard/shelf-*` scenes, rule `chosen-cut`.

What sets the selection:

| Who | Where |
|---|---|
| A new search (every keystroke), opening, a kept edit | `first()` from `onQueryChanged`, `onOpenChanged`, `onItemsChanged` |
| Keys: ←→↑↓, PgUp/PgDn, Home/End (empty search) and Ctrl+Home/End, ⌥←, ⌥1–9 | `key()` → `move()`, `backToLast()` |
| The pointer: a click, ⌃-click, ⇧-click | `ClipCard` taps → `select()`, `mark()`, `markRange()` |
| The list changing under it (a delete, a pin, a filter) | `settleRows()`: a key that left falls to its neighbour (`anchorAround`) |
| Undo | `undoDelete()` |
| The pointer scrolled it out of view | `scrollSettle` → `ClipState.followScroll` |

What sets the position: `settleRows()` → `shelf.showStart()` / `shelf.show(i)`
(through `ClipState.shelfX`), and the pointer itself (`shelf.scrollBy`
touchpad 1:1, `shelf.notches` wheel glide, a drag or flick). Nothing else
writes `contentX`.

The rules:

1. **One placement.** Every change (rows, selection, filter, date, count,
   width) asks for `settleRows` with `Qt.callLater`. It runs once the model
   has changed and after `forceLayout()`, so it never places against a stale
   list. It re-clamps `contentX` to the list's real ends every time, so a
   list that shrank under the shelf never leaves it past its end.
2. **The chosen card shows whole.** It is kept `keepIn` px clear of each side
   (the margin, and past the fade, `max(16, fade reach)`), and the shelf moves
   no further than that takes. The first entry (only headers before it) is
   shown from the true start, header and margin included. That is where the
   fade switches off.
3. **A new search starts at the start**, like Spotlight. Each keystroke
   selects the first result and puts the shelf at its start. Clearing the
   search is a new search. A type or date filter keeps the selection if it is
   still listed (shown whole); if not, the first entry is selected, at the
   start.
4. **One owner at a time.** The pointer owns the position while it scrolls
   (`pointerOwns`: a glide, a drag or flick, or the 180 ms after the last
   wheel tick). Meanwhile a list change only re-clamps. Anything you ask for
   (a key, a click, typing, a filter) takes it back at once (`letGo()` stops
   the glide, the settle timer and any flick). Keys and typing never animate.
   Only the wheel glides (`microMs`, ease-out; instant under Reduce Motion).
5. **After the pointer, the selection follows the view, not the other
   way.** If the chosen card is still whole on screen, it stays. If not, the
   first card clear of the sides becomes the selection, from the side the
   shelf moved toward. Because that card already fits, nothing moves after
   the scroll ends.
6. **Reopening, or a new width, starts over.** Each open shows the newest
   copy at the start. A width change (text size, first layout) puts the shelf
   at its start, then shows the selection.
7. **At rest nothing runs:** no timer or animation is left going once the
   shelf settles.

## Quickshell practices (from bugs we actually hit)

1. **Never hot-reload the live session.** Develop in the dev tree with a
   second `qs -p` instance or after `kuwai promote`; reloads leak.
2. **`HyprlandFocusGrab.windows` must name the popup window by id.** `parent`
   inside a `PopupWindow` is not the window — that broke the bell's quick list
   (first click inside counted as "outside").
3. **Lazy everything:** `LazyLoader`/`Loader { active: shown || closing }`;
   unload panels ~10 s after close.
4. **No function calls in hot bindings** that rebuild arrays on every model
   change (the bell list ran 4× per notification while closed).
5. **Stop media before teardown** (`Component.onDestruction: stop()`), decode
   video on one screen only, `sourceSize` on every Image.
6. **Validate anything spliced into a Hyprland Lua dispatch** (addresses:
   `^0x[0-9a-f]+$`); use the real API (`hl.dsp.focus`, not
   `hl.dsp.window.focus`, which silently failed and broke paste-back).
7. **Restart-safe services:** a result is shown only if this session saw it
   finish (`Updates.ownedRun`); a dead job is cleared, not reported.
8. One `services/Run` for processes; one Popover component for every popup.

## Road to 9.5 (in order; each is a finishable step)

1. **Reliability (6.5 → 9):** live shell from `stable`; commit; `kuwai-check`
   gates promote; a reload-leak test (10 reloads, Δ < 20 MB).
2. **Memory (6.5 → 9):** panel unloading; find the reload leak (Pointer/
   Process/FileView singletons are the first suspects).
3. **States (→ 9):** apply the table above to Updates, Notifications,
   Clipboard, Wi-Fi/Bluetooth, Launcher; one `StateView` component.
4. **Type & colour (→ 9):** migrate modules onto `Theme.t*` and colour
   tokens, island first; `kuwai-check` fails on new literals.
5. **Login (6 → 9):** trace the greeter → Hyprland black gap; one handover,
   monitors on together.
6. **Island quick list / popovers (→ 9.5):** one Popover component with the
   grab fix, hold-to-open with a fill, Esc and outside-click close.
7. **Polish pass with the preview as the bar** — every surface should hold up
   frame-by-frame like `island-states.mp4`.

## Idle: away from the machine

Written 2026-12-04 after "it locked with Caffeine on, and didn't dim first".
Times and holds are in [`docs/IDLE.md`](../IDLE.md); the times come from one
function, `ladder()` in `shell/services/idleLadder.mjs`, and
`tests/shell/idle-ladder.test.mjs` walks this chart against it.

```
                     any input: Active at once, brightness back exactly as it was
      ┌──────────────────────────────┬───────────────────────────┐
      │                              │                           │
   Active ──dim──▶ Dimmed ──fade──▶ Fading (15 s, every screen) ──lock──▶ Locked
      │                                                                    │ ▲
      │        Super+L · lid closed · sleep from the menu · loginctl ─────▶│ │ any input:
      │        (never held, Caffeine included)                             │ │ the lock's face,
      │                                                                    ▼ │ never past it
      │                                                      Saver over the lock (a still)
      │                                                                    │ │
      │                                                                    ▼ │
      │                                                               Screens off
      │
      └── on battery, still away: Locked first, then Asleep (sleep is never before the lock)
```

| State | Entered when | Left when | On every monitor |
|---|---|---|---|
| Active | any input | the dim's time with no input | — |
| Dimmed | `dim` without input, nothing holding | any input: each screen's own level back | brightness (DDC on monitors), keyboard light off |
| Fading | `fade` (15 s before the lock) | any input: the fade lifts in `Theme.enterMs`, no lock; or 15 s: Locked | a black layer, click-through |
| Locked | the fade ran out, or a lock asked for | the password | a lock surface each |
| Saver over the lock | `lockSaver` untouched on the lock | any input, an alarm ringing, the screens off | inside each lock surface |
| Screens off | `lockedOff` untouched on the lock (or `off` with Lock set to Never) | any input | DPMS |

Holds (which steps each one stops) are the table in `docs/IDLE.md`. In short:

- **Caffeine** stops every step before the lock and the lock itself until it
  ends (its own timer, or off). It never stops a lock you ask for, the lid or
  a sleep, and once locked it holds nothing.
- **Someone is there** (a call, a screen share, a film playing) stops the same
  steps, with no limit: the hold ends when the call or the film does.
- **A hold that can be left behind** (an app's inhibit, a fullscreen window,
  dictation) stops them too, but after `idleAwakeLockMins` (1 h) without input
  the lock comes anyway, faded first like any other.
- **Battery or power** picks the times (`idle*Ac`, `idle*Battery`); on battery
  the screens go off on the lock before its saver would come.
- **Several monitors** go through each state together: one idle clock, one
  dim for all outputs, one fade layer and one lock surface per screen.
