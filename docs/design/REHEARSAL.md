# Rehearsal: every panel, in every state, looked at

`bin/kuwai-rehearse` stages each island panel in each of its states in a
private window, takes a picture, measures what is on it, and puts all of it on
one contact sheet with the faults boxed. It is how a change to the shell is
looked at before anyone sees it on a desktop, and how "it looks fine on my
machine" stops being the test.

```sh
bin/kuwai-rehearse                 # all scenes, text at 100 %, 120 % and 200 %
bin/kuwai-rehearse usage calendar  # only those panels
bin/kuwai-rehearse --changed       # only the scenes your branch can move (against the merge-base with main)
bin/kuwai-rehearse --changed HEAD~3 --gate   # against another base, gated
bin/kuwai-rehearse --scale 1.2     # one text size (1, 1.2, 1.5 or 2)
bin/kuwai-rehearse --contrast lock/  # with Increase contrast on, text held to 7:1
bin/kuwai-rehearse light           # the `light` list: those scenes again, light, over black
bin/kuwai-rehearse --gate          # exit 1 on a new fault (run before a promote)
```

## One at a time

The stage silences automatic alerts. A low-battery sample must not start a
timer that covers the next fixture; banner scenes supply their own alerts.

A full run is minutes of software rendering on every core. On 2026-12-03 five
agents ran it at once: eight minutes apiece, a load of 10 to 20, a slow
desktop, agent providers failing their health probe and results made flaky by
the contention. So:

A whole run cuts each text size into runs of about 90 neighbouring scenes and
stages several at once: a third of the cores, less when memory is short
(`--jobs N` to choose). The timed checks (closing, stacks, idle, scroll) wait
until the rest is done, so nothing else moves their numbers. A part's own log is
in `x1/part-2/runtime.log`; its pictures are also in `x1/`.

- **Jobs rehearse what they changed**, with `--changed` or scene prefixes;
  the coordinator runs the full gate once per landing.
- **A slot per run.** Before it stages, a run takes a slot from one of two
  pools: `full` (every scene) or `targeted` (prefixes, `--changed` that picked
  some scenes, `--pill`). Each holds one run unless the owner raises it
  (`KUWAI_REHEARSE_FULL_SLOTS=2`, `KUWAI_REHEARSE_TARGETED_SLOTS=2`, or
  `full = 2` / `targeted = 2` in `~/.config/kuwai/rehearse-slots`). A run that
  finds its pool full waits, saying `waiting for a rehearsal slot (1 running:
  <its out folder>)`; with `--no-wait` it says so and exits 75. Two runs never
  write into one `--out`, whatever their pools. The holders are files in
  `$XDG_RUNTIME_DIR/kuwai/rehearse-slots` (`~/.cache/kw/rehearse-slots`
  without one) naming the pid, its start time and the out folder; a holder
  whose process is gone, or whose pid now belongs to another process, is
  reclaimed by the next run (`lib/rehearse/slot.py`).
- **Low priority.** A run, and every sandbox it starts, runs at nice 10 in the
  idle I/O class, so the desktop stays first.

`--changed [BASE]` diffs the branch, its staged and unstaged changes and its
new files against BASE (default: the merge-base with `main`) and picks the
scenes whose panel depends on a changed file: the panel's file and every file
it names, down the tree (a QML type by its name, a `.mjs` or an asset by its
file name; comments don't count). Another `*Panel.qml` is reached only as a
scene's own panel or through the `Island.panel` a scene sets, so a change to
one panel picks that panel's scenes and the island scenes that open it (Usage:
19 of 586). A changed scene in `scenes.json` picks itself. When a file reaches
everything or the stage itself (`shell/config/`, Theme among it,
`shell/components/ui/`, the strings, the fonts, `tests/ui/`, `lib/rehearse/`,
`bin/kuwai-rehearse`, `bin/kuwai-ui-test`, or the seed every scene shares),
it says which and rehearses every scene (`lib/rehearse/changed.py`).

## A bad scene costs only itself

