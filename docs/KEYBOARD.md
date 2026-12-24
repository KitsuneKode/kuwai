# kuwai from the keyboard

Everything kuwai shows can be reached and answered without a mouse. This page
is the short version; `Super+/` lists every shortcut of the running config
(the **Essentials** sit at the top), and `?` in any panel shows
that panel's keys.

## One way everywhere

| Keys | What it does |
|---|---|
| `Tab` / `Shift+Tab` | The next or previous group of controls. |
| Arrows | The nearest control that way. The first press only shows where you are. |
| `↵` / `Space` | Press the control that is lit. |
| `[` `]`, `Ctrl+Tab` | The previous or next page, the next tab. |
| `Alt+1` … | The tabs or sections across the top, by number. |
| `⌫` / `Del` | Take the chosen thing away. |
| `F5` | Check again. |
| `Esc` | One step back. |
| `?` | The keys of the panel you are in. |

Letters type. The few that act are the same everywhere: `N` next, `P` previous,
`T` today, `+` a minute more, and only where there is nothing to type in.

## The two keys for the notch

| Keys | What it does |
|---|---|
| `Super+Ctrl+↵` | **Take the keyboard** to what the notch is showing. Press again (or `Esc`) to give it back to your window. |
| `Super+Shift+⌫` | **Dismiss the newest** peek, toast or card. Your window keeps the keyboard. |

## N: what wants you

One layer in the notch, three sections side by side: **Notifications · Agents
· Usage**. The bare key looks; each modifier does one thing.

| Keys | What it does |
|---|---|
| `Super+N` | **Look**: notifications. |
| `Super+Shift+N` | **Agents**: every pane and thread, the one waiting on you first. |
| `Super+Ctrl+N` | **Go**: open the notification on screen; with none, jump to the agent that has waited longest; with none, show notifications. |
| `Super+Alt+N` | **Quiet**: Do Not Disturb. |
| `Alt+1` `2` `3`, `Alt+←` `→` | Inside: the next section over. |

With the layer open, another of its keys moves sideways instead of stacking a
second panel, and the key of the section you are on closes it. `Esc` closes.
System and Cleanup are the same kind of pair, about the machine.

Notes sit with the other things you write down: `Super+Shift+J` notes,
`Super+Ctrl+J` a quick note, `Super+Ctrl+Shift+J` a reminder.

## H: what's live

Music, agents, timers, a recording, dictation, updates, limits: everything the
island has live, one at a time ([design](design/CAROUSEL.md)).

| Keys | What it does |
|---|---|
| `Super+H` | Show what's live, the one that needs you first. Again: the next one. `1` to `9` go straight to one. |
| `Super+Shift+H` | Back. |
| Hold, then let go | Open the one you stopped on. A quick tap leaves it up. |
| `←` `→`, `Home` `End` | The previous or next one, the first or last. |
| `↵` | Open it. |
| `Space` | Its main action: pause, stop, copy. Hold it to allow an agent's request. |
| `Esc` | Close. |

## What takes the keyboard

`Super+Ctrl+↵` picks the first of these that is on screen:

1. **A card in the notch**: a notification peek, an alarm, a reminder, a
   device, an output, a power or system banner. Its timer pauses while you
   are on it.
2. **Toasts** in the top-right corner: the stack fans out, every toast's
   clock pauses, and the front one is selected.
3. **What's live**: the same layer as `Super+H`, on the most urgent one.
4. **Nothing**: the notch menu opens.

`Super+Shift+⌫` never touches a ringing alarm, reminder or timer: those wait
for an answer.

## Inside a card

The same keys on a toast, a notch peek and a capsule card. The key hints and
the focus ring appear only while the keyboard is on the card.

| Keys | What it does |
|---|---|
| `↵` / `Space` | The obvious thing: copy a one-time code, else an Approve/Stop-like button, else open the app, else read the whole message. |
| `1` `2` `3` | Press the card's buttons, in order. |
| `↑` `↓` (`Tab`, `Shift+Tab`) | Toasts: the next or previous toast. Peek: `↓` shows more, `Tab` walks the buttons. Capsule card: its rows. |
| `←` `→` | Toast or peek: walk its buttons (`↵` presses the one ringed). |
| `Home` / `End` | The first or last toast, or row. |
| `R` | Reply, when the app takes replies. |
| `C` | Copy the code, or the notification's text. |
| `Shift+↵` | Read the whole message in the notch. |
| `S` | Snooze for an hour. |
| `⌫` / `Del` | Dismiss it. `Shift+Del` on the toasts dismisses them all. |
| `M` | Capsule card: open the notch menu. |
| `Esc` | Let go: the keyboard goes back to your window, timers resume. |

With the mouse nothing changes: hover pauses toasts, a click engages a toast,
right click or the × dismisses, a swipe throws it away.

## Notification Center (`Super+N`)

| Keys | What it does |
|---|---|
| `↑` `↓`, `PgUp` `PgDn`, `Home` `End` | Choose a notification. |
| `↵` | Open it. One that opens nothing (no app action, window or link) is shown in full in the notch instead of being cleared unread. |
| `Shift+↵` | Always read the whole message. |
| `→` | Into its buttons; `←` comes back. |
| `Ctrl+C` | Copy its code, or its text. |
| `Ctrl+R` | Reply. |
| `Ctrl+S` | Snooze. |
| `⌫` / `Del` | Dismiss it. `Shift+Del` clears its group, `Ctrl+Z` undoes. |
| Type | Search. `Esc` clears, then closes. |

Letters always search, so a word never answers a message by accident.

## System → Activity (`Ctrl+Shift+Esc`, then `]`)

| Keys | What it does |
|---|---|
| `↑` `↓`, `PgUp` `PgDn`, `Home` `End` | Choose an app or a server. |
| `→` / `↵` | Open it: its ports and processes, and its Stop. |
| `←` / `Esc` | Close it again. |
| `Tab` to a column, `↵` | Sort by it; again turns the order around. |
| Hold `↵` on **Hold to stop** | Stop it. Where something would be lost it says **Stop** and asks first. |
| `⌫` / `Del` | Go to its Stop. They stop nothing themselves. |
| Type, `/` | Search by name, project, port or process number. |

Ports, beside it, has the same keys.

## Everyday keys

| Keys | What it does |
|---|---|
| `Super+A` | Launcher: apps, files, settings, actions, a calculator. |
| `Super+/` | Every shortcut, searchable and runnable. |
| `Super+Ctrl+Space` | Controls: Wi‑Fi, Bluetooth, sound, Do Not Disturb. |
| `Super+⌫` | Power menu. Idle rules live in Settings → Power & Idle. |
| `Super+Ctrl+A` | Go to the agent that needs you, even with a notification on screen. |
| `Super+Shift+J` | Notes. |
| `Super+V` | Clipboard history. |
| `Super+Alt+N` | Do Not Disturb. |
| `Super+Ctrl+I` | Settings. |
| `Ctrl+Shift+Esc` | System: live CPU, memory, network and disk curves, and the apps using them. |
| `Super+Shift+Esc` | The full system monitor app (Mission Center, else btop in kitty). |
| `Super+L` | Lock. |

Any of these can be moved in Settings → Shortcuts; the Essentials in
`Super+/` follow the key you chose.
