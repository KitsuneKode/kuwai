# Accessibility

What a person who can't see the screen, can't use a pointer, or needs it larger, stronger or
calmer gets from kuwai. It is checked with a real screen reader pressing real keys, not by
counting names. What was only read in the code says so.

## Turning it on

| What | Where | Key |
| --- | --- | --- |
| Screen reader | Settings → Accessibility, or "Screen reader" in the launcher, or `kuwai reader on` | `Super+F5`, on the lock screen too |
| Magnifier | the same page, or "Magnifier" in the launcher | `Super+Alt+=` and `Super+Alt+-` |
| Increase contrast, Reduce transparency, Reduce motion, Larger controls, Text size | the same page | |

The reader is [Orca](https://orca.gnome.org), which kuwai doesn't bring. Without it the page and the
key say what to install: `orca` and `espeak-ng`. Turned on, it also starts at every login.

## What works

**Everyday journeys.** Each is done with the keyboard only, in a private desktop, with Orca 51.2
listening. A step fails when the words don't come, when a whole sentence comes twice, when focus
is on nothing you can see, or when Escape doesn't go back.

| Journey | What is spoken |
| --- | --- |
| Find and start an app | the number of results, the row, its place; "No results"; the way to install it |
| Controls | panel, search, each switch and slider with its value |
| A notification | it arrives; its text, place and buttons; read whole; answered; cleared |
| Find and change three settings | the row and its page; the switch and its state |
| Clipboard: search, paste an older item | the item, its kind, its place |
| Ask the assistant | "Answering", then the answer, whole, once; older ones with Up and Down |
| Power menu | the action and its place; Escape leaves without doing it |
| An agent asks for permission | what it wants to do, in which app, and which keys answer; "Allowed" or "Denied" |
| A picture of a window | that it was taken |
| Setup and What's new | each choice and its state |
| Magnifier and reader | the size; on or off |
| Lock and unlock | "Locked", "Enter password", "Checking", what went wrong, "Unlocked" |

**The login screen** and **the password prompt** speak through the same words. Both were heard once
with Orca in a private desktop, with a stand-in for the password check. They are not in the scenario.

**What you type into a password field is never spoken**, and while locked only the lock itself
speaks: a notification that arrives says nothing.

**One voice.** Everything that changes without focus moving (results, errors, toasts, progress) goes
through `components/Announce.qml`. It waits for typing to settle, says a thing once, and keeps
the last word when several come together. `components/Spoken.qml` binds a text to it,
`components/ReadStop.qml` is a place to stop at and read a long text part by part.

**Increase contrast** is a strong mode: text 7:1, edges, switches and focus rings 3:1, solid glass.
Computed in `tests/shell/strong-contrast.test.mjs`, measured in the picture with
`kuwai-rehearse --contrast`. Where red, orange and green mean something, a word, a sign or a different
shape says it too. This was read in the code, not measured. One exception is left: the small timer ring in
the resting notch is red for work and green for a break; its panel and its spoken name say which.

**Large text.** The rehearsal draws every scene at 100, 120 and 200 % and looks for text that is cut,
covered or out of reach. 150 % was looked at in 155 scenes.

**Reduce motion** stops everything that slides, springs or repeats. The text cursor still blinks.

**Reduce transparency** and Increase contrast make glass opaque. Still see-through, on purpose:
the dimming behind Quick Look, the assistant sidebar's tint (over glass that is opaque by then),
shades over your own picture that make text readable, and the preview of where a window will go.

## What does not

- **Choosing a region for a screenshot needs a pointer.** The whole screen and one window have keys.
- **The picture editor (Satty)** says only "frame". It is another program.
- **Orca doesn't run on the login screen.** The screen is ready for it, but nothing starts it there.
  The plan is below.
- **Orca's own keys** (its reading commands) may not reach it from other apps: Hyprland 0.57 doesn't
  have the interface GNOME gives Orca for that. kuwai's own words don't depend on them.
- **Searching in Controls** finds Bluetooth and Wi-Fi, not every row.
- **Wi-Fi, volume and brightness** could not be changed for real: the private desktop has no radio, sound
  or backlight. The sliders tried were Warmth and Dim; Wi-Fi was heard with staged networks.
- **Braille** was not tried.
- **Names are English** wherever kuwai is.

## Plan: the screen reader on the login screen

Not built. A mistake here can leave somebody without a way to log in, and it can only be proved on a
real login screen in a virtual machine with Orca installed. The parts, in order:

1. **A message bus of its own.** Today the login screen is started without one, so nothing can listen
   to it and nothing can be switched on later. `greeter/start` starts a private bus as the greeter user, only when
   Orca is installed. If the bus isn't up within a second, the login screen starts as it does today.
2. **The same key.** `Super+F5` in `greeter/hyprland.lua` runs a new word of `greeter/keys`, which
   starts or stops Orca. The screen shows and says "Screen reader on". Without Orca the key says so.
3. **As the greeter user, never root.** The key is run by the login screen's own Hyprland, which is
   already that user. Orca and speech get a new, empty home in the run folder and only system paths.
   Orca runs Python it finds in its settings folder, so the copy of your home that the login screen
   keeps for its pictures must never be Orca's home. The price: it starts with Orca's own voice and speed.
4. **Nothing typed is spoken.** The field is already a password field, which is silent on the lock
   screen. On top of that, key echo is off in the settings written into the empty home.
5. **It ends with the login screen.** Orca and speech end when the login screen does, before the desktop starts,
   so there are never two voices.

Before it ships, in the virtual machine: turn it on and off with the key; hear the name, the field and
"wrong password"; type a password and find none of it in what was said, nor in any log; log in with it on
and hear one voice; do the same with Orca missing, with no sound, and with the bus broken.
Also open: whether sound runs for the greeter user before anybody has logged in.

## What only a person can judge

Somebody who uses a screen reader every day has to say whether this is good, not only present:

- Is it too much? The order (panel, field, count, row) and the hints are our guess.
- Does speech get in the way of typing, at their speed and with their voice?
- Do they find the reader's key and the rest without being told?
- Do Orca's own commands work across the apps they use on Hyprland?
- For the magnifier and contrast: is it comfortable for an hour?

## Checking it

```sh
python -I tests/reader/fetch.py ~/orca                                  # once; installs nothing
KUWAI_READER_DIR=~/orca kuwai-sandbox-session scenario reader           # all journeys, about 5 minutes
KUWAI_READER_JOURNEYS=launcher,lock KUWAI_READER_DIR=~/orca kuwai-sandbox-session scenario reader
kuwai-sandbox-session start --reader ~/orca --id a11y                   # to try something by hand
kuwai-sandbox-session said a11y                                         # what Orca said, with times
bin/kuwai-rehearse --contrast lock/ settings/                           # 7:1, in the picture
bin/kuwai-rehearse --scale 1.5 read/
python -m pytest -q tests/ui/test_access_bus.py tests/ui/test_accessibility.py tests/session/test_sandbox_reader.py
bin/kuwai-a11y --check
```

`fetch.py` takes the packages from your Arch mirrors, checks each against pacman's own list and unpacks
them into that folder. Without them the scenario says so and is skipped. Orca runs only inside the
private desktop, with its own buses; a stand-in for the speech service writes down what it would have
said. A busy computer is slow to speak: the scenario waits longer then, but run it alone.

Don't edit `shell/` in the same checkout while it runs. The private desktop reloads.
