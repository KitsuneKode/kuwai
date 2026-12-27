# "An agent needs you": the statechart

Written 2026-12-05 from the code. Three sources say what an agent is doing;
`shell/services/agents.mjs` folds them into one session per agent and the
island shows the sum. Line numbers are this branch's.

- **Kitty panes**: kittymux's `~/.local/state/kittymux/agents.json` (one row
  per pane, `published_at` heartbeat) and its inbox snapshot (events,
  `needs-you` severity), read by `shell/services/Kittymux.qml`.
- **Hooks**: `bin/kuwai-agent-hook` (any agent connected with `kuwai agents
  connect NAME`, `lib/kuwai_agent_hooks.py`; one file per
  session under `~/.local/state/kuwai/desktop-agents/`, the index
  `desktop-agents.json`), read by `shell/services/Agents.qml`.
- **T3 runs**: `bin/kuwai-t3` reading T3 Code's database, run by
  `shell/services/T3Code.qml` when the database's log changes.

Which agent a name means (a T3 driver, a command, a label) and its colour, icon,
folders and version layout come from one list,
`shell/config/agentRegistryData.mjs`, read by the shell, the node helpers and
Python (`lib/kuwai_agent_registry.py`). An agent or account turned off in
Settings (`agentsHidden`) is left out by `shell/services/AgentPrefs.qml`. One
exception: a session in **Needs** always shows and alerts, because only the
owner can unblock it. An off agent's work still keeps the machine awake.

## What each agent tells kuwai

Three places, one notice. A pane kittymux lists is announced by kittymux, a
thread by T3 Code, and only a session its hook alone reports by kuwai
(`oursToSay`). With the capsule beside the island on, asks and finishes show
there and only a failure is also said in the island. Nothing is said for the
window you are in.

In kitty every agent's state comes from kittymux reading the pane; in T3 Code
from T3's own records, whatever the agent. In any other terminal or app it
comes from the agent's own hook once connected:

| Agent | Finished | Needs you | Failed | Not told, and why |
|---|---|---|---|---|
| Codex | yes | yes | no | Codex has no event for a turn that fails. Codex runs a new hook only after you trust it: open Codex and enter /hooks. |
| Claude Code | yes | yes | yes |  |
| Grok Build | yes | yes | yes |  |
| Cursor | yes | no | yes | Cursor has no event for a question or an approval. |
| OpenCode | yes | yes | yes |  |
| Antigravity | yes | no | yes | Antigravity has no event for a question or an approval. |
| Pi | yes | no | yes | Pi doesn't ask before it acts, so there is nothing to report. |
| Muse Code | with `kuwai agents run` | no | with `kuwai agents run` | No documented hook was found for Muse Code. |
| Kiro | yes | yes | no | Kiro has no event for a turn that fails. Its command line needs version 3.4 or newer. |
| Devin | yes | yes | no | Devin has no event for a turn that fails. |
| fx | with `kuwai agents run` | no | with `kuwai agents run` | fx documents no hook for what it is doing. |
| Factory Droid | yes | yes | no | Factory Droid has no event for a turn that fails. |
| Gemini | yes | yes | no | Gemini has no event for a turn that fails. |
| GitHub Copilot | yes | yes | yes |  |
| Amp | yes | no | yes | Amp's plugins aren't told about a question or an approval. |
| Goose | with `kuwai agents run` | no | with `kuwai agents run` | No documented hook was found for Goose. |
| Kimi | yes | yes | yes |  |
| Qwen Code | yes | yes | yes |  |
| Mistral Vibe | with `kuwai agents run` | no | with `kuwai agents run` | No documented hook was found for Vibe. |
| Junie | with `kuwai agents run` | no | with `kuwai agents run` | No documented hook was found for Junie. |
| Kilo Code | with `kuwai agents run` | no | with `kuwai agents run` | No documented hook was found for Kilo. |
| Auggie | yes | no | yes | Auggie's notices don't say when it is waiting for you. |
| Aider | with `kuwai agents run` | no | with `kuwai agents run` | Aider can only run a command when it waits for you, and that command isn't told which session. |
| Crush | with `kuwai agents run` | no | with `kuwai agents run` | No documented hook was found for Crush. |

