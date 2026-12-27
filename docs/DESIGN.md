# Design

The foundation is the glass HUD (first built as `~/.config/quickshell/glass-osd`).
Every new surface should feel like it came from the same hand. Tokens live in
`shell/config/Theme.qml`; use them instead of literals.

## Material: liquid glass

Hyprland does the blur, the surface draws the material (`components/GlassCard.qml`):

- **Tint:** near-black `#111114` on an ascending 4-step glass ladder: `Theme.glassTint` 74%, `glassTintThick` 78%, `glassTintElevated` 82%, and `glassIsland` 86% (near-black `#050507`), so text stays legible over bright windows while blur reads through. High contrast raises these to `94% / 96% / 97% / 98%`.
- **Sheen & rim (single-pass SDF):** `GlassCard` draws the base tint, 1px
  outer dark ring, top-down sheen, bottom shade, directional specular rim
  (brightest top-left, softer bounce bottom-right), and optional procedural
  grain in one `ShaderEffect` pass (`shaders/glasscard.frag`). `edgeColor`
  adds a crisp 1px line over the dark ring.
- **Where glass goes:** floating containers only. Menus, tooltips, hover cards
  and confirmations are `GlassCard { level: "menu" }`: the island's tint with a
  0.12 sheen and a `menuEdge` line, the lightest glass whose tertiary text still
  reads 4.5:1 over a white window with nothing blurred (`elevated` falls under
  it near the top). The lock's cards are glass with their plate folded into the
  tint (`Theme.plated`), no sheen. The resting notch stays deep; once it opens
  the body fades to `notchGlassMid` 80% and `notchGlassBottom` 79% (97% / 96% in
  high contrast). Chips, `RaisedButton` and alert banners stay solid.
- **Hyprland side:** every surface is a layer named `kuwai-*`, with blur,
  `ignore_alpha 0.3` (blur only under the card, not the clear margins),
  `xray 0` (blur real windows), and `no_anim` (the surface animates itself).
  This is all in `hypr/kuwai/rules.lua` already; just name new layers `kuwai-<thing>`.
- **The island's window keeps its width:** a layer surface that shrinks shows its
  old buffer squeezed or shifted into the new box for a frame. Its height changes
  only once every spring is home (`PanelSwipe.holdsExpanded`); its width never
  changes at rest (minimal ↔ full used to narrow it, and the notch blanked for a frame).

## Type

One face, resolved live by `shell/config/Fonts.qml` (`Settings → Appearance` or `KUWAI_FONT`), always through `components/Label.qml`:

- **Font profiles (`auto`, `sf-rounded`, `sf`, `geist`, `inter`, `system`)**: Under `fontProfile: auto`, the shell prefers installed **SF Pro** (`SF Pro Text`, `SF Pro Display`, `SF Pro Rounded`, `SF Compact Text/Rounded`, `SF Mono` — strictly opportunistic, never shipped: Apple's licence limits it to Apple platforms; uses Apple's `trak` tables and weights `400 / 510 / 590 / 700`), then installed **Inter** (OFL, static or variable `opsz` 14–32 with open digits `ss01`), falling back to bundled static **Geist** when neither is installed.
- **Geist** (bundled static 400/500/600/700 + **Geist Mono** 400/500, SIL OFL) is the typeface for the kuwai website and an optional shell profile (`fontProfile: geist`) with each weight separated into its own family (`Kuwai Geist 400–700`) so Qt never maps a variable font per weight × size. Its tracking curve is defined in `Fonts.qml`.
- **Monospace**: `auto`, `SF Mono`, `Geist Mono`, `MonoLisa`, `Dank Mono`, `JetBrains Mono`, `Maple Mono`, `Iosevka`.
- **Apps use kuwai’s fonts**: When enabled in Settings → Appearance, `bin/kuwai-fonts` applies your font profile consistently across fontconfig (`50-kuwai-fonts.conf`), GTK 3/4 (`gsettings` and `settings.ini`), Qt 5/6 (`qt5ct`/`qt6ct`), and Kitty, backing up originals to a receipt so turning it off restores them cleanly. Skipped when HyDE manages GTK.
- **Icons**: 4-weight **Phosphor** (`Regular`, `Bold`, `Fill`, `Duotone`, MIT, resolved synchronously via `shell/config/icons.mjs`), rendered via `Icon { name: ... }` or auto-mapped via `Icon { nerd: ... }` across primitives (`RaisedButton`, `ui/Button`, `ControlTile`, `EmptyState`, `Notice`, `Segmented`, `QuickIcon`) with graceful Nerd Font fallback for unmapped glyphs.
- Changing numbers use tabular figures (`Theme.numeralFeatures(rounded, true)`) and fixed width.
- Sizes are decimal (1 kB = 1000 B, 1 GB = 1000 MB) from `shell/services/sizes.mjs`.
- CPU shares of an app or a server are of the whole machine (100 % is every thread busy) and are measured between two readings, never since a process started. An app's memory is what it holds that can't be dropped, shared pages split, with what it has in swap said beside it, so the parts of Memory never add up to more than is in use.
- Words: sentence case for actions, rows and section labels; a panel's own name keeps its capitals ("Software Update", "Now Playing"). "Island Behaviour" keeps its British spelling: the owner's call (2026-12-03), not to be asked again.
- Over glass, text uses `.96 / .72 / .60` opacity; primary raised buttons use `#0071e3` (`Theme.blueFill`) or `Theme.accentFill` (darkened for >= 4.5:1 white ink on light theme accents), and danger `#d72621` (`Theme.redFill`).

## Colour and severity

Apple's dark-mode system colours: `Theme.red #ff453a · orange #ff9f0a ·
yellow #ffd60a · green #30d158 · blue #0a84ff`.

One accent, neutral everywhere else (owner, 2026-12-03): the Settings sidebar's
tiles are one quiet wash and only the chosen page's tile is the accent; Do Not
Disturb's moon is white ink like every other mode, never purple.

**The launcher's tiles are the exception** (owner, 2026-12-23: "colourful or
better logos, like macOS level"). A launcher row is found by shape and colour
before it is read, so what has no artwork of its own wears a coloured tile
(`components/ui/MarkTile`). Everything around the tile stays neutral, and real
apps and brands keep their own artwork.

- **Shape**: a superellipse (exponent 2.7), corner `Theme.tileCorner` of its
  side. One size per list: 30 in a row, 36 in the dock, 56 in a card, up to half
  as much again at a large Text size.
- **Light**: 27 % white from the top centre, 12 % darker at the bottom, and a
  rim one physical pixel wide, 50 % white at the top centre falling to 13 %.
  High contrast drops the light and draws an even 60 % rim.
- **Glyph**: white, Phosphor Fill at `Theme.tileGlyph` of the side; shapes that
  are only lines (`tileMarks.mjs` `LINE`) use Bold at `Theme.tileLine`; a letter
  is `Theme.tileLetter`.
- **Colour** says what kind of thing it is, from `Theme.tileTones`: blue opens
  and goes somewhere, cyan is the picture and the screen, teal captures and
  copies, green installs and is healthy, amber is written down, orange is time,
  red stops or records, pink is sound, purple is an agent, indigo is windows,
  graphite is settings and system, ink is the terminal and code. White on a
  tone is at least 3.5:1, and 5.5:1 in high contrast (`tile-marks.test.mjs`).
- **An app with no icon** gets its first letter, in a colour its name picks.
- **An agent** wears its brand tile everywhere it is named in a panel or a
  notification: `AgentMark`, from `config/agentRegistryData.mjs` through
  `config/AgentArt`. An agent without artwork gets a letter in its registry
  colour. No surface keeps an icon or colour table of its own. The resting
  notch and the rings around a mark stay flat (`AgentArt.mark`).
- **A notification's sender** shows its app's icon, found by id, window class or
  name; then the mark of kuwai's own surface (`tileMarks.mjs` `senderMark`: an
  alarm, a screenshot); a letter only when there is neither.

The table from row to tile is `services/tileMarks.mjs`; brand tiles come from
`bin/kuwai-brand-tiles` in the same shape and light.

Severity changes the material, not just one word's colour:

| Level | From | Look | Behaviour |
|---|---|---|---|
| critical | D-Bus urgency Critical | red wash + edge, `CRITICAL` chip, icon badge, one glow ring on arrival, first action filled red | sound, stays until dismissed, top of the stack, breaks through DND |
| warning | adapter, or wording ("failed", "battery low", …) | orange wash + edge, `WARNING` chip, icon badge | 9 s |
| normal | default | thick glass (`glassTintThick`) | 5.5 s |
| low | urgency Low | lighter glass, one body line | 3.5 s |

## Light and dark (2026-12-23)

`Settings.appearance` is `dark` (the default), `light` or `auto` (light between
sunrise and sunset, read from the schedule Hyprland already keeps for the
day/night wallpaper: `kuwai.sun_schedule()`, one probe a minute in
`services/Sun.qml`, running only while something needs it).

- **One number.** `Theme.day` goes 0 → 1. Every role in `config/Theme.qml` is
  `both(dark, light)` (grounds: they cross-fade over the whole turn) or
  `inked(dark, light)` (inks and washes: they turn in its middle fifth, so text
  never spends the fade as grey on grey). A surface never asks which mode it is
  in; `tests/shell/appearance.test.mjs` fails if one does.
- **Same hierarchy, not inverted.** Light glass is `#f6f6f6`–`#f7f7f7` at
  92–95 %, thicker than dark's because a dark wallpaper greys it. Cards are
  lighter than the glass they lie on, hover washes darker; ink is black at
  `.88 / .70 / .60`; shadows are 38 % of dark's. Greys have no tint.
