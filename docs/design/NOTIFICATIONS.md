# How a notification lives

From arrival to history. The code follows this page; where they differ, one of
them is a bug. Where each kind goes is the table in [DESIGN.md](../DESIGN.md)
("Where a notification goes").

**One truth.** An item is in one place on screen at a time: the notch, a toast,
or the open list. Opening the list takes the toast and the peek away without
marking anything cleared. `seen` is set by you (put away, opened, or on show in
the list when it closes), never by a timer: what timed out stays unread.

**Arrival.** One lead: the new card drops in from its own height while the
others sink behind it on the same spring. It never takes keyboard focus. For
`Theme.toastGuardMs` it lets clicks through to what you were pressing; the
guard ends early once the pointer has rested. Same id, or a progress step:
the card changes in place, no entrance, no count.

**The stack.** Newest in front, three showing. One app has one card: a burst
takes it over (+N), so twenty messages are one card, not a wall. A question
that waits for you keeps its own card and is never taken over.

**Holding.** The pointer moving onto the stack, a drag, a reply being typed or
the keyboard holds every clock in it. A pointer that only rests there does
not. Nothing moves under a held stack: what arrives waits below as "N more".
Leaving gives every card at least `Theme.toastLingerMs`.

**Actions.** A question (agent, password, critical) shows its buttons at once
and never times out. Other cards show theirs when the stack is open. A swipe
is never a press.

**Going.** A swipe follows the pointer 1:1, flies on at the speed you let go
with, and can be caught until it is gone. The gap closes while it goes. Put
away means read and kept in history; Clear means gone, with Undo for
`Theme.undoMs`.

**What is open wins.** An open panel, the hover view, the notch menu or a
password prompt is never resized, covered or restyled. A notification goes to
the side; a warning, a card or a question for the island waits with its clock
stopped, and gets a full reading time after. Behind each other they take turns:
warning, message, card; a call, a sign-in or a question goes before a warning
that isn't critical. A device card older than 90 s is dropped; a failure
never is.

**Failures** are cards (`Moments.failed`): what happened, what still stands,
one way on. Never a helper's name, a status or a path.

| Where you are | What shows | Text |
|---|---|---|
| Desktop | the table in DESIGN.md | chats, mail and codes hide the body if you ask |
| True fullscreen | what `notifFullscreen` allows, in the notch; the rest wait | same |
| Do Not Disturb | critical only; toasts on screen go, still unread | same |
| Sharing the screen | as Do Not Disturb | bodies and codes hidden everywhere, even opened |
| Locked or away | the lock's own list; nothing replays when you are back | the lock's setting |

**The list** opens with its rows already there. A group opens in place: height,
rows and gap on one spring. Clearing closes the gap while the row leaves, and
the selection moves on at once. Keys follow DESIGN.md's contract.

**Reduced motion** collapses all of it to a fade in place.

## Two things moving on one event (audit, 2026-12-23)

| Surface | Lead | With it | Verdict |
|---|---|---|---|
| Toast arrives, leaves, burst | `NotifCard.qml:135` place | `:136` height, `:137` depth, one tier | fixed: three curves and a late gap |
| Toast swiped | `NotifCard.qml:197` pointer | the stack, `Popups.qml:31` | fixed: gap waited for the exit |
| Group opens, folds, clears | `CenterGroup.qml:49` | rows, gap | fixed: fade first, height after |
| Clear all | `NotificationsView.qml:219` | empty state | fixed: rows flashed back |
| Card from the island | `IslandBar.qml:745` the shape | `IslandBody.qml:200` content | fixed: mark, title, line and buttons entered again in steps |
| Layer chip (Super+S, notes) | `Capsules.qml:265` | the pills dim on it | fixed: 24 % overshoot, two clocks |
| Peek | `IslandBar.qml:607` | `IslandBody.qml:181` | fixed: a second pop inside |
| Panel to panel | `IslandBar.qml:745` | `IslandBody.qml:226` ghost, `:375` content | right |
| Calendar | the clock, `IslandBar.qml:548` | the shape | right: the clock is carried |
| Launcher | the shape | nothing | right: rows are there at once |
| HUD | `OsdWindow.qml:75` reveal | everything on it | right |
| Overview | `Overview.qml:180` | tiles | right |
| Agents list | `AgentsPanel.qml:398` | rows below | right: gap closes during the swipe |
| Lock to desktop | `LockView.qml:156` | `LockIsland.qml:97` padlock | right: rare, one clock |
| Live capsules | `SplitPill.qml:85,116` | | left to the carousel work |