### Which ones the island can answer

Off for every agent until the owner turns it on (`kuwai agents connect NAME
--answer`). Only an event the maker documents as running when the agent is about
to ask is used. The time limit kuwai writes is 60 s, longer than its own 45 s wait.

| Agent | Answered with | While the island asks, its terminal |
|---|---|---|
| Claude Code, Codex, Qwen Code, Kiro, Devin | the reply of its `PermissionRequest` hook | waits |
| OpenCode | `ctx.permission.reply`, `once` or `reject` | asks too |

| Agent | Why not |
|---|---|
| GitHub Copilot | Its hook runs before its own rules, so a yes would skip them. |
| Gemini, Factory Droid | Their documentation says a hook can't answer. |
| Grok Build, Kimi, Auggie | A hook can say no, never yes. |
| Cursor, Antigravity, Amp | No event for their own question. |
| Pi | It doesn't ask. |
| Muse Code, fx, Goose, Mistral Vibe, Junie, Kilo Code, Aider, Crush | No documented hook. |

"Limit reached" is told apart from "Failed" when the agent names a rate limit,
a quota or billing. "Limit nearly reached" never comes from a hook: it comes
from the usage windows in `bin/kuwai-usage` (T3 Code's providers, Devin, Kiro,
kittymux), so an agent none of these measures has no early warning.

A click goes to the pane, the thread or the window whose process started the
agent. Two windows of one terminal process, tmux, and an agent on another
machine can't be told apart: the click opens the Agents panel instead.

Tried with the real program, offline: OpenCode 2.6.6 (finished, failed). The
others are checked against the fields their documentation names
(`tests/agent/test_agent_hooks.py`), not against a paid turn.

## Finished and Where we stand

Needs you comes first, then Finished and Working. Press G or choose By
project to see those groups inside each project. More than two working rows
fold together. Sharing and locking hide the list.

A T3 parent shows one line about its direct helpers. Click the row or press
Right to see each helper’s name, state and last confirmed change. Left folds
the row or goes back to the parent. Enter toggles a parent with helpers.
For a question or an ordinary row, Enter opens the source. O opens a T3
thread even when Enter would expand the row.

The notch counts each pending request once, including two from one helper.
A helper’s question shows its project and direct parent when known. Open
uses the existing thread link for the nearest verified top-level thread.
If the chain is broken, Open brings T3 Code forward. Review delegated
requests there. Opening keeps the request pending.

The reader matches a subagent item in the current run with the child
thread’s own parent link. It counts the child once and stops at side chats,
forks, missing links and cycles. Remote tasks and native hooks without a
confirmed child identity add no count. A named wait needs a single active
wait with a matching thread, environment and run when specified, and no
other active work. Elapsed time alone only gives the age of the update.
When both the helper and its latest run report a final failure, the parent
appears once in Finished.
A newer queued or running attempt keeps the failure out of the notch.
A failed read leaves the previous snapshot and time available as stale
data and removes those rows from the live list.

A result stops counting as new when the list has displayed its full heading
outside the scroll fades, or when you clear it. A preview does not count.
The previous read timestamp still applies to results from before the upgrade.
The last 512 seen run keys are kept separately from the last 512 cleared keys.
More than five finished rows fold after the first four. The fold shows how
many hidden results are new. Delete, Backspace or Done clears one result.
**Clear** shows the group size. It and Ctrl+Shift+Backspace clear the whole
group, including folded results. Ctrl+Z or Undo restores that batch during this session while
the source still lists it. Visiting the thread in T3 or sending another
message also clears the old result.

The existing T3 watch reads the latest visible run in each thread. It matches
the final answer, ready checkpoint and last recognized test command to the
run. Missing evidence stays blank. A test result describes that command alone.
The reader checks up to 32 recent command and reply records per run and
skips payloads over 128 KiB. Replying stays in the original thread.

## Chart: one agent

