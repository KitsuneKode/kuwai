# What is still open

One list, checked against the code on 24 December 2026. It replaces the open lines in `PLAN-kuwai.md`, `PLAN-launch.md`, `PLAN-design.md`, `ROADMAP.md`, `ROADMAP-showcase.md`, `REQUESTS.md` and the audits of November. Those pages stay as history: a line there that still looks open is done, dropped or listed here.

Take a line out in the commit that finishes it. Add a line only for something somebody asked for or something that is broken.

## Being built

- **Allow or deny an agent in any terminal.** Today that needs kirX with kitty, or T3 Code.
- **A film of a day on kuwai**, about a minute, recorded on the real desktop.
- **Four pictures of our own**, each dark and light. Five of eight are made.

## Next, most useful first

| What | What exists | What is missing | Size |
| --- | --- | --- | --- |
| Undo the last system update | `kuwai rollback` returns kuwai itself, not Arch packages | Keep the versions from before an update and offer them back. A snapshot where the disk can make one | M |
| Put a saved machine back | `kuwai export` and `kuwai profile diff` write a machine down and compare | The step that applies it, with a preview | M |
| Why is my computer slow? | A memory notice, processor, graphics and battery pages, logs of slow moments | One place that names the cause, offers the fix and lists the last slow moments | M |
| Less memory | 350 to 570 MB with helpers, measured before the shell kept its compiled files and lost about 40 MB with two monitors | Fewer helpers that stay running, panels that free what they used. Each monitor still builds a whole island, about 3,000 objects. Goal: under 300 MB in all | L |
| A card for calls | Calls arrive as ordinary notifications | Answer and decline, and who is calling | M |
| Try kuwai without installing | The website and `kuwai demo` | An image for a USB stick or a virtual machine | L |
| Gamescope and a better Game Bar | `kuwai game`, Game Bar, 30-second clip | Scaling and HDR through gamescope, a controller, sound in clips, the moment that just passed | M |
| Skills in the launcher | Cleanup lists unused ones | Find one and put `/name` in the agent you came from | S |
| Install a coding agent | kuwai connects and updates the ones you have | A row for one you don't have | S |
| Reply to all | Reply goes to the sender | Everyone in the conversation, and a word about attachments | S |
| Subtitles for a film in the browser | The button works for mpv and VLC | Zen and Chrome | S |
| The graphics card that stays on | kuwai keeps the card it started with until you log out | Say so after unplugging, with what it costs | S |
| Which Bluetooth device wins | Each app can remember an output | An order you choose | M |
| Progress of a long command | The end shows in the notch | How far it is | M |
| Parts of kuwai for Omarchy | All of kuwai runs over Omarchy | Single parts an Omarchy user can add | L |
| A public page for the building blocks | Tests show each one | A page, and a way to take one | L |
| The last raw sizes | Colours and curves are all from the shared list | 47 sizes, 4 durations and 72 corners | M |
| Three kinds of menu | `ActionMenu`, `TrayMenu`, `ContextMenu` | One | M |
| HyDE in kuwai's files | An adapter | 11 files outside it still know HyDE | M |

## Needs a real machine or a person

- A night with `kuwai-soak`, sleep drain, a monitor that wakes, two Bluetooth devices, song recognition over Bluetooth.
- AMD, Intel only, a desktop, a dock, three screens, 4K: [the 15-minute checklist](HARDWARE-TESTING.md).
- Orca, by somebody who uses a screen reader.
- An outside look at the updater, the login screen and the password prompt.
- A name for Reaper that isn't the audio program's.

## Cause not known

- Hyprland's own memory grows over days. It keeps frames in bursts; why isn't proven.
- One day in November the shell used a whole processor core. `kuwai-hotwatch` would catch the next one.

## Decided against

AirDrop, other compositors, an account or a paid edition, unlocking the screen from a phone, an assistant that types or approves by itself, automatic HDR when a film starts. The reasons are in `SCOPE.md`, `decisions/`, `AGENT-DESKTOP.md` and [ROADMAP-public.md](ROADMAP-public.md).