- **Tones.** The system colours have a light value at 4.5:1 or more on the
  darkest light glass (`#e3e3e3`). `Theme.legible(c)` does the same for a colour
  that isn't ours (an accent, an agent's brand, cover art); `Theme.lively(c)` is
  for shapes, not text: 3:1, and brighter, so a chart doesn't turn to mud.
- **Helpers instead of literals:** `ink(a)` for white-at-a, `shadow(a)`,
  `well(a)` (a sunken area), `scrim(a)`, `sheet(dark)` (an opaque pop-up),
  `cutout` (the notch's own black), `fillInk` (ink on `fill`), `tint(c, a)` (a
  wash of a tone; plain `Qt.alpha` of a dark ink is a brown stain),
  `raised`/`raisedLit`/`raisedSide` (a key you press), `cardTop`/`cardFoot`,
  `trough`/`thumb` (a segmented control), `switchRest`/`switchKnob`.
- **Marks and markup.** `Theme.mark(url)` swaps a white brand mark for its dark
  copy (`assets/brands/day/`, made by `bin/kuwai-brand-tiles`);
  `Theme.markup(html)` recolours highlighted code. A drawn diagram, whose
  colours are fixed, sits on `pictureWell`.
- Never name a role `on<X>` when `<x>` is a role too: QML reads it as a signal
  handler and the colour stays black. A test holds this.
- **On a picture nothing turns:** `pictureInk`, `pictureInkSoft`,
  `pictureShade(a)`, `pictureChip`, `pictureTag`, `pictureEdge`. Kuu keeps its
  colours too.
- **The lock, the screensaver and the login screen stay dark.** Their ink sits
  on the wallpaper itself, under a shade the clock's contrast is measured
  against, and they are what you meet in a dark room. `Theme.covered` holds the
  night while one is up; `Theme.inGreeter` always.
- **Apps** are told on the switch only (`kuwai-look appearance`): the
  freedesktop colour scheme. The terminal's palette stays the theme's own.
- Every main surface has a light scene: `bin/kuwai-rehearse light`, over black,
  which is the hard case for light glass as white is for dark.

## Motion

Three sources, one rule set: Apple's fluid-interface talks, Fluid
Functionalism (springs), Emil Kowalski (curves, gates).

**Gate first.** Motion only where it has a job: showing where something
came from (the centre sliding in from the edge it lives on), state changes,
feedback. Things you hit tens of times a day stay near-imperceptible (rows:
press 0.985, the HUD: 180ms, 6px).

**Springs** (`components/Spring.qml`, interruptible, keeps velocity on retarget):
`Theme.springFast` 0.08s (highlights, fades), `springModerate` 0.16s
critically damped (tabs, things that must land exactly), `springSlow` 0.24s
bounce 0.12 (large surfaces, morphs). Exits are tweens one tier quicker.

**A key never waits.** A panel opened or closed by a key uses `surfaceKeyIn`
and `surfaceKeyOut`, without overshoot. Its content fades in at once,
scaled to the island's width while the shape grows, so it can be read before
the shape has settled. An empty box that fills later is a fault.

**Press is the answer.** A slider moves and applies on the press, then follows
the pointer. A drag that loses its pointer (a grab taken, the screen locked, Esc)
goes back to where it began; only a release does something.

**Curves** (`Theme.easeOut` 0.23,1,0.32,1 · `easeInOut` 0.77,0,0.175,1 ·
`easeDrawer` 0.32,0.72,0,1). Never ease-in on UI. UI stays under 300ms:
press 140, enter 200, exit 140, glide 150, reflow 200, HUD 180/150.

**The centre is an island panel** (the phone's model): Notifications is
pulled down from the island, Controls and Sound from its right side. With the
island as a notch or a floating pill it is one of the island's panels
(`island/CenterPanel`): the island's black, its radius, its open and close
springs (surfaceIn, surfaceKeyIn from a key), its origin, panelS wide. Its
header is the panels' own: the title left (tTitle3 semibold), what acts on it
right (Do Not Disturb, Clear, or Undo after a clear), and where there are
tabs, the island's section chips (`components/SectionChips`, the same ones
Agents, Usage, System and Cleanup switch with). With Waybar it is a 420px
glass card at the right corner instead, over a `kuwai.scrim` backdrop, with
the same content. Motion starts only once Hyprland has mapped the surface.

**Text and pixel alignment.** Stationary labels use native text. Scaled or
rotated labels and large icons use curve rendering. Set `transformed` on a
label for a sustained parent transform. Keep button labels on native text
through a brief press so their weight stays consistent. For one physical pixel, use
`1 / Theme.pixelRatio(item)` so the window decides the scale. Qt can report
an integer screen scale for a fractional window. See [Rendering and display
checks](design/RENDERING.md) for text choices and the mixed-scale test.

**Fluid hover** (`components/FluidHighlight.qml`): one highlight per list
gliding on the fast spring; fades in fresh where the pointer lands; doubles
as the keyboard ring.

**Press feedback**: scale 0.97 (rows 0.985), 140ms ease-out on pointer-down, released over 200ms (`pressReleaseMs`). The press tokens are 1 under Reduce Motion, so no call site can forget the gate.

**Reduced motion**: `KUWAI_REDUCE_MOTION=1`, or automatically when Hyprland's
animations are off. Fades and colour stay; travel, scale, glides and the
morph go.

**Performance**: transform/opacity where possible; `GlassCard` draws the tint, sheen,
and specular rim in one GPU SDF `ShaderEffect` pass (`shaders/glasscard.frag`) with no
CPU canvas repaints; surfaces exist only while visible (nothing invisible sits over the screen).

Rules kept from before:
- Animate from the current value, so a retrigger mid-exit turns around instead of restarting.
- Leave the way you came: the HUD drops from the bar and goes back up, toasts
  enter from the bar and leave the same way.
- Updates in place get a small pulse (scale 1.02), not a new entrance.
- At a boundary, rubber-band (the brightness track stretches 3.5%).
- Arrivals that matter get one cue, never a loop.

## Toast stack (Sonner)

The whole life of a notification, and the rules every surface shares, are in
[design/NOTIFICATIONS.md](design/NOTIFICATIONS.md). The layout is Sonner's
(`refs/emilkowalski_sonner/src`): 3 visible, 14px gap, each one behind 5%
smaller and cut to the front one's height with its content hidden; the pointer
fans them out and holds every timer. The motion is ours: one spring for the
stack (`springSlow`, `springModerate` for what leaves), so the arrival, the
sinking and the closing gap are one move. A swipe locks its axis, follows 1:1
away from the corner, damps the other way, and goes past 45px or 0.11px/ms.

## Notification centre

An island panel (above), grouped by app; each group folds into a
stack (newest on top, two plates peeking out below). Opening focuses search.
Words must all match (app, title, body, status) and matches highlight in
yellow. Filters: All / Unread / Important, chips like Usage's (a platter under the one
chosen), Unread and Important with their counts. Keyboard: ↑↓ select (blue ring),
↵ open, Del or ⌫-on-empty dismiss, →← expand/fold, Tab filter, Esc clears then
closes. Searching snaps results instantly (no choreography between keys).
Closing marks everything seen: blue dots and the bell's count clear. Only the
list counts as read: Controls or Sound open leaves messages arriving as usual.
Clearing (a row, an app's group, or all; the island's list too) can be
undone: "Cleared N · Undo" takes Clear's place for `Theme.undoMs`, and Ctrl+Z
there does the same. The items leave the list and the history file at once
and come back where they stood, a toast only as its row; one-time codes are
never kept for it (`services/notifUndo.mjs`).

## Where a notification goes

Choose an awake screen once. Keep the screen and expiry with the interruption, including when a call takes its place. A disconnected, sleeping or blanked screen hands it over. Reconnecting never pulls it back. The chosen screen’s full-screen window and panels decide what can show there. Focus changes alone only move the quiet waiting mark.

Every awake display keeps its own clock, workspaces and safety marks. A hidden row hands missing marks to a corner layer without input. Reaper’s recorded outputs stay free of recording marks. A displaced password prompt clears the field and offers Resume or Cancel without taking keys.

The phone's model: the notch carries live activities and the few things that
can't wait; everything else is a toast at the side and stays in the centre,
grouped and quiet. Each event reaches you once, in one place
(`Triage.placeFor` in `services/notifTriage.mjs`, tested row by row in
`tests/shell/notif-route.test.mjs`).

| Event | Kind | Goes to |
|---|---|---|
| Urgency critical (battery 4 %, a failing disk) | `critical` | notch |
| An incoming call (category `call`, `call.incoming`) | `call` | notch |
| A password or yes/no prompt (sudo, ssh, pacman in a pane) | `auth` | notch |
| An agent needs a decision (kittymux "needs you", T3 Code "Input needed") | `agent-needs` | notch |
| An agent hit a limit | `agent-limit` | notch |
| An agent failed | `agent-error` | notch |
| The assistant finished ("Done: …") | `assistant` | notch |
| A system warning (kuwai, Power, Battery, a crash report) | `system` | notch |
| An app's warning ("build failed") | `warning` | side |
| A message from a person (Reply, or category `im`) | `message` | side |
| App news (mail, GitHub, updates) | `news` | side |
| Urgency low | `low` | centre |
| A bot's or feed's quiet item | `quiet` | centre |
| An agent's own echo of an event kittymux reports | `echo` | centre |
| An agent finished | `agent-done` | nothing |

- **Notch** is the peek, or for an agent its capsule (the split island) or
  its moment; it never also toasts. "Both" (Settings) adds a toast to the
  notch rows, never to an agent's.
