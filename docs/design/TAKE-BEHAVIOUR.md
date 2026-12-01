# A dictation take: where the words live, where the text goes

One take, three programs: the voxtype fork (records, shows live words as
preedit, delivers), shuush (toggle, cleanup, the pill), kuwai (ring, seat,
monitor). This page is the behaviour all three obey. The chart is checked with
TLC (`take-behaviour/Take.tla`, every rule below holds in all 317 states);
re-run it with pstack's statechart skill:

```sh
statechart docs/design/take-behaviour/Take.tla --config docs/design/take-behaviour/Take.cfg \
  --view docs/design/take-behaviour/view.ts --out /tmp/take-chart
```

## The rules

1. **The take belongs to the window it started in (the target).** The toggle
   records it at key-down (`takes/<id>/target_window`); the fork reads it once
   at the take's start (`TakeIdentity`). Commands (F10) record theirs the same
   way and publish it the same way, so the ring and the pill follow them too.
2. **Live words have exactly one home** (`OneHomeForWords`): the target's
   field (preedit) while a field of the target has the input method, else the
   pill. Never another window's field (`NeverInAnotherWindow`), never a
   private field (`NoWordsInPrivateField`).
3. **The text lands once, in the target** (`TextLandsOnceInTarget`,
   `NothingLost`), even when you are elsewhere by then: the fork focuses the
   target, inserts, and gives focus back to where you were (`FocusComesBack`).
   A target that closed gets nothing: the text is copied and the pill says
   "Window closed · copied" (`ClosedWindowKeepsText`).
4. **Never twice in the target** (`NoDoubleWordsInTarget`). Chromium (T3
   Code, Brave, every Electron app) keeps a preedit as typed text when it loses
   focus. Those words are removed before the final text goes in, and only in
   the field they were left in.
5. **A cancelled take leaves nothing** (`CancelLeavesNothing`,
   `NoLeftoverLiveWords`): words a field kept are removed when you come back to
   that window (the binding waits up to two minutes for it).
6. Private fields keep today's rule: no live words, never inserted.

## The chart

```mermaid
stateDiagram-v2
  s0: Idle
  s1: Private field: no words shown
  s2: Words in the field
  s3: Words in the pill (terminal)
  s4: Words in the pill, you are elsewhere
  s5: Words in the pill, old words left in the field
  s6: Cancelled: nothing inserted
  s7: Done: text in the take's window
  s8: Private: never inserted
  s9: Ended: old words removed when you come back
  s10: Window closed: copied
  s11: Visiting the window
  s12: Text in, focus going back
  s13: Visit interrupted
  s14: Focus kept moving: kept for Bring it back
  [*] --> s0
  s0 --> s1: you start a take
  s0 --> s2: you start a take
  s0 --> s3: you start a take
  s2 --> s4: the window closes or you switch away (Alt+Tab, Satty, launcher)
  s2 --> s5: you switch away (Alt+Tab, Satty, launcher)
  s3 --> s4: the window closes or you switch away
  s1 --> s6: you press Esc twice
  s2 --> s6: you press Esc twice
  s4 --> s2: you come back
  s5 --> s2: you come back
  s5 --> s4: the window closes
  s4 --> s3: you come back
  s3 --> s6: you press Esc twice
  s1 --> s8: the text is ready
  s2 --> s7: the text is ready
  s3 --> s7: the text is ready
  s4 --> s6: you press Esc twice
  s5 --> s9: you press Esc twice
  s4 --> s10: the text is ready
  s4 --> s11: the text is ready
  s5 --> s11: the text is ready
  s9 --> s6: you come back later or the window closes
  s11 --> s12: the field takes it
  s11 --> s13: the window closes or you switch during the visit
  s12 --> s7: focus goes back
  s13 --> s10: the window closed mid-visit or it gives up
  s13 --> s11: it tries once more
  s13 --> s14: it gives up
  s13 --> s9: it gives up
```

The chart hides one Esc (it only arms "Esc again to cancel", nothing moves) and
steps that stay in one box.

Two corrections to the first proposal, found by the model:

- *"Withdraw the preedit before the new window can receive anything"* is not
  possible for Chromium: the field keeps the words on blur, before any input
  method hears of it. The rule became: never show them anywhere else, and
  remove what a field kept, in that field only (rule 4).
- A cancel while away first planned a visit to clean the field. TLC found a
  path (two interruptions) that left the words there with nothing owing them;
  the fix is the binding waiting for the window to come back, which is also
  cheaper (no focus jump for a cancel).

## Who writes what (one writer each)

