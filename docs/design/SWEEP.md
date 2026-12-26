# Idle projects (sweep in the island)

Old projects that hold disk space, as the `sweep` tool counts them
(<https://github.com/KitsuneKode/sweep>). Ported from the `feat/sweep-capsule`
branch (2026-11-17) onto the kuwai shell on 2026-11-22. Its notes moved here
from the code (ADR-010).

## Pieces

| Piece | Job |
|---|---|
| `bin/kuwai-sweep` | prints the last answer at once; when it is older than 6 h (30 min when the panel opens) it refreshes in the background at idle CPU and I/O priority, under a lock, written atomically to the cache. `--open [DIR]` opens sweep's own review in your terminal. `--clean DIR --seen-at MS` checks a fresh Sweep plan for an idle project, applies it in trash mode and reports what moved. MS is the snapshot time in Unix milliseconds. |
| `shell/services/Sweep.qml` | reads only the cache (a few ms), never waits on a scan, and notices a finished refresh by watching the cache. Without sweep installed, `alive` is false and nothing shows. |
| `shell/services/sweepModel.js` | the pure part, tested in `tests/shell/sweep-model.test.mjs`: sizes ("16G"), the bar's parts (kinds under 4 % fold into "other"), a worktree's repo name, the headline, the panel's words for each state. |
| `shell/modules/island/SweepPanel.qml` | the panel (Cleanup → Projects; the mark opens it there): one bar of what the idle projects hold, by kind (node_modules, target, .next…), then the old projects holding the most, with **Hold to clean** on eligible rows. Disk space as a whole is Cleanup's, not this panel's. |
| `SysMarks` | the broom mark in the system capsule, with the size. |

## Decisions

- **Nothing is deleted from the island.** An idle project's row has a hold
  (`Hold to clean`, or hold ⌫ on the chosen row): it runs `kuwai-sweep --clean`
  through `kuwai-job` (it outlives the shell), which has sweep move the
  project's build folders into a `.sweep-trash-<ts>/` folder inside it. Nothing
  is removed; emptying that folder is sweep's, in its own review. A tap never
  cleans: the panel schema refuses a hold intent anywhere but a row's `holdId`.
  While it runs the panel is busy; when it ends, a receipt says what moved (or
  why nothing did, with **Open in Sweep**). **Open in Sweep** stays as the
  quiet panel action and a row's click.
- **The mark steps back once you've looked.** Looking stores the size you saw;
  the mark returns only when the number grows 5 GB past it, not at every step.
- **Worth a mark:** at least `Settings.sweepMinGB` (10 GB by default).
- **Reclaimable counts only safe and caution items.** Dangerous and blocked
  ones show as "protected", never as space you can have.
- **Unknown is not idle.** A project whose last activity sweep could not read
  is not called idle.
- **A failed refresh keeps the last good answer** and notes `error` and
  `failedAt` beside it; the next try waits 30 min. The panel says why a count
  failed instead of "Counting…" forever.
- **The cache holds project names and paths** (0600, on this machine only).

## Keys (the panel)

↑ ↓ a project · ← → a part of the bar · Enter sweep's review of the chosen
project, or of the folder · hold ⌫ clean the chosen project · Esc closes. Keys move at once, with no glide: they
repeat too often to animate.

## Eligibility and recovery

The total across projects is a review estimate. The action is narrower. It
requires a matching project root, a recent complete result, no concurrent
scan or review, and an idle row. The helper rejects busy projects, linked
worktrees, reference trees and detected local Git changes. Sweep selects
only safe artifacts and checks 30 days of inactivity on its fresh scan.
Each row uses a project path identifier. Reordering or replacing rows cancels
the active hold. The service resolves the original identifier again and never
substitutes a list position or the entire projects folder.

A count is usable for less than an hour. The helper runs
`sweep plan DIR --idle 30d --select safe --json` and requires a complete
plan, the same project, real directory identities and a safe, idle selection.
It checks for open files, modified repositories, attached worktrees and
protected data again before applying the exact private plan with
`sweep apply --plan FILE --trash --yes --json`. Older Sweep versions that
cannot produce a verifiable plan leave the project untouched. The checks
reduce races but cannot prevent another process from changing a file while
Sweep runs.

Project trash stays on the same disk. For completed moves with reported
destinations, Recovery stores a private receipt with the original path and
file identity. The restore checks that identity and the configured project
root and refuses to replace an existing destination. If the process was
interrupted, inspect the project's .sweep-trash-* directories before
rebuilding or emptying anything.