- **Side** is a toast (Reply on a message), then the centre.
- **Centre only** lands in the list: no toast, no peek, no missed dot.
- **Nothing**: an agent finishing flashes its capsule green and is listed
  in the Agents panel; status and level notices (volume, a wallpaper) and the
  window you are looking at telling you what you see are dropped before this
  table (`triage`).
- **What changes the place:** the centre open, or Do Not Disturb (anything
  but critical), sends it to the centre. Fullscreen keeps a toast off the
  film: the notch takes what `notifFullscreen` allows and the rest wait in
  the centre. A panel covering the island turns a notch row into a toast;
  the Agents panel open sends an agent's to the centre, where the panel
  already shows it. Without the island as the bar an agent's is a toast,
  and over a film only one `notifFullscreen` allows.
- **A film is true fullscreen** (`fullscreen` 2 or 3: a movie, a game,
  F11), never a maximized window, which keeps the bar, its strip and the
  idle timer (`services/fullscreenState.mjs`, `Island.filmOn`). Over a film
  the resting notch hides; a 320 ms dwell on the top-centre edge, the peek
  key, a card or a drop shelf lifts it onto the overlay, and it folds back
  into the edge before dropping under the film again.
- **One event, one row.** kittymux is the host's source for agents in kitty:
  a kitty notification carrying an agent's own words ("Approval requested",
  "Agent turn complete", a title naming the agent) is that event's echo. Done
  is dropped; any other waits, quiet, and goes when kittymux reports within
  45 s (`ECHO_MS`), or is dropped at once if kittymux reported in the 45 s
  before. A repeat of one kittymux event (`x-kittymux-event`) updates its row.
  Agent rows never count as missed while the island shows agents.
- **Hints** are one short line, a verb first, lower case after `·`: "Pull
  down to read · push up to dismiss", "Message hidden · open to read",
  "Hidden while sharing your screen". A kittymux row's Open goes to the pane;
  its own "Jump to it" is not shown beside it.

## Clipboard (Super+V)

The island grows into a shelf of cards, newest first. Its one job is two
keys: **Super+V, then ↵** pastes what you copied last into the window you
came from.