```mermaid
stateDiagram-v2
    [*] --> Working: a prompt, a tool, a run starts
    Working --> Needs: permission or question (hook), a needs-you event (kitty), waiting (T3)
    Needs --> Working: answered (the agent goes on)
    Working --> Done: Stop / run completed
    Working --> Error: failed
    Working --> Limited: usage limit
    Limited --> Idle: reset time passes (kitty)
    Working --> Idle: hook quiet 10 min (ready, hidden)
    Done --> Gone: dismissed, opened in T3, TTL (15 min hook), 3 days (T3)
    Needs --> Gone: hook TTL 30 min (finding 6), process gone
    Working --> Gone: process gone, kitty row stale 30 s
    Gone --> Working: kitty row revived, a new event
    Error --> Gone: dismissed
    Done --> [*]
```

## Chart: one question the island may answer

The hook waits inside `lib/kuwai_agent_ask.py`; `shell/services/agentAnswers.mjs`
decides. Every way out except the two answers prints nothing.

```mermaid
stateDiagram-v2
    [*] --> Asked: PermissionRequest, answering is on
    Asked --> NoDecision: own window in front, window unknown, agent off, kirX has it, no word in 2 s
    Asked --> Held: hold
    Held --> Sent: Allow or Deny, same number, same words
    Held --> NoDecision: 45 s, you go to its window, lock, shell gone, hook or agent gone
    Sent --> Answered: the hook printed it and said so
    Sent --> NoDecision: no word in 2 s, "Couldn't reach it"
    NoDecision --> [*]: the agent asks in its terminal
    Answered --> [*]
```

## Chart: the island

```mermaid
stateDiagram-v2
    [*] --> Quiet
    Quiet --> CapsuleWorking: a session works
    CapsuleWorking --> CapsuleNeeds: a session needs you / bloom
    CapsuleNeeds --> CapsuleNeeds: a new ask (a key not asking before) / bloom
    CapsuleNeeds --> CapsuleNeeds: 90 s, not locked, saver off, screens on / bloom
    CapsuleNeeds --> CapsuleWorking: every ask answered
    CapsuleWorking --> CapsuleDone: a run finishes
    CapsuleDone --> Quiet: last unread result cleared
    CapsuleWorking --> Quiet: nothing left
    CapsuleNeeds --> Hidden: you hide the capsule
    Hidden --> CapsuleNeeds: the set of sessions or states changes
    state Away {
        [*] --> Locked
        Locked --> Recap: unlock after 2 min or more
    }
    CapsuleNeeds --> Away: lock (reminders stop; T3 reads slow to one a minute)
    Away --> CapsuleNeeds: unlock / one T3 read
```

## Transitions