| Fact | Writer | File / channel | Readers |
|---|---|---|---|
| the take's target | shuush toggle / `shuush do` at key-down | `takes/<id>/target_window`, link `voxtype/target_window` | fork, kuwai, pill |
| where the words are | the fork's input-method thread | `voxtype/take_live.json` `{take, seq, pid, target, words}`, `voxtype/live_in_field` | pill |
| how the take ended | the fork's daemon | `voxtype/outcome.json` (`window_closed` is new) | pill, shuush ledger |
| the take's text goes to its window | the fork (`[output] take_window`), marked per take | `takes/<id>/take_window` | shuush cleanup (does not refuse a focus change) |
| a shell panel holds the keyboard | kuwai `KeyOwner` (written before the panel takes the keys) | `kuwai/keys` | fork, `shuush do` |
| the pill's seat kind and window box | kuwai `VoxTarget` | `kuwai/voxtype-pill.json` | pill |
| the pill's position | the pill, from `pill.mjs` `seatSpot` | `kuwai/voxtype-pill-seat.json` | kuwai ring |

`take_live.json` numbers every change (`seq`); a reader drops a record from
the same daemon (`pid`) whose number is not past the one it holds, and one
about another take. No reader polls: they watch the files.

## Order of events, and the wrong orders

The fork decides at the input method's `done` event, never on a timer:

1. **A field activates the input method.** Before the `done` is applied, the
   fork asks Hyprland's socket who holds the keyboard (`j/activewindow`, and
   `kuwai/keys`). The answer tags the activation with its window. Hyprland
   moves focus before it tells the field, and the field answers before the
   input method hears of it, so the answer is already the new window: there is
   no order in which the fork sees the old window for a new field.
2. **Preedit only for the target's tag.** Another window's or a panel's field
   gets nothing shown, no commit, no deletes, and its text is not read.
3. **Words lost on blur carry the window they were lost in.** Only that
   window's field may have them removed, and only when its text is exactly
   "what it had before" + "those words".

Wrong orders, and what happens:

- *The launcher's field activates before `kuwai/keys` says "panel".* Cannot
  happen in kuwai: `KeyOwner` writes the file synchronously (`blockWrites`) in
  the same change that gives the panel the keyboard, before the compositor
  hears of the panel's new focus. Another shell's layer surface that writes no
  such file: Hyprland's focused window is still the target, so the words could
  show there. Named as a risk below.
- *Focus returns to the target before Chromium reports its text.* The fork
  shows nothing until the field answers (an empty commit asks), then removes
  the kept words and shows the preedit again: verified in the sandbox.
- *You move focus during a visit.* The commit is refused (the activation is no
  longer the target's) or a typing driver's own check fails: one more visit;
  then the take is kept (Bring it back) and focus stays where you put it.
- *The window closes during a visit.* Hyprland reports it gone; nothing is
  typed anywhere; the text is copied.
- *A late record from the last take.* `take_live.json` carries the take id;
  the pill ignores another take's record and falls back to the marker.
- *Two quick takes in different windows.* Take 2 binds for window B; take 1's
  kept words in window A stay owed to A (their tag), and its delivery visits A
  and returns to B. Take 2's own preedit is withdrawn during that visit and
  comes back when B regains focus (B's field may keep it as typed text for
  those few milliseconds; the same removal applies).
- *Delivery retried.* The daemon visits at most twice and delivers once per
  take (`TextLandsOnceInTarget`); the visit never types itself.

Deadlines exist only for events that may never come, and each logs when it
fires: the target's field taking the input method (400 ms, then the text is
typed), a shell panel letting go of the keyboard (5 s, then the take is kept).

## How the text gets into a window you left

Measured in a nested Hyprland (`bin/kuwai-sandbox-session`):

- An input-method commit cannot reach a window without focus: the protocol
  talks only to the focused text field.
- A paste by window address (`hl.dsp.send_shortcut`) needs no focus change,
  but Hyprland refuses it without a physical keyboard, so the sandbox cannot
  prove it. It would also leave Chromium's kept words in the field (rule 4).
- **A visit** (focus the target, commit, focus back): Hyprland moves focus in
  about 5 ms, the field answers within a frame or two. This is what the fork
  does. A target on another workspace means that workspace shows for the
  visit's few frames.

## Seats (one rule, `shuush/osd/kitsune-hud/pill.mjs` `seatSpot`)

kuwai (`shell/modules/voxtype/voxRing.mjs` `pillSeat`, `fieldBox`) decides the
seat *kind* and the window's box; the pill's `seatSpot` turns it into a
position. Dictation and commands (F10) use the same two functions.

| Target | Seat |
|---|---|
| a terminal, most apps | centred on the window's bottom edge (on the ring's seam, or just inside a maximised window), never a corner |
| a composer (T3 Code, a chat box the accessibility tree shows) | above the field with a line of gap; the box grows upward with the take |
| fullscreen, or the target off-screen / on another workspace | under the island on your monitor, saying "→ App" |
| dragged | where you dropped it, remembered per app (`~/.local/state/shuush/pill-spots.json`); dropped off the window forgets it |

The pill's monitor follows the target's window (`DictationLive.takeScreen`);
when the target is off-screen it is the monitor you are on.

T3 Code shows no accessibility tree unless it is started with
`--force-renderer-accessibility`; without it, the composer is estimated.