- **Chosen on open: the newest copy.** The choice is derived, never stored
  (`ClipState.pick`): an empty choice follows the first card shown, so the
  history refreshing after the panel opens (a copy the shell hadn't seen yet)
  moves the choice to the new card instead of leaving it on the old one. With
  Pinned first on, pins sit to the left and the newest copy is still chosen.
  A search chooses its best match; the Pinned view its first pin. Once you
  move, the card you moved to stays chosen while it is shown; if it leaves
  (deleted, unpinned) its neighbour is chosen.
- **The keyboard is there from the first frame.** The search takes focus as
  the panel opens, not after the island's grow, and a key that arrives before
  the shelf is built still reaches it. A paste waits for the window it is for
  to be known; it never goes to the window of the last time.
- **↵** pastes into that window (the footer names it). **Shift+↵** copies
  without pasting. **Ctrl+↵** opens it with its app. **Space** looks.
  **Alt+1–9** pastes the nth card. **Esc** steps back one thing (marks,
  search, filter, date) and closes when there's nothing left.
- **Moving:** ↑↓ always; ←→ too, and while you type they move in the text
  until the caret reaches an end, then on to the next card. Typing filters at
  once. The choice moves instantly: no glide, no grow, a ring and a lighter
  plate; the shelf scrolls just far enough to show it and fades its edges
  where more lies (`ScrollFade`, `horizontal: true`).
- **Words:** under each card one line, what it is and when (a file's name;
  while you search, why it matched): the face already shows the text. The
  footer offers Paste and Copy, the shortcuts sheet (`?`) and Actions (Ctrl+K).
- The shelf grows with Text size (cards, rows, footer: `Theme.sp`); it is
  rehearsed at 100, 120 and 200 % like every other surface.

## What's running (System › Activity and Ports, the launcher's `!`)

One list wherever it is shown: `modules/island/RunningView.qml` on
`services/Running.qml`, read by `bin/kuwai-activity` only while a surface shows
it, and stopped only through `bin/kuwai-procs`. `! 3000` or `kill 3000` is what
uses a port. Why it is so, every state and every key: `docs/design/PROCESSES.md`.

- **Rows are what a person started**: an app, a server with its project and
  port, a container, a background service. Their processes are inside the row.
- **The order** is grouped, the busiest three first; a column makes it one flat
  list. No row moves while one is under the pointer, chosen or open.
- **Stopping** asks the program itself, or whoever keeps it running. It is
  always held (`HoldPill`), or answered in a question where something would be
  lost; forcing is a second hold. ⌫ only goes to a row's Stop. What the session
  needs, and what isn't yours, has no Stop and says why.
- **Afterwards** the row says what happened, "It came back" and what brings it
  back included, before it leaves.

## A panel's inset

Everything in a panel starts `Theme.s4` (16) from its left and right edge: the
title, the fields, the cards, the footer. The top is `Theme.s4` too (`Theme.s2`
under the strip's own header) and the bottom `Theme.s5`, which clears the
grabber. Only a full-width list may go nearer the edge, by its highlight: the
plate hangs out so that the words in it line up with the rest.

## Interaction

- Feedback surfaces (HUD) are click-through.
- Toasts: click acts (default action, then focus the app's window), right
  click, the hover close button or a swipe right dismisses.
- Every surface gets an IPC entry (`bin/kuwai …`) so it can be bound to keys.
- Approvals (an agent asking to run or edit, a T3 request, a password
  prompt, a notification's Allow, a confirmation) share one state model,
  asking → approved, denied or expired, and one colour language: orange needs
  you, the primary fill allows, a green check, a red prohibit mark or a
  tertiary clock says what happened, held in place for `Theme.copiedMs`.
  What can't be taken back is **Hold to allow**. `docs/design/APPROVALS.md`.
- An agent's ask you can answer comes first in its list, and its buttons are on
  screen when the panel opens, at every Text size: from 150 % the footer steps
  aside, and a command too long to fit is cut and offers Open, never Allow.
- A button that does something again says what: "Check again", "Read ports
  again", "Save again". Never a bare Retry. A choice between two versions says
  what happens to each.
- Committing an action has four shapes, one state machine
  (`services/commit.mjs`): **tap** when something else already confirms it
  (a package install: polkit asks), **hold** (`Theme.holdMs`) for what can't
  be taken back (stop a server, force quit, clear a cache, remove a package),
  **undo** (`Theme.undoMs`, a draining hairline that pauses under the
  pointer, Ctrl+Z) for what can be, and **arm** (press twice) only where a
  hold can't reach. Losing focus cancels a hold; a press after it fired does
  nothing. "Hold" names only the gesture: a package version kept back is
  **Pin**. `HoldPill` and `CommitPill` draw them.
- An open panel closes with Esc, a click outside, a click on the notch (the
  strip along the top edge over it), or a swipe up from its top or bottom edge
  (a two-finger swipe there or on the notch too). The swipe is the cards' push
  back: the island follows the pointer 1:1, a flick or `Theme.swipeThreshold`
  closes it at the hand's speed, a flick back down keeps it.
- **One drag.** Panels, the notch menu, the hover views, cards, capsules, the
  resting notch, toasts, the clipboard, notes, the assistant and the volume card
  are pulled by one part (`components/Pull`, held by `PullHandler`, a `PullGrip`
  or two fingers). The surface follows from where it is now, also when caught
  while it opens or leaves, and gives less and less past its end (20 px at most).
  Distance or a flick decides; a flick back always keeps it. Escape and a lost
  pointer bring it home. It leaves or returns on `Theme.springModerate` at the
  speed it had. A surface that would gain the keyboard while held gets it when the
  hand lets go: Hyprland releases the mouse buttons when a layer takes the
  keyboard. So Escape works where the surface already has the keyboard, and a
  surface that never has it is brought home by the hand.
- A window that opens where Hyprland would focus it (Satty after a screenshot)
  takes the keyboard: whatever kuwai surface held it steps aside. Super+Q
  closes what you are looking at: the surface holding the keyboard if there is
  one, never a window behind it, and nothing while a window that was refused
  focus still shows.

## Settings and Agents in a window

Each opens in the notch unless the person chooses Window under Island → Panels.
The header button and Ctrl+Shift+O move one live panel between its notch and a
resizable window. A narrow Settings window puts the page list behind a button
beside Search. The window has a solid background and leaves focus, shadows,
tiling and closing to the compositor. Escape can clear a search or step back.
Only the notch grabs the keyboard and closes on an outside click.

Hyprland matches `dev.kuwai.Panels` and the title `Settings` or `Agents`.
Both windows use the private capture rules. Agents also removes its rows when
sharing. Locking releases the windows. Neither opens on its own.

## Keyboard: one contract for every surface

kuwai is a Linux desktop: everything a pointer can do, the keyboard can do,
and a key means one thing. The contract takes its norms from the WAI-ARIA
Authoring Practices (one Tab stop per group, roving arrows), macOS (letters
are typeahead, Space presses), Raycast (a search field that keeps the caret
while the list moves) and tvOS (an arrow goes to the nearest thing that way).
What each surface did before is in [the audit](design/KEYBOARD-AUDIT.md).

| Key | Means | Never |
| --- | --- | --- |
| *(opening)* | The surface has the keyboard on its first frame: its field, its list, or nothing lit yet. | loses the first key typed |
| Tab, Shift+Tab | The next or previous **group**. A group is one stop and remembers where you were in it. | steps a choice, changes a tab |
| ↑ ↓ ← → | The nearest control that way. Inside a group they move in it; at its edge they leave it, so arrows alone reach everything. A page taller than its room scrolls first. | wraps, seeks, changes a tab from outside the strip |
| Enter, Space | Press the control that is lit, and only that. A surface's default action answers only while nothing is lit, and `?` names it. | press something else than what is lit; repeat while held |
| Home, End | The ends of the group; of the page when nothing is lit. | |
| PgUp, PgDn, `[` `]` | A page of a list. `[` and `]` turn the surface's own pages (a month, a provider, a part of System). | |
| Ctrl+Tab | The next tab of the surface, round and round. | |
| Alt+1…9, Alt+← → | The outermost strip: the island's sections where it has them, else the surface's tabs. | reaches an inner strip |
| Esc | One step back: a menu, a sub-page, from a control to the search field shown above it, the search text, the surface. Focus returns to what opened it. | closes two things |
| *(typing)* | A list jumps to it, a surface with a search field filters. `/` and Ctrl+F go to the field. | runs a command |
| Menu, Shift+F10 | What the lit thing offers. | |
| ⌫, Del | Take the chosen thing away. Shift takes its group, Ctrl+Shift+⌫ takes all. | acts on something not chosen |
| F5 | Check again. | |
| `?` | This surface's keys. In a field with text it is a question mark. | |

**Sliders** (a volume, brightness, the scrubber) take ← → only while they are
lit; Shift or PgUp/PgDn is the big step, Home and End the ends. A vertical
fader takes ↑ ↓ instead.

**A surface's own letters** exist only where nothing takes text, are shown by
`?`, and mean the same everywhere (`LETTERS` in `services/keynav.mjs`): **N**
next, **P** previous, **T** today, **+** one minute more. A notification on
screen, which also takes no text, has **R** reply, **C** copy, **S** snooze,
**1–3** its buttons. Where a search field holds the keyboard the same letters
work with **Ctrl**. kuwai takes no vim keys, except where a setting offers them.

**Where it departs from the norm, and why**

- *Now playing*: Space plays or pauses while nothing is lit, or on the
  scrubber. On a lit button it presses that button, as everywhere.
- *A gallery you look through* (Themes): Space looks, Enter applies, as Quick
  Look does. An apply redraws the desktop; a look must not.
- *A calendar's days*: arrows stay in the grid (they turn the month at its
  edge), as the APG date grid does. Tab leaves it.
- *Search first* (launcher, commands, shortcuts, clipboard, files): the caret
  stays in the field and ↑ ↓ move the choice. ← → are the caret's while there
  is text.
- *Tab strips go round* with Ctrl+Tab; lists and rows don't.

**How it is built.** A surface writes no key code for any of this:

| Piece | Does |
| --- | --- |
| `services/keynav.mjs` | The pure rules: the nearest control, the next group, typeahead, `press`, `letterAt`. `tests/shell/keynav.test.mjs` |
| `KeyPath` | The stops of a surface (its `activeFocusOnTab` items) and moving between them. `press()` runs the lit control's `Accessible.onPressAction`, so a click by a screen reader and Enter are one path. |
| `PanelKeys` | The whole contract for an island panel. It reads the panel's `keyMap`: `home` (lit by the first key), `act` (the default action), `letters`, `field` (where typing goes), `more` (what else `?` lists). |
| `KeyGroup` | `property KeyGroup keyGroup: KeyGroup { start: … }` on a container makes it one Tab stop with a memory. |
| `ListKeys` | A list drawn from a model: one stop, `leaves: true` lets an arrow out at its ends, and `keyPlace()` names the chosen row. |
| `SliderKeys`, `PressKeys` | A slider's keys; Enter and Space for a card that isn't a panel. |
| `PanelSheet` | The `?` sheet, written from the `keyMap`, so it can't name a key that doesn't work. |

- **Focus is always visible**: one ring, `FocusRing` (`Theme.focusRing`,
  `focusRingW`, `focusRingGap`), drawn only for focus that came from the
  keyboard. The first Tab or arrow in a surface opened by the pointer shows
  where you are and moves nothing. A field's ring is its caret and edge. A
  control that hides gives the keys back (`IslandBar.dropHiddenFocus`).
- **Closing gives the keyboard back** where it was: a sub-page to the row that
  opened it, a dialog or menu to its opener, a panel to the window you were in
  (the layer drops its keyboard grant).
- **A shortcut shown is a shortcut that works**: a `KeyCap`, a hint or a menu
  `shortcut` names a key that surface really answers to.
- **Every control has a role, a name and a press action**; a toggle says
  `checked`, a chosen row or tab `selected`. `tests/ui/test_accessibility.py`
  holds the names and what Tab reaches (`keyboard-baseline.txt`, only
  shrinks), `bin/kuwai-a11y` the count of hand-written key handlers (only
  shrinks), `tests/shell/key-contract.test.mjs` the letters and the press.
- **The notch at rest never takes the keyboard** (typing stays in your
  window): its pills are pointer-first, and every one has a key that opens
  the same thing (`docs/manual/keybindings.md`).
- Proved offscreen by `bin/kuwai-ui-test --case panel-walk` (every panel:
  every stop reached by Tab and by arrows, Esc) and `panel-arrows`, and with
  the sandbox's real keyboard by `kuwai-sandbox-session scenario keyboard-walk`.

## The nine rules (approved 2026-12-03)

Every surface keeps these. Where a check holds one, it is named.

1. **No "+N" at rest.** What doesn't fit lives in the last pill, which turns
   slowly through it, and in that pill's hover card. A count at rest is a
   chore; the turning pill is the memory. (`tests/shell/rest-counts.test.mjs`)
2. **No position counter ("1/3") on a resting pill.** The hover card has the
   whole list. A position is only noise until you want the list.
   (`tests/shell/rest-counts.test.mjs`)
3. **Several providers in one pill are overlapping round logos:** three at
   most, each provider once, no count after them. The logos say who; how many
   is the hover card's job.
4. **A group's status is one dot in its most urgent colour, never a ✓.** A ✓
   reads as "all good" when one of them isn't.
5. **What appears on hover can be reached and clicked.** It stays open while
   the pointer is on it. A card you can see but can't touch feels broken.
6. **Three levels everywhere:** the pill shows the least, hover shows every
   item, a click opens the full panel. Each level adds, none repeats.
7. **A mode that stays on gets its own pill beside the notch** (Do Not
   Disturb, recording, timers, Caffeine). It folds away after about 8 s; a
   swipe up hides it; "Show hidden" brings it back. Every such mode behaves
   the same, so learning one is learning all.
8. **Fewer words.** No sentences on a resting surface; a button is a verb; a
   status is three words or fewer; a tooltip is one line. Glass is read at a
   glance, not studied.
9. **Text and numbers are never blurred or pixelated.** Every layer samples
   smoothly (`layer.smooth: true`) and no text is drawn into a texture that
   is then scaled. At 1.33× an unsmoothed layer turns a "3" into blocks.
   (`tests/shell/layer-smooth.test.mjs`)

## Primitives (`components/ui`)

One primitive per job: no panel draws its own button, chip, card or notice.
Import `qs.components.ui`; build only from `Theme` tokens (surfaces
`card`/`cardEdge`, tints `tintChip`/`tintNotice`, radii `r1`–`r4` = 8/12/16/22,
space `s1`–`s5` = 4/8/12/16/24). See them all: `qs ipc -p <shell> call test
gallery on` (no keyboard taken), `off` to close.

![The primitives](media/primitives.png)

| Primitive | Use it for | Don't |
| --- | --- | --- |
| `Button` | `primary` (the one thing to do; at most one per view), `secondary`, `danger` (destroys something; still asks), `quiet` (the third action: "Details", "Later"). Quiet with only a `glyph` is an icon button (`label` names it, shown as its tip; `busy` turns the glyph); a quiet `tone` colours its mark (a flag's orange) | Two primaries side by side; danger for "Cancel"; a hand-drawn round glyph button |
| `Chip` | A state, a kind or a count next to a title ("Security", "AUR") | Making it clickable (use a Button) |
| `ContextMenu` (+ `ContextMenuItem`, `ContextMenuCheckboxItem`, `ContextMenuLabel`, `ContextMenuSeparator`) | What a row offers, by right-click or Menu / Shift+F10 on the focused row (shadcn's anatomy). Show the key a row already answers to as `shortcut`; `variant: "destructive"` for what can't be taken back | The only way to reach an action (a menu repeats what the row or panel already offers); a menu on empty panel ground (right-click there goes back) |
| `MenuCard` (+ `MenuHighlight`, `MenuRow`) | The one card, light, row and motion of every menu: `ContextMenu`, `ActionMenu` (a panel's actions, with search) and `TrayMenu` (an app's own menu) are drawn from these. `chosen` puts a check at the end of the choice in force | A menu with its own card, hover colour or timing |
| `Notice` | Something to know inside a panel, in its tone: orange needs you, red broke, green done; one action at most | Stacking three; using it for a toast (that's Notifs) |
| `AskAnswer` (+ `AskChip`, `HoldPill`) | Something asking for a yes: the command or file as a chip, Deny · Allow, the outcome in the same place (`services/approvals.mjs` decides the state and what is risky) | A sentence of plumbing for the question; Allow on a risky command as one click |
| `HoldPill`, `CommitPill` | A commit by hold (the fill and its brighter leading edge; `settledText` says what happened in place) or by tap, arm and undo (`services/commit.mjs`) | A second press to confirm what a hold should; an undo without its draining line |
| `ActionPill` | A notification's own buttons, toned by meaning (a yes in the primary fill, a critical message's way out in red) | Hand-drawn 28 px pills |
| `Card` | Grouping related rows inside a panel; children stack 10 px apart, 14 px in | Cards inside cards |
| `Meter` | A level with its number (memory, disk, GPU): accent, orange > 75 %, red > 90 % | A meter for things that aren't levels |
| `Tile` | Quick on/off for a mode (Caffeine, Focus), Control Center style: accent while on | A settings row (use `Toggle`) |
| `ControlTile` | The Control Center grid (Wi‑Fi, Bluetooth, Night Shift): disc in its tone while on, a status line; expandable ones open more from the right half | Small rows of modes (use `Tile`) |
| `MarkTile` | The coloured tile of something without artwork: `icon` (a Phosphor name) or `letter`, `tone`, `size`; `fill` for a colour that isn't a tone (an agent's own) | Real apps and brands with their own artwork; the Settings sidebar; two sizes in one list |
| `Toggle` (`components/`) | A setting's on/off in a row: green while on, like iOS | A mode tile |
| `Segmented`, `Slider`, `Tip`, `KeyCap`, `FocusRing` (`components/`) | Tabs, one choice of a few ("Keep mine · Use new"), levels you drag, hover help, key hints, keyboard focus | Re-drawing any of them in a panel |
| `ScrollFade` + `ScrollHint` (`components/`) | Every list that scrolls gets both: rows fade where more lies, a thumb shows while it moves (`inside: true` for a list in a Column) | Binding either one's `visible` (each follows its list) |

States every pressable primitive has: hover (a wash, `colorMs`), press
(scale 0.97, `pressMs`), disabled (tertiary ink, no press), keyboard focus
(`FocusRing`, Tab reaches it, Space/Enter presses), a screen-reader role and
name.

## Cards that grow out of the island

Things that ask for an answer grow out of the island the way an iPhone's
alarm does (`modules/island/AlarmCard.qml`): an alarm ringing (Snooze ·
Stop ✕, until answered, 5 min at most), a reminder due (Later · Done ✓, 30 s,
then the centre), a timer done (Repeat · Done). The mark is in its tone
(orange asks, green is done); the bell swings like a hung bell and a ring of
light breathes out of it while an alarm rings; a reminder's ring fills once.
The card itself arrives in one piece with the island. Reduced motion: none of
it moves. A device connecting never pushes one aside. Something
that failed is a card too (`Moments.failed`): what happened, what still stands,
one way on, and it waits for an open panel to close. Locked, the lock island
has the same answers.

Sound outputs ask the same way (`modules/island/OutputCard.qml`, decided by
`services/Outputs.qml` with its logic in `services/outputs.mjs`). Only a
Bluetooth or USB output really connecting asks: "Play on WF-C510?", its
battery under the words, the device's photo or kind on the left with its link
badge, and Not now · Play as two equal buttons on the card's grid (16 px in on
every side). Nothing switches until Play. Nothing asks for HDMI or the
built-in card, for a device back within 5 s (ACP or WirePlumber re-applying
it, a node renamed, a Bluetooth profile change: `freshConnect`), or for
anything appearing within 2 s of another output going. Nothing ever asks on a
disconnect.

The output in use going is silent: the sound moves to the highest output in
the owner's order still here (JA11 above D07), and the notch says "Sound on
JA11" once as a plain moment, inside its budget. If that output is
headphone-class (USB or Bluetooth) and a player that was playing in the second
before pauses itself within 3 s of the move, it is resumed once
(`resumeArm`/`toResume`); never to speakers, never a player paused before,
never later. Music stopped when the earbuds dropped although kuwai pauses
nothing (`docs/research/2026-11-30-earbuds-disconnect.md`).

The card enters on the island's own reveal (the content's fade, a 0.92 → 1
scale from the top and an 8 px rise, all from the shape's spring) and leaves
the same way. Swiped up, it is the shape: the island's bottom edge and the
card follow the pointer 1:1, the card fading with the distance; let go past
45 px or flicked up and it goes as Not now does, at the pointer's speed; short
of that it springs home. Esc (with the card's keys) and a click outside are
Not now too.

![Alarm, reminder and timer cards](media/island-alarm-cards.gif)

## Dictation (the pill owns every take)

shuush's pill (`osd/kitsune-hud/KitsuneHud.qml`, its words in `pill.mjs`),
hosted in this shell by `modules/voxtype/VoxtypeHost.qml`, shows every take:
F9 dictation and F10 commands, their endings and their cards. The notch keeps
to ambient status (the time, music, agents, notifications, a recording) and
shows nothing new during a take; afterwards it shows details only when asked:
the dictation panel and history, and "what can I say" (the commands list).
Settings → Dictation words: Ticker (the default) and the other pill styles;
Island moves takes back into the notch (the section below).

- **One pill, more states.** The material never changes (dark tint over blur,
  the light lip, the dark ring and inner hairline, the shade inside the bottom,
  the contact shadow), nor the width tiers or the meter. Every ending is the
  meter gathering into a drawn mark in the ending's colour (check, send,
  back, lock, question, bang) with one line beside it, or the bars lying flat
  for one that only reports; one ending following another redraws only the
  mark. An ending with words or buttons grows one row under the first line,
  the first line staying where it was.
- **Commands:** the writing colour from the first frame (bars, voice glow), the
  words heard as the label, a scan while they are matched, then the result.
  A tap's "Sent · T3 Code" is an ending with no take behind it.
- **Cards:** the question in the warn colour, its buttons (Leave it / Yes, None
  and each numbered option) and how else to answer ("or say yes"). A click
  sends `shuush do answer ASK OPTION` / `leave ASK` with the card's own ids; the
  card stays its whole life and comes back after a take that covered it. While
  buttons show, the surface takes the pointer over them only.
- **The microphone:** a take hearing nothing asks `shuush mic` once: "Your
  microphone isn’t reaching dictation" with the reason in plain words and
  **Open Sound** (the pill writes `kuwai/voxtype-pill-ask`; VoxtypeHost opens
  the Sound centre).
- **From this shell:** `voxtype-pill.json` adds `hide` (the screen is shared: no
  words, names or asks; a numbered card shows its numbers) and `contrast`
  (solid glass). The pill shows on the take's screen (`DictationLive.screen`),
  reads `vox-press` for the first frame (18 ms in the sandbox, Xvfb), and says
  "Stopped · nothing typed" when the daemon goes away mid-take.
- **Where it sits:** `VoxTarget` decides the seat (`voxRing.mjs` `pillSeat`)
  and says it in `voxtype-pill.json` (`seat`, `target.field`):
  - *field*: just above the focused text field, where its hint or status line
    is (a chat app's composer, a browser's chat box), never over it. The box
    is the AT-SPI focused field's (shuush writes `voxtype/field_box.json`, in
    the window's pixels, the moment it finds the field), or, for an app that
    shows no accessibility tree, its composer measured (`COMPOSERS`: T3 Code's,
    grown by the words already in it, so the pill rises with it on the spring).
  - *seam*: centred on the window's bottom edge: a terminal, a field that
    fills most of the window, no room above the field, a box nobody knows.
    Maximised, inside its bottom-right corner.
  - *island*: top centre, just under the island, on the take's screen (`under`:
    each screen's island edge from `Island.reaches` plus `Theme.s2`), only for
    a fullscreen window, a window it can't see or on another monitor, or one
    too small to hold the pill. It sits clear of the island grown and glides
    when the island grows; the ticker stays one line there.
  The seat holds for the take while the window and the field stay (a composer
  growing moves the pill, not its kind); a change glides on `Theme.springSlow`.
  The pill enters where it will stay: while the host is still finding the
  window (`wait`, at most `SEEK_MS`) or an accessible app's field (at most
  `FIELD_WAIT_MS`), or its wish is for an earlier take (`at`), it holds its
  entrance (at most 360 ms), so it never shows at the last seat first. It
  grows out of its anchor (the field's top, the seam, the island's edge) and
  widens about it on the same spring (never a jump). While it shows, the pill writes its rect to
  `kuwai/voxtype-pill-seat.json` (`{monitor, x, y, w, h}`, atomically; where
  it is and where it is going, so it holds through a glide), which the ring
  cuts a gap for and keeps its app tag clear of; the file goes with the pill.
- **What is above what:** the island, its panels, toasts and every other
  kuwai panel are above the pill, the ring and the edge glow. Those three are
  above windows. While their screen shows no fullscreen window, the pill
  (hosted by VoxtypeHost) and the ring are on the Top layer, and the island is
  lifted to Overlay while one of them is mapped on its screen. Over a
  fullscreen window they are on Overlay, and the island keeps its film rules.
  The clipboard shelf, which grows out of the island, stays above the island.
  The decision is in `services/stacking.mjs`. Because they sit on different
  layers, it doesn't matter which surface maps first (Hyprland stacks the
  surfaces on one layer in the order they appeared). The ring and the edge glow
  both cut a gap where the pill sits. Over a fullscreen window the island and
  the ring share Overlay, so the order there is the order they mapped: the
  island lifted by a card, a peek or a take before the ring appeared would be
  under it. There the island publishes its live frame (`Island.filmHoles`),
  and the ring and the edge glow cut it out too, with the pill's clearance.
  The ring steps aside for a panel or the notification centre on its screen
  (the centre's scrim is on Top and was mapped long before the ring).
  `voxtype-pill.json` is written in order (`blockWrites`), so `under` is
  always the island's current edge. `bin/kuwai-shell` makes
  `$XDG_RUNTIME_DIR/voxtype` before the shell starts: a FileView whose folder
  doesn't exist yet never sees its file appear, so a shell that started before
  voxtype saw no take (no ring, no notch) until it was restarted.
  `kuwai-sandbox-session scenario dictation-stack` checks the layers during a
  take (the ring must come), with a panel open, with a peek and with a
  notification, and over a fullscreen window with a card up, where it reads
  the pixels: no ring colour inside the island, and the ring drawn beside it.
- **Switching windows mid-take:** the words go to the window that had focus at
  the key-down, and only while it has focus when they are written; otherwise
  the take is kept ("Kept · the window changed", **Bring it back**). While the
  take runs, `away` in `voxtype-pill.json` (the take's window isn't focused,
  from `focusHistoryID`, looked at again on `activewindowv2`) makes the pill
  say "Listening · back to T3 Code to type". The ring shows which window.
- **A spoken send:** a dictation whose last sentence is only "Send." ("Send
  it.", "Press enter.") is typed without it, then Enter, by the Do key's tap
  rules (shuush's `PP_SPOKEN_SEND`, on by default; never in a field that may
  be private; in a terminal only into an agent's prompt). The pill says
  "Sent · T3 Code", or "Not sent · …" and why.
- **Rehearsed:** `bin/kuwai-rehearse --pill FILE --states` pictures every state
  at text 1x and 2x on one sheet (`tests/ui/pillstates.qml`), including where
  it sits (notch, floating island, a grown island, mid-glide, another screen)
  and the live-words feed (the final pass, a 20-word burst, a queued take).

## Kuu, the desktop companion

Settings > Dictation > Words on screen > Desktop companion controls the
floating character, not the microphone. When enabled, the notch keeps a
small status mark. The original compact character remains available there
when the floating one is off. Regular dictation stays with the chosen pill.

Kuu appears beside the active window during an F10 command or an opt-in
Shuush wake turn. Click Kuu to move to the other side. Right-click to
cancel listening or a spoken reply, or to leave a question unanswered.
**Open** is for a recognized wake destination. **Review** opens the existing
decision card without choosing an answer. Neither travel nor a pose
dispatches an action. Replies use fixed lines only, and mouth movement
follows the lifetime of local playback, not an estimate of speech duration.

The character is made of independently posed transparent sprites. No
window or animation runs between turns. Reduce Motion retains fades only;
battery mode skips continuous character motion. The overlay takes no
keyboard focus and accepts pointer input only on the character and actions.
For keyboard-only repositioning, bind `qs ipc -p /path/to/kuwai/shell call
companion move` to a shortcut. This can only move an already visible Kuu.
It unmaps immediately for private takes, sharing, recording, lock, the
screensaver and sleeping outputs. The compositor excludes it from captures,
so inspect the isolated `companion/` rehearsal scenes for visual changes.

## The fox

A small character that lives in the notch. It says hello from the far side when your
pointer reaches the notch, looks out when something needs you or a long job ended well,
and does not exist otherwise. It never idles, takes a click or
covers text, and it stays in while Kuu, a panel or a card has the island. It is made of
the notch's own colour, so it is black in the dark appearance and white with an ink-dipped
tail in the light one. Rules, research and timings: `docs/design/CHARACTER.md`.

## The notch's budget

Each place says one kind of thing, and says it in one way:

| Where | What it holds | How it asks |
|---|---|---|
| The notch (centre) | The time, or the one live thing that matters now: a password prompt, dictation, a recording, a timer, a meeting, music | A warning or an error arrives once here as a banner, then rests in its capsule |
| Left capsule | What you run: the agents (music and tucked windows sit on this side too) | It glows (orange edge and halo) while one needs your input; one state dot, no count |
| Right capsule | What the system tells you: usage limits, then system warnings (disk full, memory, temperature) and "Restart when ready" | A warning leads its lane in amber or red; a limit says when you're back ("12m") |

- **Done is an acknowledgement, not news.** An agent finishing flashes its own
  capsule green once and is listed in the Agents panel; it never takes the
  centre and never becomes a notification (`Moments.splitOwnsNeeds`). A limit
  hit by an agent goes to the right capsule the same way.
- **The budget.** At rest: one main thing in the notch, and at most two capsules
  a side (`IslandSplit.marks`, from data only: nearing or hovering never changes
  what is out). When a side has more, its second capsule is a stack that turns
  slowly through them (4.5 s, 9 s when urgent; `IslandCarousel.stackDwell`), and
  stops while you hover it, a card shows, the screen is locked or saving, or
  motion is reduced. Dragging it sideways turns it by hand; `Super+H` or a scroll
  goes through everything live ([CAROUSEL.md](design/CAROUSEL.md)).
- **No counts at rest.** No "+N", no "6": the agents show each provider's mark
  once (the three most used, one that needs you always among them), minimised
  windows three icons and a quiet dot. Counts live in the hover card, which
  scrolls past six or seven rows.
- **Swipe up ignores that item only**; it waits in its side's bud
  (`HiddenBud`), whose hover card brings each one back.
- Without the split island, the notch shows at most two small marks beside
  the main thing (privacy dots lead; `IslandRest.markBudget`), and a quiet dot
  says more are held; hovering the island shows them all.

## Usage: unused quota (2026-12-16)

The Usage header leads with providers that are out across all accounts. Next
comes quota about to expire, then partial outages, early exhaustion forecasts
and finally “All agents have room”. A quiet card can show “53% left · resets
09:40” in secondary ink. Existing warnings keep their chip. The rows carry
no extra warning about unused time.

**Which window counts.** The collector and `usage.mjs` use percentage points
from 0 to 100. The flat `Limits.windows` rows carry a fraction for rings.
Pass their raw `window` to the math, or convert a fraction with
`usedPct(value, true)`. Guessing by magnitude would turn 1% into 100%.
Account-wide limits take precedence. With pools alone, compare windows within
the pool with the longest period. Fable and Claude & GPT each have their own
pool. The longest limit lasting at least two days sets the pace. Only a
missing duration calls for the weekly or monthly kind, so Cursor's seven-day
“monthly” window reads as a week.

Under 0.5% used, a known period counts as unstarted during its first 2% or
30 minutes, whichever lasts longer. A missing duration means the reset is
calendar-based. A reserve row shows a dash until first use. When some
accounts have started, the panel lists the untouched accounts together in
one footnote. When all are untouched, each stays visible.

**What could expire.** Subtract the longest wait for any spent limit from
time to reset, with a floor of zero. An unknown reset on a spent limit
blocks the whole period. After ten minutes, divide percentage used by elapsed
time and multiply by usable time. Subtract that forecast from the percentage
left, flooring at zero. Until elapsed time is known and reaches ten minutes,
use a rate of zero. Show expiry only with at least one usable hour and at
least 30 percentage points both left now and projected unused. The horizon
is 12% of the period, bounded to 24–72 hours, or 24 hours for an unknown
duration. A single timer wakes for the next future horizon, between one
second and six hours away. Crossing it never starts a polling loop.

**Use first.** Two accounts must be open. Reserves count but cannot win.
Skip blocked accounts and require at least ten points left now and projected
unused. Start with the earliest reset. Within six hours or 5% of its period,
whichever is longer, prefer the largest projected remainder. The newest
running session with at least 1% used identifies the active account, favouring
sessions below 99.5%. With an active account, suggest another only if it
resets at least a day or 15% of its period earlier, whichever is longer.
The caption explains the gap on hover and disappears on readings over three
hours old or from a closed T3 Code.

**One quiet Moment.** Shared readings with the same name and reset rounded
to ten minutes count once. The logo and remaining ring appear for four
seconds, once per window per period and at most once per provider per local
day. There is no toast, history item, capsule or resting mark. Both limit
alerts and unused quota hints must be enabled. Wait for Moments to arm and
suppress hints while muted, away, fullscreen, past bedtime until 05:00, or
on old readings. A separate `lapse:` record survives ordinary threshold
cleanup. If fewer than five more points were used by reset, count one
ignore for that account. Two consecutive ignores silence its Moments.
A five-point increase clears the streak, including during silence. The
panel keeps showing useful resets throughout.

## Power: one indicator (2026-12-03, plug and moments 2026-12-04)

The charge is one state, read once and drawn one way everywhere.
`services/Battery.qml` reads UPower (its D-Bus signals; nothing polls) and
`services/power.mjs` (`battery`, `settle`) decides what it means; every surface
draws it with `components/BatteryIcon.qml` (placed by
`modules/island/PowerGlyph.qml`, which adds the plug): a drawn battery, iOS 16's
"number inside the battery", not a Phosphor glyph (the owner, 2026-12-04: "how
can we get the Apple look, or the previous one, the one that looked good?").

- **Shape.** A rounded body (`batteryAspect` wide for its height, corners
  `batteryRound` of it), a translucent track (`batteryTrack`), a fill whose
  right edge is cut straight from the body's own rounded shape (so a 5 % fill
  follows the left corners, as on iOS), and a nub a hair away
  (`batteryNubGap`, `batteryNubW`, `batteryNubH`). Every length comes from
  the body's height in whole pixels: `batteryH` (14) in the status row and
  the Power panel, `batteryMomentH` (16) in the notch's moments,
  `batteryCardH` (16) in the plug-in card's tile, each through `Theme.sp`, so
  it grows with Text size and stays on the pixel grid at 1×, 1.2× and 2×.
- **The number inside**, bold, rounded, tabular, centred on the digits' own
  height (not the line's). It is drawn twice, as iOS does: in the ink over the
  track, and in the fill's contrast ink (`Theme.contrastInk`) inside the fill's
  clip, so each digit reads over whichever part it sits on, at any charge.
- **The bolt** sits beside the battery, after the nub, when the number is
  inside: knocking it out of the fill would cut through the digits, and iOS 16
  puts it outside for the same reason. Where the number lives elsewhere (the
  plug-in card, whose ring carries it) the body holds the bolt instead, split
  across fill and track the same way as the digits.

The battery is always the battery; being plugged in adds a small plug before
it, never replaces it (the owner, 2026-12-04: "What became of the battery?").

| State | Glyph | Ink | Number |
|---|---|---|---|
| Charging | green fill, the bolt beside it | green (`positive`) | always |
| Plugged in, not charging (full, or held at a charge limit) | the white fill, and `plug` turned upright (`PLUG_TURN`) before it | white | where the battery is shown anyway |
| On battery | the white fill at the charge | white | where the battery is shown anyway |
| Low (20 %, on battery) | amber fill | amber (`caution`) | where the battery is shown anyway |
| Very low (10 %, on battery) | red fill | red (`critical`) | where the battery is shown anyway |
| No battery (a desktop) | nothing at all | | |

Low and very low are about running out: plugged in at 5 % is plugged in, not
low. The thresholds (`power.mjs` `LOW`, `CRITICAL`) are the ones the
low-battery moment (20 %) and the Alerts banner (10 %) already used; both now
read `Battery`. The words, three or fewer: Charging, Plugged in, Charged, On
battery, Battery low, Battery very low.

**Where it shows, and why.**

- **Lock and login screens:** the top-right corner (`LockCorner` →
  `IslandStatus`), as on a Mac's lock screen. The clock and the glance under it
  are for the time and the day; power is status, and status lives in the corner
  with Wi-Fi and Bluetooth. The login screen draws the same corner: it reads
  UPower over the system bus as its own unprivileged user, so nothing runs as
  root and no user-writable file is read. Only the fill takes the colour; a
  digit over the track stays white and one over the fill takes its contrast
  ink (a green or amber number fell under 2:1 on a bright wallpaper). Plugging
  in while locked fills the battery and counts its number up from empty, and
  pings twice, green while charging, white when it only holds.
- **The island at rest, full:** the battery, its number inside, beside the signal, always (it
  is where the battery has always been).
- **The minimal notch:** no power mark at rest, plugged in, charging or low
  (the owner, 2026-12-04: "Why is the plug shown on the minimal notch?"). Low
  says so as a moment at 20 % and the Alerts banner at 10 %; plugging in and
  out are moments. Nearing or hovering the island brings the full status back.
- **Hover and click (rule 6):** the glyph's tooltip and menu add the time
  ("62 % · Charging · full in 40 min"); the Power panel's header adds the glyph
  and the words.
- **Plugging in** grows a card out of the island (`Moments.plugMoment`,
  `Moments.powerCard`, `modules/island/PowerCard.qml`; the owner, 2026-12-04:
  "Why not the previous one, or something more like Apple?"): a round tile
  with the drawn battery at `batteryCardH`, green with its bolt inside while
  charging (or the upright plug when it only holds), the
  title ("Charging", "Plugged in", "Charged"), "● Connected" in green and
  "Full in …" beside it only when UPower gives a time, and a green ring with
  the charge in tabular figures. It rides the device card's path, so the
  shape grows and shrinks as one body (`Morph`) and the content arrives once
  it fits; then the battery lands once (`springLand`) and the ring and the
  battery's fill rise together from empty to the charge (`springFill`), the
  ring's number counting with them. 2.5 s
  (`PLUG_CARD_MS`), held under the pointer, a click opens Power; unloaded
  after, nothing ticks at rest. A charge you watched finish is the same card,
  "Charged" or "Charge limit reached", once per plug. Text size widens the
  card instead of cutting its words. Reduced motion: the ring is already at
  the charge and the glyph in place; the island's fade alone.
- **Unplugging** stays a quiet island moment (`PowerMoment.qml`, 1.4 s): "On
  battery" or the time left, and the battery with its number inside, fading
  in; the
  status row's battery steps aside while it shows. `Battery.plugNews` fires
  only on a change the adapter keeps for `SETTLE_MS`: never the first reading
  (startup, a shell reload, UPower arriving late), never a flap inside the
  wait, never a battery that goes away; a second change within 20 s only
  updates a card or moment still showing. The moment shows under Do Not
  Disturb and over a fullscreen window with the resting notch; the card goes
  wherever a device card may.
- **Not on the screensaver, the OSD or Controls.** The screensaver is a picture
  to rest on; the OSD answers keys; Controls already opens from the status
  that holds the battery. Each would only repeat it.

**Motion.** The fill glides to a new charge (`glideMs`, not under Reduce
Motion) and its ink eases (`colorMs`): nothing at rest. Adapters report "on power" a
moment before "charging"; a change of kind waits up to `SETTLE_MS` (700 ms) for
the next reading, so plugging in goes straight to the green battery instead of
flashing the plug, and a loose plug flapping inside that wait never moves the
glyph. Charging and a battery that disappears show at once. The plug arrives
and leaves on its own width (`glideMs`) and fade, so the number beside it
slides over instead of jumping.

**Rehearsal.** `qs ipc -p <shell> call test power charging|plugged|full|battery|none PCT`
stages a state without touching the machine (`test clear` puts it back), and
`test plug in|out|done` plays its card or moment; the scenes `lock/power-*`,
`greeter/power-*`, `island/power-minimal-*`, `island/power-full-*`,
`island/power-card-*` and `island/power-moment-unplug*` (with `-midway` frames caught in motion: the ring filling, the unplug arriving) and `power/*`
picture each one.

## Dictation in the island (opt in)

With Settings → Dictation words → Island, a take lives in the island, like a
live activity on a phone, and its words are said in one place only. `services/Dictation.qml` reads the take (logic in
`services/dictation.mjs`), `island/DictationMark` is its two sides,
`island/DictationWords` the words under them, `island/DictationPanel` the
expanded view. Settings → Dictation words: `island` hides
shuush's pill at the bottom of the screen (VoxtypeHost suppresses its surface;
KitsuneHud's own `island` style stays hidden while this shell is alive).

- **Stage:** a free island holds the take; a running meeting keeps its small
  mark (● 12:04) beside it; music steps into its capsule. A notification that
  isn't critical and arrives during the take waits until it is written
  (`Notifs.peekWaits`), then peeks as usual.
- **Split (the island is busy):** whatever the island already shows stays
  where it is: an open panel (never closed for a take, the launcher keeps the
  keyboard), a notification already peeking, a warning, a card, the hello or
  another moment already on stage, a password prompt, the hover view. The take
  buds out of the island's left edge as a capsule of its own
  (`island/DictationSatellite`): the island's black, a hairline edge, the
  capsules' height and radius, the same dot, bars, glyphs and words as in the
  island, the +1. It slides out from under the edge on its own spring while
  the island grows, and back under it as the island frees up, the take
  returning inside; reduced motion fades it. Too little room beside a wide
  panel: it hangs under the island instead. A password prompt or a critical
  message beside it: its edge and halo turn the warn colour. Click opens the
  expanded view (Back returns to the panel you had); right-click cancels.
  The split capsules (IslandSplit) step outward to make room. `stage()` in
  `services/dictationLive.mjs` decides.
- **The first frame:** the dictation keys (F9 down and up, Super+Ctrl+D, Super+
  Ctrl+E, Super+Shift+D) write `$XDG_RUNTIME_DIR/kuwai/vox-press` from
  Hyprland's own Lua before the helper starts; the island shows listening,
  writing or Cancelled from it at once (`guess()`), the take's window and
  screen from Hyprland, and takes the take's id when the daemon answers. A
  guess the daemon doesn't confirm in 1.5 s is dropped. In the sandbox a
  press reaches the screen in 7 to 9 ms (`bin/kuwai-ui-test --case voxpress`).
- **Where:** the screen of the take's window (`target_window`), not the one
  the pointer is on. Locked: a take in flight is cancelled (kept to bring
  back), so its words never reach the lock's field; nothing of it shows. The
  engine stopping mid-take ends it with "Stopped · nothing typed".
- **States:** listening (a breathing dot in the listening colour, five bars from the mic, the clock,
  where it goes: "0:12 T3 Code"); too quiet (orange, three seconds without a
  word); mic muted or sending nothing (a crossed mic); writing (the bars turn
  accent and a light runs through them, "Writing into Kitty"); then the ending,
  held long enough to read: Typed into Kitty ✓, Copied · paste it, Kept · the
  window changed (click to bring it back, `shuush recover`), Private · not
  typed, Cancelled · nothing typed, Didn’t hear anything, one plain sentence
  for a failure. More takes waiting: a small `+1`. Voxtype keeping the mic warm
  after a take: a hollow dot among the privacy dots.
- **Words, never twice:** where the field shows the live words (the fork's
  preedit, `live_in_field`, latched for the whole take) the island shows none.
  Where it can't (terminals, apps without an input method) the island grows down
  into the words, the newest two lines sliding up, then the first line of what
  was typed. A private field (`sensitive_field`, `pp_private`) or a shared
  screen: no words, ever. The ring stays around the target window; its caption
  is gone.
- **Expanded:** click the activity: the full text so far, Cancel and Finish,
  Bring back for a kept take. It never takes the keyboard (`Island.keyless`):
  the words are going into the window you were in. Right-click cancels; Esc
  cancels as before.
- **Reduced motion:** the dot stops breathing, the bars hold a still shape, the
  words don't slide; colour and words still change.
- **One palette:** `Theme.dictation` is the pill's own colours, derived from
  the theme's accent in OKLCH (`shell/config/dictationPalette.mjs`), never typed:
  three stops. **Listening** is the accent's hue with its lightness held to
  0.76–0.86 and its chroma to 0.085–0.15 (a grey accent gets a quiet blue-grey);
  **writing** (and a command) turns 52° towards violet (away from it when the
  accent already sits there), a touch lighter; **private** is a near-neutral of
  the same hue. Both hues step at least 26° clear of done, warn and bad, which
  stay the theme's green, yellow and red. Each stop is lifted until it reads at
  4.5:1 or better on the island, so a new theme never needs a new table. The
  bars' width and gap ride along. The island's dot, bars, marks and words, the
  ring and the edge glow around the window, and shuush's pill when it shows
  (sent in `voxtype-pill.json` as `palette`) all take it.
- **The ring:** says where the words will go. A 2 px stroke round the target
  window's corners (3 px on a light theme, solid 3 px with no glow in high
  contrast). The mode reads at a glance: dictation (F9) is the listening stop,
  listening and writing (dimmer and still while it writes); a command (F10) is
  the writing stop, with one sweep up both sides as it starts and a slower
  breath (120 ms up, 600 ms down against dictation's 30 and 180). Warn when the
  mic is too quiet, the private stop for a private field (no glow, no words),
  done flashed once when the words land. On the charger a glow breathes outside
  it with the voice the pill's meter hears (at most 0.45). The default look on
  the charger is `aurora`: that glow, under a thin waveform riding just outside
  the stroke whose amplitude is the smoothed level, the wave and glow shading a
  little into a companion hue as the voice rises (`edgeTints`: about 30° on for
  dictation, 32° the other way for a command; no lighter than 0.55 on a light
  theme). One motion, the wave; the colour follows the level and never drifts.
  Other looks, `VoxTarget.variant`: `breathe`, the glow alone; `wave`, the
  waveform alone; `ribbon`, a level-driven band along the edge under the pill
  (the bottom middle until the pill writes its seat), the voice entering at its
  middle; `spectrum`, the stroke and glow shading into the companion hue as the
  voice rises, drifting only while you speak. On battery there is no glow, the
  stroke only brightens with the voice, sampled at 10 Hz instead of 25
  (`Idle.battery`). Silence settles to the stroke and draws nothing. Enter is a
  fade with 0.99 to 1 scale on `enterMs`, a colour change crossfades over
  `durBase`, exit is `exitMs`. Reduced motion keeps a still ring and no sweep.
  It shows on a shared screen (it reveals nothing); its words and its tag don't.
- **The edge glow** (`dictationTarget: edge-glow`, one shader, `voxedge.frag`):
  light that lives just inside and outside the window's edge, in three tints
  from `edgeTints` (the stop, its companion, a pale highlight), with three
  looks (`dictationEdgeStyle`). `aurora` (Aurora, the default): a soft bloom
  all round the window whose depth and colour rise with your voice, a little
  mist spilling outside where there is room. `trace` (Line): a hairline that
  ripples into three thin waves along the edge as you speak. `halo` (Wave): a
  calm hairline and a breathing glow under the window and up its sides whose
  edge rises and falls with the level. Transcribing adds one sweep; a light
  theme and high contrast thin the glow and keep the line.
- **The ring's tag:** the app the words go to (its icon, else a dot in the
  ring's colour, and its name, at most `tagMaxW`), standing on the ring's top
  edge at the right corner, else the bottom-right, else the left; always
  outside the window and clear of other windows, the notch (`island.json`) and
  the pill. No room (fullscreen, a window too narrow): no tag.
- **Its first frame:** the ring looks up the window at the take's first frame
  (no wait), shows only once this take's look is back (never the last take's
  box), and keeps its surface made, unmapped, between takes: in the sandbox the
  ring shows 19 to 28 ms after the take starts (it was 82 to 97, or the last
  take's place at once), at a steady 16 to 17 ms a frame.
- **The ring and the pill:** `voxtype-pill.json` gives the pill the window, the
  ring's lines (`target.top`, `target.seam`: the band's centre) and the tag's
  rect (`tag`), all in the monitor's logical pixels. A pill that writes
  `$XDG_RUNTIME_DIR/kuwai/voxtype-pill-seat.json` (`{monitor, x, y, w, h}` while
  it shows) gets a gap cut in the ring under it, and the tag keeps clear of it;
  until it does, the tag keeps clear of a 560 by 96 guess under the notch.
- **The ring's shader:** nothing on it loops, and it isn't mapped between
  takes. Every GLSL variant must compile (`tests/shell/test_shader_portability.py`):
  on NVIDIA's EGL context Qt picks GLSL ES 1.00, where an integer `min()`
  failed and the ring drew nothing from 27 Nov to 30 Nov 2026.
- **Marks:** the dot, the bars and the glyphs grow with Text size; a glyph's
  stroke follows its words (bold beside an ending's semibold words, regular
  beside the live ones); one glyph gives way to the next by a cross-fade
  (opacity, scale 0.25 to 1, a 4 px blur clearing) on the enter and exit
  tokens, from wherever the last one was. The expanded view's headline carries
  the mark on its first line; its buttons are 40 px targets.
- **The Do key (F10):** a tap sends: Enter into the window the last take went
  into, only while that window is still there and still has focus (shuush's
  `do` router decides; the island reads its one-slot `do.json`). In a take it
  finishes the take and sends once the take is typed. Its endings share the
  take's slot and hold: Sent · T3 Code ✓ (done colour, a paper plane), Not sent ·
  window closed, Not sent · focus moved, Not sent · nothing typed (warn colour), Nothing to send yet.
- **A command (F10 held):** shuush's command take; the island shows it in the
  writing colour, never the listening colour, with no bars: the command glyph
  breathing and the words heard so far beside it in secondary text (they show
  nowhere else: a command take never types and has no preedit). On release the
  glyph runs a light through the words while it is matched, then one ending,
  in shuush's terse words: Go to T3 Code ✓, Pressed Enter ✓, Sent · T3 Code
  (the plane), Didn’t catch that with the words heard under it (secondary, a
  question mark: nothing was done), Say a command and three of what can be
  said (nothing heard), Cancelled · nothing done, Not in a terminal or Not
  done · window closed (warn, a no sign). What can't be taken back asks first
  in the warn colour with a raised hand: Close Zen? · tap Do (six seconds;
  tap Do or say confirm, Esc or no leaves it; Which one? · say a number lists
  the windows a name fits). Click for the expanded view: the words, the list
  of what can be said, and the answers as buttons. A private field or a shared
  screen: the action, never the words.
- **Agents by voice (F10 held):** shuush's agent commands, through
  `bin/kuwai-agents` (the Agents panel's own sources and answer paths: the
  kittymux hook file or `kittymux answer`, `kuwai-t3-answer`). While Do is
  held the island's words line names the approval "allow" would answer
  (Claude · kuwai · Run: npm test), or how many wait. Allowed · Run: npm test,
  Told Codex · shuush, Go to Claude · kuwai end like any command; Not done ·
  the request changed (warn) when the ask moved on while you spoke. Allow
  always, and a command that can destroy something, ask in the warn colour
  with the hand and · say yes: a tap on Do never answers an agent. Status:
  "2 need you · 1 working" in the writing colour with a robot, three agents
  under it, the expanded view lists five by the number "agent 3" means.

## Meetings (voxtype's meeting mode)

kuwai is voxtype's meeting view host (`services/Meeting.qml`, logic in
`services/meeting.mjs`). Settings → Dictation & Meetings → Meetings turns it off,
and voxtype's own meeting window comes back.

- **Nothing runs at rest.** The daemon's `meeting_state` file and its runtime
  folder are watched; a reader (`setpriv --pdeathsig KILL -- voxtype meeting
  watch --json --levels`) runs only while a meeting does, and lets go once it
  has ended and its summary has arrived (or 10 minutes later).
- **The live activity** (`island/MeetingMark`): a red dot that breathes, the
  elapsed time, four level bars, and the latest line ("Dana: …", plain text,
  cut to the island's room). Paused: orange pause bars, the bars stop.
  Click: the panel. Right-click: pause or resume.
- **Dictation and a meeting at once:** dictation has the stage (it is what you
  are doing this second); the meeting keeps a small mark (● 12:04) beside the
  status, and the panel says the meeting hears your dictation too. Music steps
  into its capsule for a meeting as it does for dictation.
- **Privacy:** the orange mic dot shows for the whole meeting, paused too; over
  a fullscreen window a single dot (`island/PrivacyOverFilm`, layer
  `kuwai.privacy`, click-through) sits in the top-right corner. While the
  screen is shared, transcript lines are hidden in the island and the panel.
- **The panel** (`island/MeetingPanel`): Now (status, Pause/Resume, Stop, the
  two meters, the consent notice word for word with OK, speakers, the summary
  and action items, the transcript following its end) and Meetings (past ones;
  a meeting opens with Copy, Save as Markdown into Documents/Meetings, and
  Delete, which takes two presses).
- **Offers, never recording:** a calendar event with a call link, from a
  minute before its start to five after, or a call app holding the mic for six
  seconds (`voxtype meeting suggest --dry-run`, only when the daemon doesn't
  prompt itself) brings an alarm-style card: the title, "Record this
  meeting?", Not now · Record. Once per event or call
  (`~/.local/state/kuwai/meeting-offers.json`); never while meetings are off.

Taken from Hex (anomalyco/hex, MIT; ideas only): the offer's words and its
two answers ("Q4 sync detected" · Not now · Record), the newest transcript line
beside the timer in the live capsule rather than a separate window, the
timer in tabular figures after a status dot, a destructive action that takes a
second press, and "Copied" said by the button itself instead of a
toast. Left out: Hex's always-dark dot-scope HUD (the island already is that
surface) and its separate history window (the panel's Meetings section is it).