| From | Event | Guard | Action | To | Code |
|---|---|---|---|---|---|
| — | hook `PreToolUse`, `UserPromptSubmit`… | not under T3 or another host | session file written, index rebuilt | Working | `bin/kuwai-agent-hook:37-79`, `:340-350`, `:405-438` |
| any | hook `PermissionRequest` | — | `ask = approval`, question from the payload | Needs | `bin/kuwai-agent-hook:37-79`, `:405-411` |
| Working | hook `Notification` | a prompt or question by its type; without a type, was working or goal | `ask` by type | Needs | `bin/kuwai-agent-hook:37-79` |
| busy | hook `Stop` | was busy | `ttl = 900` | Done | `bin/kuwai-agent-hook:26`, `:415` |
| any | hook `SessionEnd`, `clear` | a finish or failure under 10 s old stays | file removed | Gone | `bin/kuwai-agent-hook:37-79` |
| Working | `list` every 20 s | quiet over 600 s | reads as ready (hidden) | Idle | `bin/kuwai-agent-hook:251-252`, `shell/services/Agents.qml:57-61` |
| any not ended | `list` | the owner process's start time differs | file removed | Gone | `bin/kuwai-agent-hook:212-216`, `:247-250` |
| any | `list` | older than its ttl (1800 s, 900 s ended) | file removed | Gone | `bin/kuwai-agent-hook:236-245` |
| any desktop | `Agents.now` ticks | older than `min(ttl, 1800)` | filtered out | Gone (island) | `shell/services/Agents.qml:63` |
| kitty row | `agents.json` changes | `published_at` fresh | `fromFeed` | the row's state | `shell/services/Kittymux.qml:258-291` |
| kitty row | `now` tick | `published_at` older than 30 s | dropped | Gone | `shell/services/kittyFeed.mjs:34-37` |
| Gone (stale) | file reload | row revived | `now` bumped | back | `shell/services/kittyFeed.mjs:40-47` |
| kitty row | inbox has an unread `needs-you` event for its pid and window | not error or limited | `state = waiting`, `needs` | Needs | `shell/services/Agents.qml:65-78` |
| Needs (kitty) | event acked (focus, jump, swipe, Mark read) | — | `answered(id)` | the row's state | `shell/services/Kittymux.qml:58-65` |
| Needs (kitty) | Allow / Deny from the island | `canAnswer` | answer file or `kittymux answer`; the event is **not** acked | (finding 5) | `shell/services/Kittymux.qml:412-440` |
| T3 | database log, `server-runtime.json`, a window closing | not away, not settling | `kuwai-t3`, again every 5 s until two answers agree | per `stateOf` | `shell/services/T3Code.qml:63-99`, `shell/services/t3.mjs:52-69` |
| T3 | lock or screens off | — | log still watched, 60 s between reads | Slow | `shell/services/T3Code.qml` |
| Slow | every 60 s | a run was running | `kuwai-t3` | fresh | `shell/services/T3Code.qml` |
| Slow | unlock or screens on | — | one read | fresh | `shell/services/T3Code.qml:91` |
| per source | any change | same `identity()` | the most urgent state wins | session | `shell/services/agents.mjs:121-128`, `:149-189` |
| CapsuleDone | A frame shows the row heading | List visible, outside fades | Record the seen run key | Update count | `shell/services/Agents.qml` |
| CapsuleDone | Done or Undo | Same run | Save or remove the run key | Update count | `shell/services/finished.mjs` |
| capsule | ask list changes | a key not in the last ask list | `celebrate()`, unhide | bloom | `shell/modules/island/IslandSplit.qml:114-131` (fixed here) |
| CapsuleNeeds | 90 s | live, not locked, saver off, screens on | `celebrate()` | bloom | `shell/modules/island/IslandSplit.qml:164-173` |
| any | `Agents.now` | something limited, waiting, or a desktop entry | `now = Date.now()` every 60 s, and when it starts | — | `shell/services/Agents.qml:13-19` (fixed here) |
| (split off) | kittymux popup → `kittyNote` | not answered, not on screen | moment, sticky 600 s when needs | moment | `shell/services/Notifs.qml:284-291`, `shell/services/Moments.qml:697-737` |
| (split off) | T3 notification → `agentNote` | critical, or split off | moment | moment | `shell/services/Moments.qml:751-773` |
| Locked | unlock | away 2 min or more, recap on, DND off | "N need you…" | Recap | `shell/modules/lock/Lock.qml:56`, `shell/services/Moments.qml:390-429` |
| any | work running on AC | `idleScreensWhileWork` | the screens stay on (and sleep waits in Keep awake: work) | — | `shell/services/Caffeine.qml:58-68`, `shell/services/Idle.qml:195` |

## Edge states

- **Two agents at once.** One waiting and one working: the WANTS headline,
  count 1. Two waiting: "Approval 2", or "Needs you 2" when the kinds differ
  (`agents.mjs:348-357`). Two panes of one provider: one avatar, count 2.
- **The same question twice.** While one is open, a second with the same session,
  tool and words gets no decision at once: one card. kirX's hook in the same kitty
  pane and an agent under T3 Code never reach kuwai's.
- **Stale files.** Hook entries carry the owner's pid and start time and are
  pruned by `list` (only while one works or waits); kitty rows older than
  30 s are dropped; T3 checks its server's pid. A half-written file never
  replaces the last good value (every reader catches the parse error).
- **The shell restarted.** Moments are in memory: a "needs you" moment isn't
  announced again (the capsule blooms again: the first ask list is new). The
  last 512 Done keys survive in an atomically replaced private file.
  No titles, replies or filenames go into it.
- **The same agent from two sources.** A hook with `KITTY_PID` and
  `KITTY_WINDOW_ID` folds into its pane; a hook under T3 exits early.