A scene that can't be staged (a panel that doesn't load, a window that never
opens, a script error, nothing settled in 20 s) is written down as that
scene's fault, `not-staged` with the reason, and the stage goes on with the
next one. A script error (`TypeError`, `ReferenceError`, …) is charged to the
scene on the stage when it was logged (`runtime`). Three things get one more
try in a fresh sandbox (`<pass>/retry/`): a frame never drawn (a 1×1
picture), `scene … expected no window` (the last scene's window had not gone),
and a scene the stage never reached because it stopped. One that comes right
is not a fault: it is printed as `flaky  <scene> | <what went wrong first>
(passed on retry)` and counted in the summary, so it stays in sight. One that
fails again is a fault as usual (`lib/rehearse/runlog.py`).

The stage also keeps the frame still while it is pictured: it never starts a
scene the minute would turn in (the island's clock would roll its digits
mid-picture; `tests/ui/stagepace.mjs`), waits for Settings to take a scene's
values, and takes the picture again (three times at most) when what is on the
frame changed between its facts and its picture. A scene caught mid-change on
purpose (`lateSettle`) is taken once. The capture holder returns the borrowed
items to their original window before destroying its scope. Destroying the
items separately left live bindings reading siblings that were already gone.

`--pixels 2` draws the pictures at twice the pixels (text at 100 %, nothing
judged): it is how the README's tour (`docs/media/tour/`) is made, from the
scenes `updates/tour`, `system/calm`, `launcher/tour`, `settings/shortcuts-tour`
and `media/playing`. A scene's `late` sets are applied once its panel is up, for
a reading a helper the panel starts would overwrite (`system/calm`); a seed
value `"copy:tests/ui/fixtures/x.png"` copies that repository file into the
private home (the sample cover).

It prints one line per fault and the path of `sheet.png`. **Open the sheet.**
A passing gate means nothing measurable is wrong; whether the frame is good is
still a person's call, and the sheet is where that call is made.

It never touches the session: the shell's files are copied into a bubblewrap
sandbox with its own X server (software rendering), an empty home and no
network or session bus. Helpers are stand-ins that exit at once, so a panel
with no scene data shows what it shows on a machine that has nothing yet.
`/proc/meminfo` there is a calm, fixed one: the machine's own memory never
raises a warning into a frame.

Rehearsal is the fast, deterministic static gate (Xvfb, no `WlrLayershell`, no
Hyprland Lua). For interactive and compositor-coupled checks — real layer-shell,
multi-monitor layouts, real pointer/keyboard input, and `hypr/` Lua reloads —
use `bin/kuwai-sandbox-session` (`docs/AGENT-OS.md`). The two tools stay
separate by design.

## What a scene is

`tests/ui/scenes.json`. One panel, one state:

```json
{ "id": "usage/stale", "name": "usage", "panel": "UsagePanel",
  "set": [["Limits", "alive", false], ["Limits", "providers", [ … ]]] }
```

- `set` puts services in the state (`[service, property, value]`, or
  `[service, "call", function, [arguments]]`); it is undone after the frame.
- `kind: "worst"` marks data longer than ordinary (a title that is a whole
  sentence, whatever apps a machine has installed). There, shortening with an
  ellipsis is the right answer; everywhere else it is a fault.
- `props` are the panel's own properties; `"@date:2026-11-18T10:10:00"` pins a date.
- `"@now-300s"`, `"@now+5400000ms"`, `"@now-60iso"` are moments relative to the run.
- `ground` is a seeded picture behind the island (`walls/bright.jpg`,
  `walls/busy.jpg`, `walls/night.jpg`); without it the island stands on white,
  the brightest ground there is.
- `motion: true` stages the scene once more with motion on (text at 100 %),
  judged the same: a swap that stops half-way shows only there
  (`settings/account-after-switch`: a page switched once Settings is up).
- `seed` (top level) are files written into the private home before start;
  `running` are helpers whose stand-in stays up instead of exiting.
- `screen: true` stages a whole screen instead of the island (the lock:
  `"panel": "../lock/LockView"`, props `{"lock": "@lock", "preview": true}`,
  a wallpaper through `["Hyde", "wallpaper", path]`). Its text is judged on
  the real picture, so a light wallpaper is a real test of the lock's plate.
  `hide` lists item types left out of the frame (the lock's clock digits,
  which clock-ground measures on its own).

A scene is not limited to an island panel. `panel` may name any component as
`../lock/LockView`: a full-screen face takes `size` (`[1920, 1080]`) and, for
the lock and login screens, `props: {"lock": "@lock", "preview": true}` with
`fake` overrides for the stand-in session (`password`, `error`, `checking`,
`name`). A dialog scene may give only a width (`[640]`): the panel then keeps its
own height, so a question that doesn't fit shows. `window: true` stages a surface that lives in its own window (the
clipboard shelf, the assistant, the volume and brightness HUD, the toasts): the
sandbox copy of the shell is made mappable without a compositor, the scope is
created, `set` puts services in state (`["Notifs", "at", "items.0.popup", true]`
sets a property of one list entry), `calls` runs a method of the scope once
(`showBrightness`), `after` assigns its properties once it is up (`"@screens"`
is every screen's name, `"@screen"` the first one's, in `calls` too and inside
objects), and the picture is the window's own pixels. `windows` assigns properties of
each window it opens (`sound/island-swipe` holds the island's `pull` at 48 px:
the output prompt caught half-way up a swipe). A window must have an
`id` on the line after `PanelWindow {` to be found. The dictation ring
(`voxring/*`) is staged this way: `calls` feeds `read` what `hyprctl` would
say (a window, maximised, fullscreen) and `after` sets the voice's `peak`.

