# What's running, and stopping it

One list, in two places: System › Activity (Apps, Ports) and the launcher's `!`
(`! zen`, `kill 3000`). It answers "what is slowing this down?", "what holds port
3000?" and "stop that", and never says something stopped when it did not.

## What we take, and why

| From | We take | Why |
|---|---|---|
| Activity Monitor (macOS) | Quit and Force Quit are two things, offered in that order | Quit lets an app save; force loses it |
| Mission Center | Apps and services in one place, child processes inside their app with summed numbers; stop a service as a service | A person knows the app, not its forty processes; a killed service just starts again |
| Resources | Says "unsaved work might be lost" before ending, and whether it worked after | The cost before, the truth after |
| btop | A gentle stop and a hard one are separate; the list can be held still to read it | A row that jumps gets the wrong thing stopped |
| Task Manager (Windows) | Apps and background processes apart, details elsewhere | The first look stays short |
| Raycast's Port Manager | Search by port; stop first, force second; a port has a name | "What is on 3000?" is the commonest question of all |

None of those pages describes the last step, so it is ours: after a stop we keep
looking, and say when something started the program again, and what.

Not taken: a choice of signals, priorities, a tree of every process, a graph a row.

## A row

- **Who**: the app's own icon and name. A server is its framework and project
  ("Next.js · shop"), taken out of the terminal or agent it runs in; a container
  its name; a service what it says it does.
- **Numbers**: processor use is a share of the whole computer. Memory is what
  stopping it would free: its private memory and its share of what it shares,
  plus what was swapped out (read every six seconds; the open row spells out
  both). A single process shows the same measure for itself.
- **Port**: orange and marked when the whole network can connect; plain when only
  this computer can. The open row says it in words, with Open and Copy.
- **Order**: "Using the most right now" (three at most), then Apps, Servers,
  Containers, Running in the background, and Part of the system, folded. A column
  makes one flat list; again turns it around; a third time groups it again.
  Nothing moves while a row is under the pointer, chosen or open.

## Stopping

| What it is | What Stop does |
|---|---|
| An app or server | Asks every process of it to end, pinned so a reused number is never hit |
| A service | Asks the service manager, so it stays off |
| A container | Asks what runs the containers |
| One process inside a row | Asks only that one |

Nothing stops on one tap or one key. The button says **Hold to stop**, or **Stop**
where a question follows.

1. **Asked first** when something would be lost: it has a window, agents work in
   it, it is the terminal you were just in, or it is a service. The question says
   what is lost, and Cancel has the keyboard.
2. **Refused** with a reason, and no button: the compositor, this desktop, the
   sound and key services, everything else the session needs, and what belongs to
   the administrator or another account.
3. "Stopping…" with how many parts are left. After four seconds: "Asked, but it
   hasn't stopped", and **Hold to force**.
4. The end is told in the row for a while: Stopped, Stopped by force, It had
   already stopped, Stopped except a part you don't own, Couldn't stop it, or
   **It came back: PM2 starts it again**, with "Stop PM2".

## States

Loading (skeleton), list, nothing running, nothing listening, no match (says what
was looked for), can't read (says nothing was stopped, Read again), a value nobody
may read ("–", never 0), a program that vanished (its row leaves; a stop says it
had already stopped), hundreds of rows (only those on screen exist).

## Keys

| Key | Does |
|---|---|
| Tab | Each column, then the list as one stop |
| ↑ ↓, Page Up/Down, Home/End | Choose a row; ↑ from the first goes to the columns |
| Enter, Space, → | Open the row and go to its Stop |
| Hold Enter on Hold to stop | Stops it. A tap does nothing, and the Enter that opened the row doesn't count |
| Enter on Stop | Asks first; Cancel has the keyboard |
| Delete, Backspace | Go to the chosen row's Stop; they stop nothing themselves |
| ↑ ↓ ← → inside a row | Its controls, then on to the next row |
| Esc | One step: controls, row, search, panel |
| Any letter | Searches: name, project, `3000` or a process number |

In the launcher the field keeps the keyboard: Space, ←, →, Home, End and Delete edit it.

## Cost

Closed: nothing runs. Open: one reader, a line every two seconds, about 5 % of one
core of sixteen and 12 MB with 630 processes and 88 rows on a busy computer
(2026-12-23). Rows off screen are not built.

## Limits

- Anything in the session's own group is refused as a whole, some services there
  that could be restarted safely included.
- A keeper is named only when it can be recognised; otherwise "something starts it
  again".
- The administrator's programs are listed only when they listen on a port or are
  services. Nothing here asks for a password to stop them.