- **Sleep and resume.** Kitty rows go stale and come back; T3 and the hook
  poll pause while away.
- **The lock while an agent waits.** Reminders stop; the recap says it on
  the way back.

## Findings

1. **Locking while a T3 run ran kept the screens on until unlock.** Fixed.
   `T3Code` stops reading while locked (`T3Code.qml:60`, `:69`), so
   `running` stays what it was; `Caffeine.workNow` counts it
   (`Caffeine.qml:63`), `Idle.screensHeld` holds the locked screens-off
   (`idleScreensWhileWork`, on by default). A run that ended at 1 a.m. kept
   the screens lit till morning. Now T3 is read once a minute while away,
   only while a run was running. Test: `tests/shell/agent-states.test.mjs`.
2. **Opening Agents cleared all results.** Fixed. The count falls as rows appear.
   Folded rows keep their own keys until shown or explicitly cleared.
   Tests live in `tests/shell/finished.test.mjs`.
3. **A second ask after the first was answered didn't bloom the capsule.**
   Fixed. `lastAskList` is kept for the fade-out, and "grew" compared
   lengths against it, so ask A → answered → ask B (1 > 1) was silent, and
   with split on, that bloom is the only cue (moments and the rim give the
   agents to the capsule). Now a new ask is one whose session key wasn't
   asking before. Test: `tests/shell/island-carousel.test.mjs` "every new ask
   blooms the capsule…".
4. **"Needs you · just now" for an agent that had waited 25 minutes.**
   Fixed. `Agents.now` ticked only while something was limited or a desktop
   hook was listed; a kitty or T3 wait read a stale clock. It now ticks while
   something waits, and starts from the right time.
5. **An answer from the island leaves the pane's needs-you event unread.**
   Not fixed (needs kittymux's rule). `Kittymux.answer()` writes the answer
   and never acks; `Agents.panes` keeps a pane `waiting` while its event is
   unread (`Agents.qml:67-72`). Whether kittymux acks it itself when the
   prompt clears decides whether this shows; if it doesn't, the capsule
   keeps saying "Needs you" and re-blooming every 90 s until you focus the
   pane. Fix: ack that pane's needs-you event when the answer lands.
6. **A desktop agent waiting over 30 minutes disappears.** Owner decision.
   `waiting` has the 30-min active TTL (`bin/kuwai-agent-hook:24`,
   `:239-245`, `Agents.qml:63`): Devin asks for approval, you're away 31 min,
   the island and the recap say nothing though it still waits. The TTL is
   the safety net for a hook event that never came; keeping a waiting entry
   while its owner process lives would hold a stale ask as long as Cursor
   runs.
7. **A T3 needs-you or limit moment can be dropped on arrival** (split off
   only). `t3Answered` (`Moments.qml:90-105`) judges from T3 state that is
   read 5 s at a time while settling, so a notification that beats the read
   is treated as answered; a limit (`status failed`) always is.
8. **The moments queue loses a sticky ask** (split off only).
   `Moments.qml:70-77` filters the queue by kind, so a second kitty ask
   replaces the first queued one; the queue holds three.
9. **The hook poll ignores `woke` and `goal`.** `Agents.qml:59` polls only
   for working, waiting or `needs` (which no desktop entry has): a `goal`
   entry whose process died keeps Keep-awake's work reason for up to 30 min.
10. **Clock changes.** Done uses T3 run IDs. The upstream visit comparison
    and three-day window still depend on timestamps.
11. **The away recap may miss T3 news.** Speculative: the recap reads 520 ms
    after unlock while T3's first read is still running (`Lock.qml:56`,
    `T3Code.qml:91`).
12. **Hooks without a session id share a file** (`sha(agent:project)`,
    `bin/kuwai-agent-hook:362-371`): two sessions in one folder overwrite
    each other's state.
13. **An older kittymux counts one agent twice**: its rows have no pid or
    window, so a hook naming that pane makes a second session.
14. **The 20 s `list` rewrites the index each time**, so the island
    recomputes its sessions every 20 s while anything works (cost, not
    behaviour).
