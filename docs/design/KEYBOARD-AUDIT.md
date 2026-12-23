# Keyboard audit, 2026-12-23

What each surface did before the contract in
[DESIGN.md](../DESIGN.md#keyboard-one-contract-for-every-surface), what
collided, and what the key does now. "Contract" means the surface has no key
rules of its own left beyond its `keyMap`.

| Surface (opens with) | Focus lands on | What collided | Now |
| --- | --- | --- | --- |
| Now playing (the media pill) | nothing, first key lights Play | Enter always jumped to the player whatever was lit; ← → sought from anywhere, so arrows reached no button; S R L Y Z O G acted unannounced | Contract. Seeking belongs to the scrubber; N, P and Space are the only letters; Ctrl+C copies the link |
| Controls (`Super+Ctrl+Space`) | the first tile, search behind it | Space toggled a tile, Enter opened the same tile, and so did → | Contract. The tile toggles; its chevron is its own stop |
| Wi-Fi | the first network | R rescanned while other letters searched; Forget was pointer-only | Contract. The pill is a stop; back returns to the row |
| Bluetooth (`Super+Alt+B`) | the first device | Ctrl+R rescanned, where Wi-Fi took R | Contract |
| Sound | the output pills | a private arrow map, unlike any other view | Contract. Vertical faders keep ↑ ↓ |
| Notifications (`Super+N`) | the list, typing searches | P C R A S 1–3 acted on a message until the first letter of a search was typed: "slack" snoozed it | Letters search. Ctrl+C, Ctrl+R, Ctrl+S; → goes into a message's buttons |
| Its shortcut sheet | the sheet | J and K scrolled, nowhere else in kuwai | Arrows and PgUp/PgDn |
| Agents (`Super+Shift+N`) | the list | U opened Usage; A marked everything read with no undo | Contract. Ctrl+Shift+⌫ marks all read |
| Usage | the tab strip | ← → changed the provider and went round, so arrows never reached the cards | Contract. `[` `]` change provider or period |
| System (`Ctrl+Shift+Esc`) | the first card | Ctrl+1–4 for its parts, Alt+1–2 for sections; detail view took 1–3 and ← | Contract. `[` `]` turn its parts, Alt+number the sections |
| System → Activity, Ports | the list | S sorted, but every other letter filtered: "steam" sorted, then filtered "team" | Letters filter. The column heads are stops |
| Cleanup | the tabs, or the list | U went to Recovery (Usage in Agents, Updates in Power) | Contract. Recovery is a tab |
| Calendar (`Super+Alt+C`) | the day | Home meant today and End did nothing; T today here, all timers in Timers; arrows moved a day nobody had shown | One stop; the first press shows the day; Home and End are the week's ends |
| Timers, alarms, reminders | the field or the first row | T opened every timer, and meant today one tab over | **+** adds a minute; N skips a phase |
| Themes (`Super+Shift+T`) | the gallery | F, Shift+F, G, S, R, P acted, all other letters filtered: "rose" picked a random theme; ? opened a guide, not the keys | Letters filter. Ctrl+D favourite, Ctrl+R random; `?` shows the keys |
| Settings (`Super+Ctrl+I`) | search | The sidebar went round, and ↑ ↓ meant sections or controls by where you had last been | → or Enter enters the page, ← returns |
| Software Update (`Super+Ctrl+Shift+U`) | Update | Enter started the update from anywhere, approved a review unseen; R checked again (repeat in Now playing, reply on a card, a random pick in Themes) | Enter presses what is lit; F5 checks |
| Power (`Super+⌫`) | Lock | the row went round; U opened Updates; Tab was swallowed | Contract. 1–6 choose, holding confirms |
| Shortcuts (`Super+/`) | search | Tab stepped the category, so nothing else was reachable | Tab moves on; Ctrl+Tab changes the category |
| Meetings, Read, Welcome | the first control | Read's composer kept Tab; Welcome's pills had their own Enter | Contract |
| Notification, alarm, alert, output cards (`Super+Ctrl+↵`) | the obvious answer | P read a message (previous elsewhere), D dismissed; Shift+Enter on a lit button pressed it instead of reading | ⌫ dismisses, Shift+↵ reads. One press handler |
| Capsule cards | the first row | rows went round; Enter written three times | Ends stay put |
| Assistant | the composer | four spellings of Enter and Space; numpad Enter missing on a chat | One press handler. Arrows between its controls are not done: Tab only |
| Drop shelf | nothing until asked | each file was a stop of its own, arrows did nothing | On the contract: the files are one group. Dragging one out stays the pointer's |
| Clipboard (`Super+V`) | search | none against the contract inside; Shift+Del deletes where lists use ⌫, Ctrl+R means rendered | Left. Its date picker is on the contract |
| Launcher (`Super+A`) | search | none | Left by design |
| Files (Shiori) | search | Tab swaps list and grid | Left |
| Notes | the editor | Tab indents, as an editor's should | Left |
| Switcher, Mission Control | the current window | Tab steps windows because Alt or Super is held; Alt+h j k l exist there | Left: a held-key chooser is its own norm |
| Voice commands, crop a picture, record a shortcut, desktops | its field or canvas | each captures keys for one job | Left |
| Lock, login | password | another job | Not looked at |

## Against the compositor's binds

- `Super+Del` quits Hyprland and `Super+⌫` opens Power: neighbours on the
  keyboard, and Del and ⌫ are one key inside kuwai.
- `Super+Ctrl+Shift+⌫` arms the window killer; `Ctrl+Shift+⌫` clears a list.
- `Super+Alt+Shift+H` and `L` are the only vim directions left in the binds
  (busy workspaces), beside `Super+L`, which locks.
