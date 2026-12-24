# Approvals: asking, and what happens after

Every surface where something waits on you to say yes or no. One state model,
one colour language, one gesture for danger, the fewest words. Logic:
`shell/services/approvals.mjs` (`tests/shell/approvals.test.mjs`). Pieces:
`components/ui/AskChip`, `components/ui/HoldPill`, `components/ui/AskAnswer`.
Mocks: `docs/design/approvals/mocks.html` (rendered to `mocks.png` with headless
Chrome before building); the rehearsal's frames before and after:
`docs/design/approvals/before-after.png`.

## Where approvals live

| Surface | Asks | Answers with |
|---|---|---|
| Agents panel row (the agent's own hook, kittymux hook, kittymux typed prompt, T3 Code request) | the tool and its command or file | `AskAnswer`: Deny · Allow (or Hold to allow) |
| The agents capsule's hover menu (split island) | a row "Needs you", its command under it | the row opens the Agents panel at that ask |
| The island's agent moment | "Claude · rice  Needs you  +2" | tap goes there, pull down opens the panel |
| The password prompt's island side (`Island.authPending`) | a lock in the needs-you colour | click brings the prompt to this screen |
| Notification actions | an app's own buttons | `ActionPill` in the button's tone |
| `ConfirmationDialog` (forget a network or device) | "Forget X?" | Cancel (default) · Forget (danger) |

## Before (inventory, 1 Dec 2026)

- **Agents panel:** the question as a full sentence ("Allow Bash: bun test
  tests/shell in ~/Projects/rice?"), then two raised buttons, Deny and Allow
  (accent fill) under it. The words on the button changed to "Denied" /
  "Allowed" and the row stayed dim at 60 %. A refusal printed kittymux's
  stderr, "kittymux didn't answer (exit 3)", or "T3's token for kuwai can't
  answer yet (it needs orchestration:operate)". No danger gesture: `rm -rf`
  was one click, the same as `ls`. No expiry: the hook gives up after 45 s,
  the row kept its buttons. No keys: Enter goes to the pane, nothing answers.
- **Hover menu:** a row says "Needs you · 2m", nothing of what it asks.
- **Moment:** "Needs you" in orange; fine.
- **Password:** the lock in the accent colour, breathing forever.
- **Notification actions:** hand-drawn 28 px pills with literal sizes; a
  critical one's first action alpha-red with white ink; no Allow/Deny tone.
- **ConfirmationDialog:** Qt Controls' stock dialog (not glass, not Label,
  OK/Cancel styling of the platform), the title "Forget saved configuration?"
  and a sentence of plumbing under it.

## Research

- Apple HIG, Alerts and Buttons: a one- or two-word verb on each button
  ("Erase", "Delete"); the default on the trailing side; never make Cancel
  default and never give a destructive button the Return key; Escape cancels;
  use an alert only for what can't be undone. Live Activities: compact shows
  only the most important thing; animations under two seconds; end the
  moment the task ends.
- krea's agent permissions toggle (designeer.xyz): three marks, ✓ allow, ✋
  ask, ⊘ deny; only the chosen one says its word. The marks carry the
  meaning; the word is said once.
- keshav's "delete your account can be hot" (designeer.xyz): the dangerous
  button fills while held, a stray click does nothing.
- kuwai already holds: the login screen's power buttons and Power's Restart
  fill over `Theme.holdMs` (linear, the deliberate part) and drain over
  `enterMs` ease-out when let go. The same timing here.
- vibrant.design's feed is a gallery of marketing pages; nothing on approvals.

## One state model

```
asking ──Allow──▶ busy ──▶ approved   ✓ Allowed   green
   │                   └─▶ failed     ⚠ short why  orange, Open beside it
   ├──Deny───▶ busy ──▶ denied     ⊘ Denied    red mark, secondary words
   └──time───────────▶ expired    ◷ Expired   tertiary, Open beside it
```

`approvals.stateOf({answer, until, now})` is the only place this is decided;
both answer paths (kittymux `allow`/`deny`, T3 `accept`/`decline`) read the
same. An answer outranks the clock.

## Colour (Theme tokens only)

- **Needs you = orange** (`Theme.orange`): the agent's mark corner, the row's
  hairline (`Qt.alpha(Theme.orange, Theme.askEdge)`), a faint wash
  (`Theme.askWash`), the capsule, the moment, the password lock.
- **Allow = the primary fill** (`Theme.blueFill` / `accentFill`, white ink),
  one per row, on the trailing side. **Deny = secondary** (`wash(2)` plate):
  saying no to an agent destroys nothing, so it isn't red.
- **Hold to allow** (danger) is a secondary plate that fills with
  `Theme.redFill` while held: the danger shows only as you commit.
- **After:** approved green check, denied red prohibit mark with secondary
  words, expired tertiary clock, failed orange warning. The mark carries the
  colour; the words stay readable ink. Never a full-colour band.

## One gesture for danger

`approvals.risky()`: commands that delete, force, escalate or reach a disk
(`rm -r/-f`, `sudo`, `git push --force`, `git reset --hard`, `dd of=`,
`mkfs`, `chmod -R`, `curl … | sh`, `DROP TABLE`, `kill`, `systemctl stop`,
`… publish`), and edits to keys, shell startup files and system folders.
Those are **Hold to allow** (`HoldPill`, `Theme.holdMs` linear fill, drains
over `enterMs` ease-out). Everything else is one click. A screen reader's
press is one deliberate act and allows at once.

## Words

- The chip says what: a mark for the kind (terminal, pencil, file, globe)
  and the command or file in the code face, one to three lines, the whole of
  it in a tip. The tool's name ("Bash:", "Run:", "Allow …?") is dropped: the
  mark says it.
- Buttons: **Deny**, **Allow**, **Hold to allow**. After: **Allowed**,
  **Denied**, **Expired**, and a failure in under five words
  (`approvals.failure`: "Already answered", "It changed · open it", "Answer it
  in T3 Code"). Never a helper's name, an exit status, a scope or a path.
- A T3 request too long to read whole (≥ 2000 characters) offers Deny and
  **Open**, never Allow (never approve what you couldn't read).

## Keyboard

- Plain **Enter** never answers: on a row it goes there (as before).
- **Ctrl+Enter** allows the chosen row when it is safe; on a risky one it is
  a hold (keep it down for `holdMs`, let go early and nothing happens).
- **Ctrl+Backspace** denies the chosen row.
- **Esc** leaves it: the panel goes back, the ask keeps waiting (the hook's
  own clock runs out to the agent's own prompt). Esc never allows.
- Tab reaches Deny then Allow, each with its `FocusRing`; nothing traps focus.
- `ConfirmationDialog`: Cancel has focus, so Enter is safe; Esc cancels;
  a held Enter can't reach Forget.

## Motion

- The answer row and the outcome share one footprint: buttons cross-fade to
  the outcome over `colorMs`, its mark rising from 0.9 on `enterMs` ease-out
  (none with reduced motion). No toast, no second entrance; the row goes
  with the ask as the list reflows (`reflowMs`).
- The hold fill is time, not decoration: linear while held, it stays with
  reduced motion.
- Nothing loops. The password lock gets one breath on arrival, not a loop.
- Nothing here sits on a high-frequency path: the expiry is one single-shot
  `Timer` at the earliest `until`, not a ticking countdown.

## Rehearsed

`tests/ui/scenes.json`, `approvals/*`: every state of the Agents panel
(asking, risky, busy, approved, denied, expired, failed, T3 request, T3 too
long to allow), the hover menu with an ask, the password lock, a
notification's Allow/Deny actions, at text 1×, 1.2×, 2× and in high
contrast. `ConfirmationDialog` is a popup over a window the rehearsal doesn't
stage; it is compiled (`bin/kuwai-ui-test --compile-components`), not pictured.
