# A dictation take: where the words live, where the text goes

One take, three programs: the voxtype fork (records, shows live words as
preedit, delivers), shuush (toggle, cleanup, the pill), kuwai (ring, seat,
monitor). This page is the behaviour all three obey. The chart is checked with
TLC (`take-behaviour/Take.tla`, every rule below holds in all 327 states);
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
   field (preedit) while a field of the target has the input method and has
   said what it kept of earlier words, else the pill. A field that came back
   and has not answered yet is not a home: the words are in the pill
   (`take_live.json` says `"pill"`), never nowhere. Never another window's field (`NeverInAnotherWindow`), never a
   private field (`NoWordsInPrivateField`).
3. **The text lands once, in the target** (`TextLandsOnceInTarget`,
   `NothingLost`), even when you are elsewhere by then: the fork focuses the
   target, inserts, and gives focus back to where you were (`FocusComesBack`).
   A target that closed gets nothing: the text is copied and the pill says
   "Window closed · copied" (`ClosedWindowKeepsText`).
4. **Never twice in the target** (`NoDoubleWordsInTarget`). Chromium (T3
   Code, Brave, every Electron app) keeps a preedit as typed text when it loses
   focus. Those words are removed before the final text goes in, and only in
   the field they were left in. When that field comes back the fork shows an
   invisible probe (one zero-width space) as its preedit: Chromium reports its
   text only when its composition changes. The answer removes exactly the
   words it kept (and the probe too, if focus left again before it answered),
   by their bytes, and only when the text before the cursor is exactly "what
   it had before" + "those words" (a no-break space counts as a space). Text
   you typed next to them is never touched. No text is delivered into the
   field, committed, typed or pasted, until it has answered
   (`TextReady` waits; in the fork, at most 400 ms).
5. **A cancelled take leaves nothing** (`CancelLeavesNothing`,
   `NoLeftoverLiveWords`): words a field kept are removed when you come back to
   that window (the binding waits up to two minutes for it).
6. Private fields keep today's rule: no live words, never inserted.
7. **Every take says how it ended, once** (`EndedStays`). The fork writes one
   `take_outcome` line to `takes/<id>/timing.jsonl` on the step into "ended",
   whichever way: delivered, committed by Shuush's input method, recovered,
   copied because the window closed, failed, cancelled, empty. Counts only,
   never words; a private take's line is `{"outcome":"private"}` and nothing
   else. One writer in the daemon (`finish_take_outcome`, reached from every
   `outcome.json`), the queue for takes it cancels or refuses, and a take that
   reaches idle without either is written as `"unknown"` (a path to find).
   Added 2026-12-03; TLC not re-run since (no Java on the machine): the
   property holds by inspection, as no action leaves "ended".
8. **The last take's text is context for the next one's cleanup only in the
   same window** (address and class), with the same privacy verdict from
   Shuush, within 60 s. Switching apps, or a take without a known window,
   carries nothing over; a private field's take is never context.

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
  s9: Back: words in the pill until the field says what it kept
  s10: Ended: old words removed when you come back
  s11: Window closed: copied
  s12: Visiting the window
  s13: Text in, focus going back
  s14: Visit interrupted
  s15: Focus kept moving: kept for Bring it back
  [*] --> s0
  s0 --> s1: you start a take
  s0 --> s2: you start a take
  s0 --> s3: you start a take
  s2 --> s4: the window closes or you switch away (Alt+Tab, Satty, launcher)
  s2 --> s5: you switch away (Alt+Tab, Satty, launcher)
  s3 --> s4: the window closes or you switch away (Alt+Tab, Satty, launcher)
  s1 --> s6: you press Esc twice
  s2 --> s6: you press Esc twice
  s4 --> s9: you come back
  s5 --> s4: the window closes
  s5 --> s9: you come back
  s4 --> s3: you come back
  s3 --> s6: you press Esc twice
  s1 --> s8: the text is ready
  s2 --> s7: the text is ready
  s3 --> s7: the text is ready
  s4 --> s6: you press Esc twice
  s9 --> s2: the field says what it kept (a frame or two)
  s9 --> s4: the window closes or you switch away (Alt+Tab, Satty, launcher)
  s9 --> s5: you switch away (Alt+Tab, Satty, launcher)
  s5 --> s10: you press Esc twice
  s4 --> s11: the text is ready
  s4 --> s12: the text is ready
  s5 --> s12: the text is ready
  s10 --> s6: you come back later or the window closes or the field says what it kept (a frame or two)
  s9 --> s6: you press Esc twice
  s9 --> s10: you press Esc twice
  s12 --> s13: the field takes it
  s12 --> s14: the window closes or you switch during the visit
  s13 --> s7: focus goes back
  s14 --> s11: the window closed mid-visit or it gives up
  s14 --> s12: it tries once more
  s14 --> s15: it gives up
  s14 --> s10: it gives up
  s10 --> s15: the window closes or you come back later