`steps` play a sequence on a `window: true` scene once it is up, each a
moment after the one before (`wait`, 300 ms by default): `after` assigns
properties of the scope (a dotted name reaches further in,
`"searchField.text": "sd"` types a search), `calls` runs its methods
(`["listView.notches", [3]]` turns the wheel three notches), `keys` presses
keys through the scope's own `key` (`"Right"`, `"Ctrl+End"`) and `set` puts
services in state as `set` does (`["Clipboard", "open", false]` closes it).
The clipboard's `clipboard/shelf-*` scenes are built so: a search typed over
a selection, from the far end, after the wheel, Home and End, a cleared
search, a reopen. Steps run on a panel scene too, and a name that starts
with `~` and a type reaches the first item of that type inside the panel:
`lock/notif-peek` calls `["~LockIsland.stagePeek", ["@notif:0"]]`, which
opens the lock's island on a notification only in a preview (live, a peek
comes only from a notification arriving).

A scene may carry `scales` (a list of text sizes) with a `why` when its surface
does not follow Text size yet. Since the clipboard shelf learned Text size
(2026-12-01) none does, and a test keeps it so.

Every `*Panel.qml` under `shell/modules/island/` must have a scene
(`tests/test_rehearse_gate.py`). A new panel gets at least: what a new machine
shows, ordinary data, and the worst data you can think of. A new state of an
old panel (an error, a stale reading, nothing to show) gets a scene too:
states nobody stages are where the slop lives.

## Caught in motion

A `motion: true` scene that also gives `lateSettle` is caught half-way in its
pass with motion on (`@x1-motion`): its `late` sets start the change, an exit
as a rule (a panel closing, a peek, a card or a moment leaving, the rest going
minimal, held capsules folding), and the picture is taken `lateSettle` ms
later. That frame is judged like a `midway` one, plus one rule of its own,
`cut-moving`: no text at full strength is cut by the shape it sits in. Content
leaves before the shape closes and arrives once it fits; a word cut in half by
a shrinking notch is the bug. In the passes without motion the same scenes
picture where the change lands. They are `island/fold-*`. The moment a frame
is caught depends on the machine's speed, so a rule here holds at any moment
of the change, never at one in particular. To watch a whole change frame by
frame, film it in the session sandbox
(`kuwai-sandbox-session record`, `docs/AGENT-OS.md`).

## What is judged (`lib/rehearse/gate.py`)

Wrong, whoever looks (red on the sheet, fails the gate):

