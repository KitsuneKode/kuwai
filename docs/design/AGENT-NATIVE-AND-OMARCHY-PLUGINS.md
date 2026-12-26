# Agent-native controls, kuwai for Omarchy, and the structural work left

Status: a proposal, written 2026-12-15. Nothing in it is built. Every figure
marked *measured* was read from the owner's running session on that date, at
rest, once. Every figure marked *estimate* is unmeasured, and each has a step
below that measures it before work starts.

Three parts, each usable alone:

- [A. Control behaviours and agent inspection](#a-control-behaviours-and-agent-inspection)
- [B. kuwai for Omarchy, as plugins](#b-kuwai-for-omarchy-as-plugins)
- [C. The structural work left](#c-the-structural-work-left)

[SCOPE.md](../SCOPE.md) decides what belongs in kuwai. This file is about how
three things that do belong would be built.

## A. Control behaviours and agent inspection

### What is being borrowed

Vercel's `ui-sdk` separates what a control *does* from how it is drawn. Its
core holds the behaviour once (keyboard movement, focus, dismissal, selection)
and each framework only renders. Four of its rules carry over to QML
unchanged:

1. **One tab stop per group.** A list, a segmented control or a menu takes
   focus once; arrow keys move inside it.
2. **A change carries its reason and can be refused.** Every change reaches
   the owner as a value with details: why it happened, who asked, and a way to
   cancel it.
3. **Every control has a name.** People using a screen reader and agents find
   a control the same way, by its name.
4. **An agent reads and acts through the controls, never through the pointer.**
   A bridge lists the controls with their state and actions, and runs an
   action by name.

kuwai has the first rule in part and the third in part. It has neither the
second nor the fourth.

### Where kuwai is today

| | Today (*measured* in `shell/`) |
|---|---|
| Names | `Accessible.name` 417 times in 162 of 380 QML files |
| Tab stops | `activeFocusOnTab` 163 times; `KeyNavigation` never |
| Keys | 326 `Keys.on…` handlers, most written per panel |
| Shared behaviour | `services/keynav.mjs` with `ListKeys.qml` (arrows, pages, typeahead), `PanelKeys.qml` with `KeyPath.qml` (Tab order, scrolling), `FocusRing.qml`, `FocusGrabber.qml` |
| Change signals | Bare: `Toggle.toggled()`, `Segmented.picked(id)`. No reason, no source, no refusal |
| Inspection | `session.v1` publishes which panel is open, not what is in it. `TestHook.qml` stages scenes; it cannot list or press a control |

So the keyboard layer is half shared and half hand-written, and nothing can
answer "what controls are on screen and what can I do with them".

### A1. Behaviours live in `.mjs`, binders in QML

The split kuwai already uses for `keynav.mjs` becomes the rule. A behaviour is
a pure module with bun tests; a QML binder is thin and holds no decisions.

| Behaviour | Pure module | QML binder | Notes |
|---|---|---|---|
| Roving focus | `services/keynav.mjs` (exists) | `ListKeys.qml` (exists) | Add: disabled items are skipped, not removed; Home and End; right-to-left flips the horizontal axis; grids move by row and column |
| Focus recovery | `services/focusRecovery.mjs` (new) | in `ListKeys.qml` | When the focused row is removed, focus moves to the next row, then the previous, then the group. Today it falls to the panel |
| Dismissal | `services/dismiss.mjs` (new) | `Dismissable.qml` (new) | See A2 |
| Controlled value | `services/change.mjs` (new) | used by every control | See A3 |
| Typeahead | `services/keynav.mjs` (exists) | `ListKeys.qml` (exists) | Unchanged |

The rule for a group: the container has `activeFocusOnTab: true` and its
children do not. `ListKeys` owns `current`; the child at `current` shows the
`FocusRing`. A panel never writes its own arrow-key handler. Each panel
converted this way deletes handlers; the count of `Keys.on…` lines should go
down, and a ratchet (A5) keeps it from going back up.

### A2. Dismissal is one stack

Menus, popovers, the notch menu, confirmation dialogs and panels each decide
for themselves what Escape and an outside press do. That is why Escape
sometimes closes two things and sometimes none.

`dismiss.mjs` keeps a stack of open layers. Each entry has an id, its owner,
and which of these may close it: `escape`, `outside`, `focus-out`.

- Escape goes to the top entry only. If that entry declines (a field that
  clears itself first), nothing below hears it.
- An outside press closes the top entry, and the press is not passed on to
  what is underneath, unless the entry says `passThrough`.
- Closing returns focus to whatever had it when the layer opened. If that item
  is gone, focus goes to the layer's owner.
- Every close reports a reason: `escape`, `outside`, `focus-out`, `select`,
  `program`.

`Dismissable.qml` is the binder: it registers on open, unregisters on close,
and exposes `requestClose(reason)`. On Wayland "outside" has two cases, both
of which already exist in kuwai and both of which now go through the stack: a
press on the layer's own scrim, and losing the keyboard grab.

### A3. A change has a reason, a source, and can be refused

QML signals return nothing, so refusal uses a details object the control
passes and reads back:

```qml
signal changeRequested(var value, var details)

function request(value, reason, source) {
    const details = Change.details(reason, source);
    changeRequested(value, details);
    if (!details.cancelled) commit(value);
    return !details.cancelled;
}
```

- `reason` is one of `press`, `key`, `drag`, `wheel`, `typeahead`, `select`,
  `escape`, `outside`, `program`.
- `source` is `person`, `agent` or `ipc`.
- `details.cancel()` refuses the change. The control keeps its old value.

A control is *controlled* when its owner binds its value (`on: Settings.x`)
and commits in the handler, and *uncontrolled* when it keeps its own. Both
fire `changeRequested` first.

The existing signals stay and fire after the commit, so no caller breaks.
Conversion is per component, not per call site: `Toggle`, `Slider`,
`Segmented`, `WheelPicker`, `ui/Button`, `ui/Field`, `ui/SearchField`,
`ListRow`, `SettingsRow`.

The point of `source` is that a guard written once holds for everyone. A
handler that refuses a change for a person refuses it for an agent too. A
check that lives in a click handler is skipped by anything that does not
click.

### A4. Agents see controls through a registry

`shell/services/Controls.qml`, a singleton. A control registers when it is
created and unregisters when destroyed, so the registry holds only what is
loaded. Each entry:

```json
{ "ref": "settings/bar/show-seconds", "panel": "settings", "role": "switch",
  "name": "Show seconds", "value": true, "enabled": true,
  "actions": ["toggle"], "confirm": "", "secret": false }
```

- `name` is `Accessible.name`. One string serves the screen reader and the
  agent.
- `ref` is stable across runs: panel, group, then a slug of the name. Never an
  index.
- A control with no name is not listed, and A5 fails the build for it.

Three marks, set as properties on the control:

| Property | Meaning |
|---|---|
| `agentConfirm: "Deletes this theme and its wallpapers"` | A person must approve. The sentence is shown to them, so it is written for them |
| `agentSecret: true` | An agent may set the value and never read it. Always true for password and one-time-code fields |
| `agentHidden: true` | Not listed at all |

Two surfaces never register anything: the lock screen, and the password prompt
(`shell-auth/`, where `bin/kuwai` already refuses an `IpcHandler`). An agent
cannot reach them by mistake.

**Reaching the registry.** The executor checks five actions in `lib/kuwai_act_catalog.py`.

| Action | Tier | What it does |
|---|---|---|
| `ui.snapshot` | 0, read | Lists entries for the open panel. Names that came from outside the shell (a notification's title, a window's) are wrapped `{"untrusted": true}`, as `desk.v1` does for window titles |
| `ui.query` | 0, read | Filters registered controls by name or ref |
| `ui.set` | 2 | Calls `request(value, "program", "agent")` on one entry |
| `ui.press` | 2 | Calls a named action on one entry |
| `ui.act` | 2 | Runs up to 12 registered actions in order after approval |

[ACT.md](../ACT.md) describes the confirmation card and lease checks. Agents can
read controls with `desk_ui` and request changes with `desk_ui_act`. Opening a
keyboard panel still belongs to the owner. The approval buttons stay outside
the registry.

### A5. Proving it

Three levels, cheapest first.

1. **Pure tests (bun).** Each behaviour module gets a table test. Each
   statechart under `docs/states/` gets a walk: every state against every
   event, checked against the transition the chart names. A state the walk
   cannot reach, or an event with no row, fails. This is the `pstack`
   statechart method (a model of the states, the invariants that must hold,
   the paths that break them) applied to the charts kuwai already has
   (`agents.md`, `idle.md`, `login-handoff.md`); `dismiss.mjs` gets a chart
   of its own.
2. **The agent test, per panel.** Runs in `bin/kuwai-sandbox-session`, never
   the live session. For each panel: open it, take `ui.snapshot`, and assert
   that every entry has a name, that names are unique within the panel, that
   every control the panel's scene lists is present, and that one action per
   control runs and reaches the handler with `source: "agent"`. For each
   `agentConfirm` control: refused without approval, runs with it.
3. **A ratchet.** `bin/kuwai-a11y --check`, built like the tokens and comments
   ratchets, with a baseline that only goes down. It counts interactive items
   (`TapHandler`, `MouseArea` with a click, `activeFocusOnTab`) that have no
   `Accessible.name`, and `Keys.on…` handlers outside the binders.

Rehearsal is unchanged. A converted panel should produce the same pictures.

### A6. Order of work

1. `change.mjs` with tests; convert `Toggle`, `Segmented`, `Slider`. No panel
   changes.
2. `Controls.qml`, a `test controls` call on `TestHook`, and the agent test
   for Settings, which is built almost entirely from those three components.
3. `kuwai-a11y` with today's counts as the baseline.
4. `dismiss.mjs` and `Dismissable.qml`; convert the context menu, the notch
   menu and the confirmation dialog.
5. Finish `keynav.mjs` (disabled, Home and End, right-to-left, recovery);
   convert panels one at a time, deleting their handlers.
6. `ui.snapshot` in the catalog and `desk_ui` in MCP.
7. `ui.set` and `ui.press`, with confirmation cards.

Steps 1 to 3 are a few days and risk nothing on screen. Step 5 is the long
one and can stop at any panel.

## B. kuwai for Omarchy, as plugins

### What Omarchy 4 offers

Read from the Omarchy checkout at `4.0.0.alpha` (commit `32bc11cea`). It is an
alpha; check each point again before building on it.

- The Omarchy desktop is one Quickshell process, `omarchy-shell`. The bar, the
  panels, the lock, the polkit prompt and the notification server are plugins
  inside it.
- A plugin is a git repository with a `manifest.json` at its root:
  `schemaVersion: 1`, `id`, `name`, `version`, `kinds`, `entryPoints`.
- Kinds: `bar-widget`, `bar` (a whole bar; exactly one is active, named by
  `bar.id` in `~/.config/omarchy/shell.json`), `panel`, `overlay`, `menu`,
  `service`. A plugin may declare several.
- `omarchy plugin add <git-url> --enable` clones into
  `~/.config/omarchy/plugins/<id>/`, validates, and enables. It runs no
  install hook and never asks for root. `omarchy plugin validate <dir>` runs
  the same checks: required fields, an id outside the reserved `omarchy.`
  namespace, entry points that are relative paths to files that exist, one
  entry point per kind, and **no symlinks anywhere in the folder**.
- Third-party plugins get a limited interface. A replacement bar receives
  copies of the bar configuration and the widget catalogue, and narrow proxies
  for the services the built-in widgets use. It cannot obtain another plugin's
  live service, and authentication services are kept out of reach.
- A third-party bar that fails to load is replaced by the built-in
  `omarchy.bar`. A broken kuwai plugin leaves a working desktop.

### What this is, and what it is not

[OMARCHY.md](../OMARCHY.md) describes the overlay: kuwai replaces Omarchy's
shell, turns off Omarchy's default keys and gestures, and owns the lock, idle,
notifications and the polkit prompt. That stays, for people who want all of
kuwai.

The plugins are the opposite trade. Omarchy stays whole and kuwai adds three
pieces to it:

| Stays Omarchy's | Reason |
|---|---|
| Lock screen and PAM | `omarchy.lock` holds the session lock. A second locker is how sessions get stuck |
| Login screen, boot, updates | Unchanged from the overlay |
| Keybindings and gestures | The plugins ship no `hypr/` files and set nothing in Hyprland. The overlay's `omarchy_default_bindings = false` is never applied |
| Notification server | One program owns `org.freedesktop.Notifications`, and it is `omarchy.notifications` |
| Idle, polkit prompt, OSD, menu | Omarchy's own plugins |

One consequence to accept before starting: under Omarchy the island shows **no
toasts and no notification centre**. A replacement bar cannot read another
plugin's service, so it cannot see Omarchy's notifications. Omarchy's own
toasts keep appearing where Omarchy puts them.

### The three plugins

| id | kinds | What it is | Works in Omarchy's own bar |
|---|---|---|---|
| `kuwai.agent-capsules` | `bar-widget`, `service` | The capsule that shows which agents are working and which wait for an answer, from `Agents`, `Kittymux` and `T3Code` | Yes |
| `kuwai.dictation-pill` | `panel`, `service`, `keepLoaded: true` | The dictation pill: listening, thinking, the take, its ending. Follows voxtype's state file | Yes |
| `kuwai.island` | `bar` | The island at rest, hover, the split, media, clock, workspaces, system marks | It replaces that bar |

Omarchy ships `omarchy.agents`, a panel of usage, limits and balances.
`kuwai.agent-capsules` does not repeat it: it shows live sessions and which
one needs you. The two sit side by side.

The order is smallest first. Capsules and the pill are useful in Omarchy's own
bar and touch little of kuwai's shell. The island is the large one and is
built last, on what the first two prove.

### The engineering problems, in the order they bite

**1. Imports.** Every kuwai QML file says `import qs.config`, `qs.services` or
`qs.components`. Inside `omarchy-shell`, `qs` is Omarchy's tree (`qs.Commons`,
`qs.Ui`), so those imports find the wrong files or none. A plugin's QML must
import its own files by relative path.

**2. Singletons.** kuwai's services are `pragma Singleton` files reached by
bare name (`Theme`, `Island`, `Media`). Whether Quickshell registers a
singleton found through a relative directory import inside a plugin folder is
**not verified**. It is the first thing the spike answers. If it does not,
each plugin's services become one `service` entry point that the plugin's
other entry points look up through the host, which is how Omarchy's own
plugins share state.

**3. One source, exported.** The plugins are not a fork. An exporter writes
each plugin's repository from this one:

- it takes a list of files per plugin and follows their imports;
- it rewrites `qs.*` imports to relative ones;
- it copies `Theme.qml`, the components, the `.mjs` modules, the compiled
  shaders and the fonts that plugin needs, as real files (no symlinks);
- it writes `manifest.json` with `"license": "GPL-3.0-or-later"`;
- it runs `omarchy plugin validate` and fails if that fails.

The exporter and the per-plugin lists live in a top-level `plugins/omarchy/`.
`bin/kuwai-omarchy-ratchet` scans `shell`, `hypr`, `bin`, `lib` and the
installer, and does not scan `plugins/`, so plugin code that names Omarchy
does not move the fence. A file under `bin/` would.

**4. Theme.** Omarchy pushes its colours to plugins through its palette
singleton and `shell.toml`. The exported `Theme.qml` reads kuwai's own
defaults and takes colours from the host when it is given them: the same
one-way rule as `follow-omarchy` in the overlay. Text size follows Omarchy's
setting.

**5. Helpers.** A plugin cannot run an install step, so it cannot depend on
`kuwai` being installed. Whatever a plugin runs, it carries in its own folder.

- The pill reads voxtype's state file and needs nothing else.
- Capsules watch one file, `desktop-agents.json`, which `kuwai-agent-hook`
  writes when an agent's hook calls it. The plugin ships that one script. The
  person still has to point each agent's hooks at it, by hand: the README
  gives the line for each agent, and the capsule says so when the file is
  missing.
- Anything in the island that needs another helper is left out of its first
  version, and listed in its README as left out.

**6. The bar contract.** The host injects `shell`, `manifest`, `barConfig`,
`pluginRegistry` and `barWidgetRegistry` into a bar's entry point, and other
plugins ask the host how thick the bar is on each screen so notifications
clear it. Read `shell/plugins/bar/Bar.qml` and
`shell/services/PluginRegistry.qml` in the Omarchy tree for the exact
properties before writing `kuwai.island`'s entry point. Do not guess them.

**7. Cost.** kuwai's rule of 0 % CPU at rest applies inside someone else's
process too, and there kuwai's `kuwai check` does not run. Each plugin's README
states its measured cost on stock Omarchy: private memory added to
`omarchy-shell`, and CPU at rest.

### A rejected shape

A thin plugin that starts kuwai's own shell as a second process would avoid
problems 1 to 4. It is rejected: it needs kuwai installed separately, which is
not `omarchy plugin add`; it runs a second Quickshell at roughly the cost of
the first; and two bars would fight for the same edge.

### Phases

| Phase | Work | Done when |
|---|---|---|
| 0. Spike | A bar-widget of one file plus one singleton, relative imports only, loaded on stock Omarchy in a VM | Problem 2 has an answer, written here |
| 1. Exporter | `plugins/omarchy/export` and its tests, on fixtures | The output passes `omarchy plugin validate`; no `qs.config`, `qs.services` or symlink in it |
| 2. `kuwai.agent-capsules` | Exported, installed with `omarchy plugin add` in the VM | Shows a working and a waiting agent in Omarchy's bar; disabling it leaves nothing running |
| 3. `kuwai.dictation-pill` | Same | A full take shows start to end; Omarchy's lock and keys behave as before |
| 4. `kuwai.island` | The island's rest, hover and split without notifications | Selecting it replaces the bar; removing the folder brings `omarchy.bar` back |
| 5. Publish | Three public repositories, listed at plugins.omarchy.org | Owner's decision |

The VM images for the Omarchy lab were deleted on 2026-12-05; the scripts
remain. Phase 0 starts by rebuilding one.

### Open questions for the owner

1. Is an island with no notifications worth shipping, or does `kuwai.island`
   wait until Omarchy lets a bar read notifications?
2. Loading GPL-3.0-or-later QML into Omarchy's MIT shell happens on the
   user's machine, and kuwai distributes only its own files. Confirm you are
   content with that before publishing.
3. Who answers issues on three more repositories.

## C. The structural work left

### What was measured

*Measured* on the owner's session, 2026-12-15, at rest, one reading. PSS
counts each shared page once across the processes sharing it, so these add up.

| What | PSS | Share |
|---|---|---|
| The shell process (`qs`); 346 MiB of it private (`Pss_Anon`) | 438 MiB | 68 % |
| Its helpers in `kuwai-shell.service` (12 processes) | 110–131 MiB | about 19 % |
| `kuwai-auth.service`, the password prompt | 49 MiB | 8 % |
| `kuwai-feeds`, `kuwai-screentime`, `kuwai-sleepguard` units | 26 MiB | 4 % |
| **All kuwai units** | **about 645 MiB** | |

Inside those totals, the long-running interpreters:

| Process | PSS |
|---|---|
| `kuwai-usage --watch` (bun) | 49 MiB |
| `brightness.py --serve` | 19 MiB |
| `kuwai-feeds` | 18 MiB |
| `kuwai-bt-agent` (6 MiB since 2026-12-26, without PyGObject) | 16 MiB |
| `kuwai-inhibit` (6 MiB since 2026-12-25, without PyGObject) | 15 MiB |
| `kuwai-auth-ctl` (two processes: `serve`, `watch`; since 2026-12-26 only while something asks) | 12 MiB |
| `kuwai-screentime watch` | 5 MiB |
| `kuwai-power-watch` | 4 MiB |
| **Seven Python programs, eight processes** | **89 MiB** |

Read this before the three items. Together, the Python helpers and the
password prompt are about 132 MiB of 645: a fifth. **The first two items below
cannot recover more than about 100 MiB, around 15 % of the desktop, even if
every helper were merged. With the merges recommended here it is about 60.**
Two thirds of the memory is the shell process, and only the third item
reaches it. One bun process, `kuwai-usage`, is larger than any
Python helper and is not on the list at all; it is added as C4.

The gains from C1 and C2 that are not memory are real: fewer processes to
start, supervise and explain in `kuwai check`, and one D-Bus connection instead
of several.

### C1. One helper daemon in place of several

**Not all seven.** The helpers differ in whom they trust and how long they
live, and merging across either line trades a small saving for a real
weakness:

| Helper | Lives | Merge? |
|---|---|---|
| `kuwai-inhibit` | With the shell (`pdeathsig`) | Yes |
| `kuwai-power-watch` | With the shell | Yes |
| `brightness.py --serve` | With the shell | Yes, on a thread: monitor control over I²C blocks |
| `kuwai-screentime watch` | Its own unit, outlives the shell on purpose | Only if the daemon is a unit too |
| `kuwai-feeds` | Its own unit; talks to the network with tokens | No. A parser crash on someone's mail must not drop the sleep inhibitor |
| `kuwai-bt-agent` | With the shell; `python3 -I`; sees pairing PINs | No |
| `kuwai-auth-ctl` | `python3 -I`, run from root's pinned copy; on the password path | No. It is deliberately code the user's account cannot change |

So the daemon, `kuwai-helperd`, takes three or four helpers: 43 MiB today
across four processes.

Design:

- One Python process, its own user unit, `Restart=on-failure`. It is a unit
  rather than a child of the shell because Screen Time must outlive the shell.
- One socket, `$XDG_RUNTIME_DIR/kuwai/helperd.sock`, mode 0600, peer checked
  with `SO_PEERCRED`, as `kuwai-auth-ctl` does today. JSON lines: a client
  sends `{"sub": "power"}` and receives that module's events.
- Each module is a supervised task. An exception restarts that module and no
  other.
- The shell reads with Quickshell's `Socket` in place of a `Process` and its
  stdout. The inhibitor's rule changes shape: today the helper dies with the
  shell and the inhibit dies with it; in a daemon, the inhibit is released
  when the shell's connection closes. **That behaviour must be proved by a
  test before anything else is moved**, because a held inhibit that outlives
  the shell keeps the machine awake.
- `kuwai check`'s list of expected children shrinks, and gains one unit.

Gate: build the daemon with all its modules imported and nothing wired up,
and measure it. *Estimate*: 25–30 MiB, a saving of 13–18 MiB. **If the
measured saving is under 15 MiB, do not do C1.** The supervision is worth
having, and it is not worth a rewrite of four working helpers by itself.

**Measured on 2026-12-26: not done.** `kuwai-inhibit` (5.9), `kuwai-power-watch`
(3.7) and `brightness.py` (17.9) would share about 8 MB in one process, half of
the gate. Speaking D-Bus without PyGObject gave more and left every helper on
its own: `kuwai-inhibit` 15 → 6, `kuwai-feeds` 20 → 11, `kuwai-bt-agent`
16.5 → 6.

### C2. The password prompt, loaded on demand

Today `kuwai-auth.service` keeps a whole Quickshell running (software
rendered, 49 MiB *measured*) for a dialog most people see a few times a day.

A polkit agent cannot be started on demand: it must be a running process that
registered itself for the session. So "on demand" means a small agent stays
resident and the QML is started for each request.

Design:

- A resident agent that implements polkit's agent interface and registers for
  the session. On a request it starts the prompt (`qs -p shell-auth`) and
  exits it when the request ends.
- The agent is either a small C program on `libpolkit-agent-1` (*estimate*:
  2–3 MiB) or Python with GObject introspection (*estimate*: 20–25 MiB, which
  saves only half).
- The agent holds the polkit session. The prompt collects the password and
  hands it to the agent over a pipe it inherited when it was started. No
  named socket, nothing on disk.

What makes this the riskiest of the three:

1. **The password crosses a process boundary it does not cross today.**
   Quickshell's `PolkitAgent` keeps it inside one process. `bin/kuwai` refuses
   any `Socket`, `IpcHandler` or `execDetached` in `shell-auth/`; that list
   needs one narrow exception, reviewed as a security change.
2. **A compiled program joins root's pinned copy.** `kuwai auth pin` copies
   plain files today. A C agent means a build step and a binary to verify.
3. **The first prompt is slower.** Cold start of the prompt is unmeasured.

Gate: measure cold start to first frame of `qs -p shell-auth` with the
software renderer, in a sandbox session. **Over 400 ms, do not do C2**: a
password prompt that arrives late gets typed into the window behind it.
Under it, the change goes through a written security review first. The most
it saves is about 45 MiB.

**Measured on 2026-12-26: built, tested and dropped.** A resident agent of 8 MB
in Python worked, but on a busy computer the prompt came 440 to 1630 ms after
the request, 700 in the middle. The resident window needs 40 to 260 ms there.
An empty Quickshell alone takes 110 ms of processor time and its first window
100 more, so no agent gets it under the gate. Instead the two status helpers
run only while something asks (6 MB each), and a prompt that has been used
starts afresh behind the lock screen, which gives back about 15 MB.

### C3. Taking apart the three largest files

| File | Lines | `readonly property` | Functions | Timers | Test files that read it |
|---|---|---|---|---|---|
| `IslandSplit.qml` | 2,244 | 163 | 54 | 11 | 17 |
| `IslandBar.qml` | 2,073 | 157 | 61 | 16 | 30 |
| `SettingsPanel.qml` | 1,883 | 31 | 17 | 5 | 14 |

This is the only item that reaches the 438 MiB. It does not shrink it by
itself. It is what makes loading less of the shell possible, and it makes
these files safe to change.

The last column is the real cost. kuwai's tests pin exact lines of these
files (`IslandBar` is quoted in 282 test lines). Moving a line breaks the
test that quotes it. So each step moves code **and** its tests in one commit,
and a step that cannot keep its tests meaningful is not taken.

**`SettingsPanel.qml` first.** It is the easy one and the model for the rest.
It holds 21 pages as `Component` blocks in one file, chosen by one `Loader`.

1. Each page becomes a file: `shell/modules/settings/BarPage.qml`, and so on.
2. The `Loader` takes a `source` from a table of page id to file.
3. The panel keeps the sidebar, search and page transition: about 400 lines.
4. Tests move from "the panel contains this line" to "this page contains this
   line". The page list itself gets one test: every id has a file.

Each page is one small commit and one rehearsal run (`kuwai-rehearse settings`).
Use files, not inline `component` blocks: a new inline component has failed
the live reload before.

**`IslandBar.qml` and `IslandSplit.qml`.** In this order, stopping whenever
the next step stops paying:

1. **Logic out to `.mjs`.** The pattern exists (`state.mjs`, `islandMorph.mjs`,
   `islandGestures.mjs`). Most of the 115 functions and many derived
   properties are decisions: which activity wins, whether the bar is at rest,
   what the hover shows. Each becomes a pure function with a table test, and
   the QML property becomes one call. Text-pinned tests are replaced by
   behaviour tests, which is an improvement in itself.
2. **One "is anyone looking" source.** These two files spell
   the three flags (`Saver.showing`, `Saver.locked`, `Saver.screensOff`)
   together thirteen times.
   `Saver.sessionAway` now exists; they bind to it.
3. **Leaf surfaces out to files behind `LazyLoader`.** The music pill, the
   agents ring, the dictation stage, the notch menu: each is on screen only
   sometimes, and each can be a file that is not loaded until it is.
4. **What is left** is a composition root: which parts exist, where, and what
   each is given. Target under 700 lines each.

Gate for step 3: memory is measured per scenario before and after (rest,
music playing, agents working, dictating), with the shell's allocator in mind:
private memory alone hides what was swapped out. A step that does not move a
scenario's number is kept only if it made the file easier to change.

These two files are being edited by other work now. C3 for them starts when
that lands, and `SettingsPanel.qml` can start at once.

### C4. Not on the list: the usage watcher

`kuwai-usage --watch` is a bun process at 49 MiB *measured*, the largest
helper kuwai runs, held open to follow agents' usage files. A watcher that
only tails files does not need a JavaScript runtime resident. Rewriting it as
a module of `kuwai-helperd`, or running it only while a surface that shows
usage is open, is *estimated* to save more than C1 does. Measure and decide
it together with C1.

### Order

1. C3 for `SettingsPanel.qml`. No gate, no risk to the session's cost.
2. Measure: the daemon prototype (C1), the usage watcher's alternatives (C4),
   the prompt's cold start (C2). One day, and it decides three items.
3. C4, then C1, if their numbers pass.
4. C3 for the island files, once they are free.
5. C2 last, and only with a security review.