```

The chart hides one Esc (it only arms "Esc again to cancel", nothing moves) and
steps that stay in one box.

Three corrections to the first proposal, two found by the model, one by a
real take:

- *"Withdraw the preedit before the new window can receive anything"* is not
  possible for Chromium: the field keeps the words on blur, before any input
  method hears of it. The rule became: never show them anywhere else, and
  remove what a field kept, in that field only (rule 4).
- *"Ask the field with an empty commit"* (2026-12-02 19:33, T3 Code): a
  screenshot mid-take blurred the composer twice; T3's Chromium never answered
  the empty commit, so the binding waited with nothing shown, `take_live.json`
  still said `"field"` (the pill hid the words too), and the paste landed
  after the kept "…" tail. Chromium answers a change of composition, so the
  fork now asks with the invisible probe, and the model has the step between
  coming back and the field's answer ("Back: words in the pill until the
  field says what it kept"). Without `TextReady` waiting for that answer TLC
  finds exactly the 19:33 path (start, switch away, come back, stop, text
  ready) breaking `NoDoubleWordsInTarget` and `NoLeftoverLiveWords`.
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
| how the take ended, in counts (never its words): `outcome`, `driver` (ime, paste, type, clipboard, clipboard_fallback, file, recovered, failed), `target` (same, other, closed, unknown: the window that had the focus at the last check before the text went in), `visited`, `fell_back`; `counts`: live chars at the stop, final-pass chars, delivered chars, `acknowledged_chars` (what the field reports it shows of the commit, when it reports its text), audio and speech (VAD) seconds, focus changes, kept words removed; `stages_ms`: stop to transcript, capture stop, final-pass wait / decode / retry, handoff, background pieces, tail seconds | the fork's daemon, once per take (rule 7) | `takes/<id>/timing.jsonl`, one `take_outcome` line (Shuush appends its stage events to the same file) | whoever checks "the result has half my words" or "where did 4 s go" |
| the last takes' audio | the fork's daemon, by the `last_take.wav` rule (`take_audio_may_be_kept`: never a private or unknown field) | `voxtype/recent_takes/<take>.wav`: 5 takes, 30 min, folder 0700, files 0600 | offline re-transcription |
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
  shows only the invisible probe until the field answers (the words are in
  the pill meanwhile), then removes the kept words and shows the preedit
  again, in one commit. An empty commit does not make T3 Code's Chromium
  answer (it did in the sandbox's Chromium): the 19:33 take.
- *Focus leaves again before the field answered the probe.* The field may
  keep the old words and the probe after them; both are removed on the next
  return, the same way.
- *The field never answers.* The words stay in the pill; at delivery the fork
  waits 400 ms, logs it, and delivers anyway (named risk: then the kept words
  stay, as before this fix).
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
typed), a field that came back saying what it kept (400 ms, then the text is
delivered anyway), a shell panel letting go of the keyboard (5 s, then the
take is kept).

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