| Rule | The fault |
|---|---|
| `cut-off` | text runs past the panel, its clip, or the side of its scrolling area |
| `cut-moving` | in a motion scene, text at full strength cut by the shape it sits in |
| `on-top` | one text drawn over another |
| `spills` | text wider than the room it was given, neither wrapping nor shortening |
| `shortened` | ordinary content ends in an ellipsis |
| `small-type` | under 10 px at 100 % |
| `unreadable` | under 3:1 against what is really under it (measured on the picture, over the brightest ground a wallpaper can give the island) |
| `small-target` | a click target under 24 px |
| `too-big` | the panel wants more than the island can give (1080 × 600 on a 1080p screen) |
| `insides` | a helper's name, an exit status, `NaN`, `undefined` shown as words (not text set in the code face: a command to copy or a log is shown as code on purpose) |
| `missing-font` | an icon drawn in a font it didn't ask for (stray letters) |
| `chosen-cut` | the item a list has chosen (it says `chosen: true`: the clipboard's selected card) runs past the side of its scrolling area, or into the fade at a side where more lies (its edge and ring fade out and it reads as cut): what is chosen is always shown whole |
| `cut-row` | a scrolling list ends on a line of text cut through its middle at full strength (a list with more that way fades its rows out: `components/ScrollFade`) |
| `hidden` | text that should read (its colour stands off its ground) leaves no stroke on the picture: something opaque is drawn over it (ScrollFade's mask once covered the whole Updates list, and white on that black passed as 21:1) |
| `says-nothing` | fewer than three words on the panel |
| `waits-forever` | loading placeholders beside a message that loading failed |
| `shader` | a `ShaderEffect` on the frame reports an error, or a scene that says `needsShader: true` shows none (`lock/opening`: the lock's portal). Qt leaves a cached shader "uncompiled", so whether each pack compiles for NVIDIA's GLSL ES is `tests/shell/test_shader_portability.py` |
| `scrim` | the dim behind an open dialog is not the panel exactly (bigger, smaller, or missing). A scene that says `open: [method, [arguments]]` calls that method of its panel once it is up (`bluetooth/forget-dialog`, `wifi/forget-dialog`); the frame is then the whole window, dialog included, and what lies under the dim is not judged |

To look at (amber, never fails by itself): `faint` (3:1 to 4.5:1), `empty-band`
(a large stretch of nothing), `many-sizes` (more than six type sizes),
`lopsided` (uneven side insets).

Each rule has a frame it must fault and the same frame put right in
`tests/test_rehearse_gate.py`. A rule that needs an exception gets it from
what the frame says about itself, never from a list of panel names. A surface
that floats over its panel (a `ContextMenu`'s card) says `floats: true`; the
frame records the box it covers, and what lies under it is judged in the
scenes where nothing floats (its own texts and targets are judged as usual).
A text drawn a second time in another ink under a clip, so each part reads
over what it sits on (the number inside `BatteryIcon`, split across the fill
and the track), says `inkTwin: true` on the second copy: it is the same text,
and the first copy, whole and unclipped, is the one judged.
A click target on the screen's top edge (the notch's close strip) says
`screenEdge: true`: the pointer stops at the edge, so only its width is judged.
A light with no words by design (the dictation ring) says `wordless: true`, and
`says-nothing` passes it by. A scene whose point is that nothing shows (an
ordinary message held back over a film) says `"wordless": true` itself, and
`expectWindow` names the window's properties that prove it.
A frame caught half-way through a gesture on purpose (`sound/island-swipe`)
says `"midway": true`: text leaving through an edge and fading with the
distance is the gesture, so `cut-off`, the contrast rules and `says-nothing`
pass it by; what it says, its type size and its targets are judged as usual.

## The island's dialog

A whole run also opens the Bluetooth forget dialog in the real island
(`tests/ui/dialog-scrim.qml`; alone: `bin/kuwai-ui-test --case dialog-scrim
--backend x11 --motion full --output DIR`), as a notch and floating. The dim
(`components/SurfaceScrim`, held by `ConfirmationDialog`) is drawn inside the
island's body in the island's own shape: its box is the drawn shape's while
the panel grows under it, no sampled pixel outside the panel changes when the
dialog opens, the window's overlay draws nothing, and it is gone once the
dialog closes.

## Gestures

A whole run also drives the swipe with a real pointer in the same sandbox
(`tests/ui/gestures.qml`; alone: `bin/kuwai-ui-test --case gestures --backend
x11 --motion full --output DIR`). Each rule of a gesture is a check:

- while the pointer is down the row is the pointer: 20 px of pointer is 20 px
  of row, and the fade is the distance travelled;
- let go short and stopped, it comes home; past 40 % of its width, it leaves;
- a flick leaves from anywhere, and a flick back home keeps it even past the line;
- caught on its way home it is taken from where it was, and stays put while held;
- sent away by a button it leaves from rest: no throw without a hand;
- with reduced motion nothing is left half-way.

Every swipe in the shell is `components/SwipeAway` (the notch's list, the
centre, agents, T3, the lock screen's cards), so these checks cover them all.
The checks were proven by breaking the swipe eight ways and watching each one
fail; when you add a check, break the thing it guards and see it fail first.
Everything else that is pulled is `components/Pull` with a `PullHandler`
(`MeltPull` for a sheet that grows out of the bar), checked in the same run:
1:1, resistance, distance, flick, flick back, Escape, a lost pointer, and caught
on the way in and out. A new drag uses it, never a fixed-length animation.

## The capsules beside the notch

A whole run also lays out the capsules at five widths (`tests/ui/island.qml`;
alone: `bin/kuwai-ui-test --case island --backend x11 --output DIR`). Whatever
is asked for is shown or tucked into the stack, never lost; capsules stay inside
the window and never overlap; each can be hit in its middle, at its edge and a
little below, opens its own panel by click and by Enter, and can be pulled down;
folded away, none of them takes a click.

## Scrolling under a still pointer

A whole run also scrolls System's Overview with the wheel while the pointer
rests on the memory dots (`tests/ui/scroll.qml`; alone: `bin/kuwai-ui-test
--case scroll --backend x11 --motion full --output DIR`). The list moving
under the pointer must not light a part of the bar, nothing in the bar or its
legend may be built again, and the same numbers handed in again must change
nothing. It prints the frame times (`scroll {…}`: average, p50, p95, max in
ms) so a change that slows scrolling shows in the log.

## The lock clock and the wallpaper

Panels bring their own ground (the island's black), so a wallpaper cannot make
their text unreadable. The lock screen's date and clock have none: they sit on
the wallpaper. `shell/modules/lock/ClockGround.qml` reads how bright the
wallpaper is behind the clock and darkens the top of the screen only as much
as it takes to reach 3.5:1 (nothing over a dark picture). A whole rehearsal
stages it over three painted wallpapers (snow, a bright sky, night) and
measures the clock on the real pictures (`tests/ui/clock-ground.qml`).

```sh
bin/kuwai-rehearse --wall ~/Pictures/walls/*.jpg     # each wallpaper: the clock's contrast, alone and shaded
```

`ok`: readable with little or no shade. `bright`: readable, but the top third
has to be darkened by over a third; fine for a personal wallpaper, a poor
choice for a default. `WRONG`: under 3:1 even shaded. `lib/rehearse/wall.py`
is the same rule as the component, for tools that judge wallpapers
(`wall.lock_clock(path)`).

## The clock face on the three screens

The lock, the login and the screensaver draw one clock: the chosen lock face's
(`LockClock`), sized and placed by `lockFaces.mjs` (`clockPx`, `placeOf`), so
going from one to another moves nothing. The lock sets it in `LockFace`, the
other two in `LockStand`. The password block is one component too (`LockEntry`).
The lock and login scenes stage it at 100, 120 and 200 % with the rest of the
run: `lock/glance` (weather and Focus on a bright wallpaper) and
`greeter/bright-wall` (the login over the same bright picture, 1920 x 1080: a
screen scene may carry a `size`). Both read their ground from `ClockGround`,
which samples the wallpaper once and takes its zone from the clock's own box.

The screensaver has `saver/*` scenes as well. `bin/kuwai-ui-test --case saver --backend x11
--text-scale 1|1.2|2 --output DIR` stages `SaverClock` over a painted wallpaper
(`clock-full.png`, `clock-bare.png`, `clock-long.png`) and fails when the face
does not fit the screen.

## The dictation pill

By default the island hosts dictation and the pill stays hidden
(`dictationPill`: `island`); the scenes `dictation/*` stage the real island
(`IslandBar` as a window) in every state of a take, beside music, a meeting
and a waiting notification, and the expanded view (`DictationPanel`). The scenes `dictation/split-*` stage a take
beside a busy island: a panel (Agents, Usage, the launcher), a peek kept from
before the take, a critical one, a warning, an alarm, the hello, a password
prompt, a command, a card asking, private, shared screen and the floating
island. `bin/kuwai-ui-test --case voxpress --backend x11 --motion full` writes
the key's press marker and the daemon's state file from another process and
times the first frame that shows the take, then the frames of the split and
the merge (`VOXPRESS` in its log).
`bin/kuwai-ui-test --case voxhost` stages
`VoxtypeHost` over a fake voxtype UI and proves a changed pill file is drawn
after the take and never during it.

The pill is shuush's (`osd/kitsune-hud/KitsuneHud.qml`), drawn in this shell
by `VoxtypeHost`; how it shows a take is Settings → Dictation → Words on
screen (`dictationPill`, `island` by default; the page offers every value the schema allows), which
`VoxTarget` passes on with the Text size, the target window and the spring
its ring glides on in `$XDG_RUNTIME_DIR/kuwai/voxtype-pill.json`.

```sh
bin/kuwai-rehearse --pill ~/Projects/ai-agents/shussh/osd/kitsune-hud/KitsuneHud.qml --out DIR
bin/kuwai-rehearse --pill …/KitsuneHud.qml --seats   # where it sits, judged
```

`--seats` stages every kind of window (kitty, maximised kitty, T3 Code with a
short and a long take in its composer, T3 maximised, a browser's chat box, a
field at the very top, fullscreen, the window on another monitor) at text 1x
and 2x in `sheet-pill-seats.png`, and fails a cell whose pill is over the
field, in the wrong seat, first shown away from its seat or moved after it
showed (from its track, every frame of the take), or whose tag is not at the
window's top right, is over the window or under the pill.

stages that file (`tests/ui/dictation.qml`, `bin/kuwai-ui-test --case
dictation`) over a painted screen with this shell's own ring and caption, in a
T3-like composer, a terminal, a maximised and a fullscreen window, at seven
moments of a take (quiet, loud, a two-minute take, transcribing, delivered,
cancelled, a mic that sends nothing), text at 1x and 2x. Out come one sheet per
style (`sheet-words.png`, `sheet-ticker.png`, `sheet-status.png`) and
`side-by-side.png` with today's beside them; a cell whose pill lies over the
field says so. `hyprctl` there is a stand-in that answers with the staged
window. Nothing is judged: it is for choosing.

The ticker gets two more sheets (`--ticker` makes only these):
`sheet-ticker-states.png`, at text 1x and 2x, in a composer loud and too
quiet, a window moving mid-take (a frame mid-glide and one settled), a
terminal's long take, a maximised window, transcribing, delivered and
cancelled; and `sheet-ticker-seats.png`, where it sits inside a maximised or
fullscreen window (the centre of the bottom edge, the bottom-left or the
bottom-right corner) over T3 and a maximised terminal. A cell whose pill lies
over the composer or the terminal's prompt says so.

`--states` pictures every state of the pill instead, at text 1x and 2x on one
sheet (`sheet-pill-states.png`; `tests/ui/pillstates.qml`, `bin/kuwai-ui-test
--case pillstates`): listening, the key before the daemon, private, too quiet,
the microphone not reaching dictation (live and as the ending), writing,
queued (+1), every dictation ending, a daemon gone, a command listening, heard,
over an agent asking, matched and done, a tap's Sent, Didn’t catch that, Did
you mean …?, Can’t read it all, what can I say, the yes/no, numbered and "Do it
in …?" cards, a card while the screen is shared, high contrast and reduced
motion. It stages the daemon's and shuush's files in a private runtime
(`do.json`, `outcome.json`, `vox-press`, …) with a stand-in `shuush` for `caps`
and `mic`, and says how long the key took to reach the first frame.

The island scenes `dictation/*` set Dictation words to Island (they rehearse
that choice); `dictation/pill-listening` and `dictation/pill-card` show the
notch staying quiet while the pill has the take, and `island/budget*` the
resting notch's two marks and `+N`.

## A screen recording

A recording made with Reaper reaches the island through
`$XDG_RUNTIME_DIR/reaper/recording.active`, one tab-separated line: id, since
(epoch seconds, may be fractional), target, recorder pid, then paused (0/1),
paused total (ms), the monitor(s) being recorded (connectors, commas between
several; it changes when a take follows the active screen), mode
(display, region, window, follow) and paused since (epoch seconds, 0 while
running). The first four alone still work (`parseReaperRecording`,
`shell/services/clipstate.mjs`). While the shell runs it owns
`$XDG_RUNTIME_DIR/reaper/host-ui`: `kuwai <pid>`, `started <start time of that
pid, in clock ticks, as /proc/<pid>/stat field 22>`, `controls 1|0` (whether
some screen can show the controls now); Reaper hides its own pill while that
names a live shell, and shows it again when `controls` is 0.

The recorder films whole monitors, so a monitor being recorded shows only a
red dot in the island (or stays hidden altogether for Reaper recordings,
including follow-active-screen takes, so the island never enters recorded
pixels); the time, pause and stop sit beside the island on the
other monitors (`RecordSatellite`, seated by `IslandBar` on the right as
dictation's is on the left; which screen shows what is `recordShow`,
`shell/services/recordSeat.mjs`). With one monitor, or a take that follows the
active screen, native recordings bring controls out while the pointer reaches
for the island. Settings (Recording controls, under Screen recording) changes
that for native recordings; Reaper keeps recorded screens clean in every mode.
The scenes `record/*` stage each state: recorded-screen privacy
(`record/here-private`, `record/here-private-music`), the satellite on an
unrecorded screen, paused, saving, a follow switch, one monitor at rest and
reached for, and an hour-long take over two monitors.

The dot is red and breathes while recording, orange and steady while paused,
dim while the take is saved. Music on a recorded monitor keeps showing; with
the island split it moves to its capsule, as it does for a timer. Locking the
session pauses a running take (`lockStep`) and the satellite says "Paused while
locked" in orange until a resume by hand (the satellite or Super+Shift+Alt+Space);
unlocking doesn't resume, and a take paused before the lock keeps its plain
label. Pause and resume call Reaper's `pause` and `resume`, and only when field
five of `recording.active` isn't already the wanted state (`pauseArgs`); a
Reaper without `resume` (it answers exit 2) gets its older `pause`, a toggle,
which that check makes safe.
Scenes: `record/locked-away`, `record/locked-here`, `record/locked-resumed`,
`record/locked-resumed-paused`.

## The known list

`tests/ui/rehearsal-known.txt` holds faults that exist and are not fixed yet.
`--gate` fails on a fault that is not listed and also on a listed one that is
gone, so the list only gets shorter. Today it holds only 200 % text (34 entries): at 100 %
and 120 % nothing is excused (a test keeps it so). A length that holds text is
written `Theme.sp(n)`, which grows with Text size; a bare number there is what
most of that list is made of.

## Looking: the last pass

After the gate, read the sheet as the person who sends back the one wrong
thing. From the references this shell is measured against (Clove, Panacea,
pocket-dots) and from what the first rehearsal found:

1. **What does the eye land on first, and is it the answer?** A panel answers
   one question (how much is left, what needs me, what is playing). The answer
   is the largest or brightest thing; everything else is quieter than it.
2. **One accent per frame.** Colour says state (amber: act soon, red: stopped,
   green: done). Two colours shouting is none.
3. **Empty is a state, not an absence.** It says what is missing and what to
   do, in the panel's own voice, in the place the content would be.
4. **An error sits on the thing that failed**, with its way out beside it, and
   never beside a placeholder that still promises content.
5. **Nothing the program calls itself.** No helper names, exit codes, paths.
6. **Said once.** A fact (how old the reading is, which account) appears in one
   place per frame.
7. **Rows share edges.** Figures line up in columns with tabular numerals;
   insets are the same on both sides; a row's height comes from its text.
8. **It holds at 120 %.** Larger text is a setting people use, not a test mode.

## Island exits and Screen Time

Run `bin/kuwai-ui-test --case island-exit --backend x11 --motion full`
and repeat with `--motion reduced`. Each EXIT_TRACE records the rendered
width and height, requested width and height, hover, proximity, expansion,
compact state and hover suppression. An exit must reach its original resting
size without widening or getting taller along the way. A second check
previews the hidden activity menu, pins and dismisses it, and restores
individual items and the whole list.

Run `bin/kuwai-ui-test --case screen-time --backend x11 --text-scale 2` to
check keyboard paging, a change of rank, app detail, Back and category
filtering against a synthetic 15-app day. Both cases use a private display.

## Screens for hardware testing

For a short set of named scenes, repeat `--screen WIDTHxHEIGHT@SCALE`. The runs share one targeted slot and run in sequence. The scale after @ is the display scale. The separate `--scale` controls text. Use the usual dedicated temporary folder and output path.

```sh
bin/kuwai-rehearse --gate --scale 1 --out "$out" \
  --screen 1366x768@1 --screen 1920x1080@1 --screen 1080x1920@1 \
  --screen 3440x1440@1 --screen 3840x2160@2 --screen 2560x1600@1.6 \
  welcome/first-run island/update-later controls/new-machine settings/hardware
```

Each screen folder has its own sheet. Under `x1` the extra `*.screen.png` shows the panel on a full-size rehearsal background. The gate checks the physical resolution of each full frame, then compares the panel crop in logical pixels with the recorded QML geometry. Both PNGs keep their original resolution. These are isolated Xvfb windows with Qt scaling. Check actual Wayland positioning, scale changes between monitors and physical dock events separately.
