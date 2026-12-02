# Surfaces: does each one earn its place?

- **Commit**: 69606e03 (branch `t3/kuwai-surface-motion-audit`)
- **Scope**: every surface in `shell/`, read-only. Pictured with
  `TMPDIR=/var/tmp/kw-surf bin/kuwai-rehearse --scale 1 agents/typical agents/provider-health island/agents-hover island/usage-hover island/notch-menu controls/new-machine`
  (sheet: `/var/tmp/kw-surf/out/sheet.png`, 7 frames, 0 faults).
- **Owned elsewhere** (read, not planned against): `IslandBar.qml`, `IslandRest.qml`,
  `IslandSplit.qml` (and its `islandCarousel.mjs`), the launcher's process/port modes,
  `ClipboardPanel.qml` + `clipboard/*`, `QuickLook.qml`. Where a duplicate's fix lands in one of
  those, it says "→ island job".

The rule this audit applies: **one owner per job.** Every other place that shows the same
information either disappears, or becomes a *door* to the owner: a mark, a count or a
one-line link, never a second copy of the content or of its actions.

---

## 1. Ranked findings (by impact on daily use)

| # | Impact | Finding | Owner | What the others become |
|---|---|---|---|---|
| 1 | High | **Settings, Sweep and What's New stay at 40 % opacity after a page/tab switch.** This is a broken Spring kick, not a duplicate. It's listed first because it is the worst thing a daily user meets. | n/a | Motion plan **001** |
| 2 | High | **Working agents are drawn as if they need you.** `AmbientGlow` in Claude's brand `#d97757` at 0.85 strength, breathing, on every working row | Orange = needs you (DESIGN) | Working rows: no glow, a neutral dot. Motion plan **003** |
| 3 | High | **Agents shown in 6 places** (capsule, capsule hover card, glance, Agents panel, moments, notification centre) | **Agents panel** (list + answers); capsule = the mark | See §3.1 |
| 4 | High | **Provider sign-in trouble shown twice, as raw setup text** (Agents footer, Usage header button) | **Usage panel** | Agents footer line removed |
| 5 | Medium | **Usage shown in 8 places** (hover rings ×2, hover usage icon, limits capsule + card, SysMarks limit mark, moments, Usage panel, Agents footer budget) | **Usage panel** | See §3.2 |
| 6 | Medium | **Cleanup ⊃ Sweep: tabs inside tabs, "Idle projects" twice, disk space twice** | **Cleanup** | Sweep's own Projects · Space strip goes; Space rows fold into Caches |
| 7 | Medium | **Do Not Disturb has 7 switches, and one of them is called "Focus"** (a launcher desktop mode is also "Focus mode") | **Controls tile** + the centre's header | See §3.4 |
| 8 | Medium | **Local servers in three places** (Agents panel card with Open/Stop, System → Ports, launcher `!`) | **System → Ports** | Agents: one "3 local servers ›" link |
| 9 | Medium | **Caffeine in 5 places**, plus a stale "caffeine" in the launcher's System row | **Controls tile** + the hover shelf (quick switch) | Moment stays (feedback); launcher copy fixed |
| 10 | Low | **"Mark all read" is in the Agents panel, its row menu and the `A` key**, and the notification centre marks everything seen on close, separately | Agents panel (kittymux inbox) | Disabled "All read" button hidden at rest |
| 11 | Low | **Settings reachable from 8 places** | Keyboard, launcher, notch menu | Controls footer link stays; fine as doors (§3.6) |
| 12 | Low | Orange used where nothing needs you (Night Shift, dictation "busy", usage badge, bell) | DESIGN colour table | §5 |

---

## 2. Inventory

"Also" lists every other surface that shows the same information or offers the same action.

### The island

| Surface | One job | Triggers | Also shows it |
|---|---|---|---|
| **Island at rest** (`IslandRest`, → island job) | The time, or the one live activity, + ≤ 2 marks (DESIGN "notch's budget") | Always | Capsules (split), SysMarks |
| **Glance** (`IslandGlance.qml`) | One row: app · time · what plays or waits; a door to everything | Hover (Settings → Hover shows: glance) | Waiting agent: capsule, moment, Agents panel. Missed: bell, rest dot |
| **Full hover** (`IslandHover.qml`) | Where/when/what, the machine, agents' usage, status, quick switches | Hover (full), click on glance, Super+Alt+I | Machine: System. Usage rings: Usage panel, limits capsule. Caffeine/DND/night/mic/speaker/display: Controls. Bell: centre |
| **Split capsules** (`IslandSplit`, → island job) | Live activities beside the notch: agents, music, sys news, limits, minimized | Settings → Separate pills | Agents panel, Usage panel, SysMarks, moments |
| **Capsule hover cards** (`IslandSplit.qml:1117-1255`) | Agents card: up to N rows "who · task · state". Limits card: "Claude · Session · resets in 12m" | Hover a capsule | Agents panel rows; Usage panel |
| **Moments** (`services/Moments.qml`) | A one-shot cue for a change: hello, device, caffeine, DND, event, power, network, agent, timer, battery, limit | Service events | Toasts (deduped by `agentHere`, `Notifs.qml:262`), capsules |
| **Notch menu** (`NotchMenu.qml:21-36`) | Right-click on the notch: Settings, Wi-Fi, Bluetooth, Sound, Notifications, Show hidden, DND | Right-click / Menu key | Controls, centre, Settings |
| **AlarmCard / OutputCard / DeviceCard** | Things that ask: alarm, reminder, timer, "Play through…?", device connected | Services | Lock island (same answers, by design) |
| **Dictation in the island** (`DictationMark/Words/Panel/Satellite`) | Opt-in: a take as a live activity | Settings → Dictation words → Island | Pill (mutually exclusive by setting, by design) |

### Island panels (grown out of the island)

| Panel | One job | Triggers (where it's opened) | Also shows it |
|---|---|---|---|
| **Agents** (`AgentsPanel.qml`) | Every agent, the one waiting first; answer or go there | Capsule click, `Island.open("agents")` from `AgentStack`, launcher, Shortcuts, `Agents.qml:168`, Moments, Notifs default action (`Notifs.qml:589`) | Capsule + card, glance, moments, centre, **local servers card**, **budget line**, **provider trouble line** |
| **Usage** (`UsagePanel.qml`) | What each account has left, Spend, Tokens | Limits capsule, hover rings, hover usage icon, SysMarks limit mark, Agents footer (button + trouble line + `U`), launcher | 7 others (§3.2) |
| **System** (`SystemPanel.qml`) | The machine: CPU, memory by app, GPU, Activity, **Ports** | Hover rings, rest marks, launcher, Shortcuts, hover usage icon (no agent out) | Hover rings (glance-level, fine); Ports: Agents card + launcher `!` |
| **Cleanup** (`CleanupPanel.qml`) | Skills nobody uses · Idle projects (embeds `SweepPanel`) · Caches · Leftovers | Launcher "Cleanup", `sweep` alias (`Island.qml:210`), SysMarks sweep mark | **SweepPanel's own Projects · Space strip** (§3.3) |
| **Sweep** (`SweepPanel.qml`) | Idle projects and disk space, from `sweep` | Only inside Cleanup now (`CleanupPanel.qml:191`), launcher "Idle Projects" | Cleanup's Caches/Leftovers |
| **Updates** (`UpdatesPanel.qml`) | Review + install updates; Packages view | Rest mark, hover chip, System "Review and update ›", launcher, Settings | System's "12 updates available" row (a door, fine) |
| **Launcher** (`LauncherPanel.qml`) | Apps, windows, actions, `=` calc, `:` emoji, `;` glyphs, `!` processes/ports (→ owned elsewhere), `>` all, `note …`, packages | Super+A, hover app icon, Agents empty state | Every panel as a row (doors, fine) |
| **Settings** (`SettingsPanel.qml`) | 13+ sections (`SettingsIndex.qml:16`) | Shortcut (`Shortcuts.qml:127`), notch menu, launcher row + per-page search, Controls footer (`CenterContent.qml:382`), Welcome, Crashes, Sweep intent | Controls tiles for modes (§3.4) |
| **Welcome / What's New** (`WelcomePanel.qml`) | First run; what changed | `Welcome.qml:52` (first run), moment "What's new" (`Welcome.qml:54`) | none |
| Calendar, Media, Power, Keys, Commands, Theme, Switcher, Read, Meeting, Dictation | Single-purpose, no duplicate found | n/a | n/a |

### Notifications and Controls (the centre)

| Surface | One job | Triggers | Also |
|---|---|---|---|
| **Notification centre** (`CenterContent`, `NotificationsView`) | History, grouped; search; filters; DND + Clear | Super+N, bell, notch menu, launcher | Missed dot/bell (doors) |
| **Missed** (`Notifs.missed`, `Notifs.qml:105`) | Count of unseen since `lastSeen` | Rest dot (`IslandRest`), glance "N missed" (`IslandGlance.qml:120`), hover bell, lock (`LockNotifs`) | Fine: 3 doors, one list |
| **Toasts** (`Popups.qml`, `NotifCard.qml`) | Sonner stack (Waybar or "both") | `Notifs.toastsFor` | Peek |
| **Peek** (`NotifPeek.qml`) | The notch speaks one notification | `Notifs.islandFor` | Toast (exclusive unless "both") |
| **Controls** (`DisplayView.qml`) | Wi-Fi, Bluetooth, VPN, Printers, DND, Night Shift, Caffeine, Microphone, Reduce Motion, Power; brightness, warmth, display preset, HDR | Super+Ctrl+Alt+W, notch menu (Wi-Fi), hover "display" switch click, System "Controls" tile | Hover shelf (6 switches), System tile, Settings rows |
| **Sound** (`SoundView.qml`) | Outputs, inputs, per-app | Notch menu, launcher, hover art right-click, OSD | OutputCard (asks, by design) |

### Elsewhere

| Surface | One job | Notes |
|---|---|---|
| **OSD** (`osd/Osd.qml`) | Volume/brightness/mic/DND feedback | DND OSD + DND moment both exist: `osd/dnd` scene vs `Moments.qml:445`. Check that only one fires per toggle (not verified at runtime) |
| **Lock** (`lock/*`), **greeter** (`GreeterView`) | Auth + glance | Lock island repeats AlarmCard answers by design |
| **Dictation pill** (`VoxtypeHost`, shuush) | Every take | Island mode is the opt-in alternative, settled in DESIGN |
| **Clipboard, QuickLook** | → owned elsewhere | n/a |

---

## 3. The duplicates, one by one

### 3.1 Agents (6 surfaces)

What each one shows today:

- **Capsule** (`IslandSplit` agents pill, `AgentStack.qml`): marks stacked, needs-you ringed orange (`AgentStack.qml:63`).
- **Capsule hover card** (`IslandSplit.qml:1150-1225`): up to N rows `Devin · Approve PR merge · Needs you · 4m` (seen in `island/agents-hover`).
- **Glance** (`IslandGlance.qml:28`, `:120-124`): "waiting" outranks music: who, in orange.
- **Agents panel**: the full list, answers (Allow/Deny), go-to.
- **Moments** (`Moments.qml:705-786`): "Claude · tab · Needs you +2", sticky up to 10 min; suppressed when the split capsule owns needs-you (`splitOwnsNeeds`).
- **Notification centre**: every agent event lands there too (`Notifs.qml:257-262`: "They still land in the center").

**Owner: the Agents panel.** Recommendations:

1. **Capsule hover card → a count, not a list.** The card repeats the panel's rows (who · task · state · age) in a smaller font. It should say one line, "1 needs you · 3 working", plus the first needs-you's question, and nothing else. Clicking opens the panel. → island job (`IslandSplit.qml:1150-1225`).
2. **Glance: keep.** It is a door ("an agent asking you comes first, and goes to it"). No change.
3. **Moments: keep the needs-you moment only when no capsule shows it** (already true, `Moments.qml:722` `splitOwnsNeeds`). Drop the **"Done"** moment for kitty panes when the capsule is on. A finished agent is not an event that needs the notch, and the capsule already changes state (`Moments.qml:741`, `st === done` → 5 s moment).
4. **Notification centre: stop keeping agent "Done" entries.** They duplicate the Agents panel's Done rows, and `notifTidy.mjs` already retires T3 threads once opened. Keep needs-you, error and limit entries (history matters for those). File: `Notifs.qml:269-279` (`deliver`). A Done item from `T3 Code` or a kitty `jump` gets `quiet: true` so it skips the missed dot, or is not stored at all. Needs an owner decision (see §6, Q1).

### 3.2 Usage (8 surfaces)

- `IslandHover.qml:404-528` (rings under the music card) and `:602-700` (rings beside the machine): one ring per agent.
- `IslandHover.qml:806-816`: a usage/system `QuickIcon` with an **orange** badge when an agent is **out** (out is red in DESIGN).
- Limits capsule + hover card (`IslandSplit.qml:969-1010`, `islandCarousel.mjs:94-110`).
- `SysMarks.qml:71-145`: limit mark at rest (non-split only: `IslandSplit.qml:936` sets `showLimit: false`). Not a duplicate.
- Moments: approaching (`Limits.qml:334`) and **reset** (`Limits.qml:384`).
- `UsagePanel.qml`: the owner.
- `AgentsPanel.qml:751-759`: budget line; `:761-784`: provider trouble line; `:786-793`: "Usage" button; `U` key.

**Owner: the Usage panel.** Recommendations:

1. **Full hover: one ring row, not two layouts.** The rings exist twice in `IslandHover` (with music, `:404`; without, `:602`) with different rules (≤ N, "+N"). Keep the machine-beside-agents row and drop the second implementation (`mediaRow`) in favour of one component used in both layouts. Effort M. Not a user-visible duplicate, but two code paths that already disagree (`mediaRow.more` vs `agents.room`).
2. **Hover usage icon (`IslandHover.qml:806-816`): remove it.** It is a third door to Usage/System in the same view, which already has the rings (doors to Usage) and the machine (a door to System). If kept, its badge must be `Theme.red` (an agent is *out*).
3. **Reset moment (`Limits.qml:384`): keep.** It answers "can I carry on?". The approaching moment is fine too (threshold crossing, once).
4. **Agents footer budget line (`AgentsPanel.qml:751-759`): keep only when over budget.** At rest it's a cost readout that belongs to Usage → Spend. Change `visible: ap.budgetLine !== ""` to `visible: ap.overBudget`.
5. **Agents "Usage" button + `U` key: keep** (one door). The trouble line goes (§4).

### 3.3 Cleanup ⊃ Sweep

`Island.open("sweep")` is rewritten to Cleanup's "projects" view (`Island.qml:210`, `:221`, `:316`), which loads `SweepPanel {}` (`CleanupPanel.qml:188-191`). SweepPanel then draws **its own** `Segmented` "Projects · Space" (`SweepPanel.qml:18-27`) under Cleanup's "Skills · Idle projects · Caches · Leftovers" (`CleanupPanel.qml:169-170`). The result is two tab strips, one inside the other, and three overlapping disk-space lists (Sweep → Space: "Project build artefacts", "Idle projects", `Sweep.qml:59-75`; Cleanup → Caches; Cleanup → Leftovers).

**Owner: Cleanup.** Recommendations:

1. Inside Cleanup, SweepPanel shows **Projects only**. Hide `tabBar` when embedded (`SweepPanel.qml:12` `showTabs: Sweep.alive` → `Sweep.alive && !embedded`, with `embedded: true` from `CleanupPanel.qml:191`).
2. Fold Sweep's Space rows ("Project build artefacts" with its size) into Cleanup → **Caches** as one more row. Delete the Space tab.
3. The launcher keeps both rows ("Cleanup", "Idle Projects") as doors: `LauncherPanel.qml:117`, `:121`.

### 3.4 Do Not Disturb (7 switches, two names)

DND toggles: Controls tile (`DisplayView.qml:216-222`), centre header (DESIGN "Do Not Disturb, Clear"), notch menu checkbox (`NotchMenu.qml:34`), hover shelf switch **id `focus`** (`IslandHover.qml:786`), launcher action (`LauncherPanel.qml:124`), Settings → Notifications row (`SettingsPanel.qml:548`), keyboard. Its colour is `Theme.focus`, and the launcher also has **"Focus mode"**, a desktop mode that has nothing to do with DND (`LauncherPanel.qml:126`).

**Owner: the Controls tile** (DESIGN: `Tile` is for modes; "A settings row (use `Toggle`)" is the *don't*).

1. **Remove the Settings → Notifications "Do Not Disturb" row** (`SettingsPanel.qml:548`). A mode is not a setting. Replace it with what Settings should own: *when* DND turns on by itself (schedule, fullscreen), if those exist; otherwise nothing.
2. **Rename the launcher's "Focus mode"** (`LauncherPanel.qml:126`) to **"Opaque windows"** or "Desktop mode: Focus" → "Plain". The word "Focus" then means DND only. Owner decision (§6, Q2).
3. The notch-menu checkbox, the centre header and the hover shelf stay. Menus and shelves repeat on purpose (DESIGN ContextMenu row: "a menu repeats what the row or panel already offers").

### 3.5 Local servers (3 surfaces)

- Agents panel `portsCard` (`AgentsPanel.qml:633-741`): up to N rows with **Open** and **Stop**, plus "All ports" → System. Starts `Ports.watch()` whenever Agents opens (`:86-93`).
- System → Ports tab (`SystemPanel.qml:139`, `:159` `PortsView`): the full list, stop/kill, stuck states.
- Launcher `!` mode → owned elsewhere.

**Owner: System → Ports.** In the Agents panel, replace the card with one line: "3 local servers ›" (a `Button kind: quiet`) that calls `Island.openSystem("ports")`. The Open/Stop actions live only in PortsView. Delete `portsCard` and its `Ports.watch()` (`AgentsPanel.qml:86-93`, `:633-741`). This also cuts a watcher that runs every time Agents opens. Keep `Ports.count` for the line: it needs a cheap count. If `Ports.count` only exists while watched, the line shows only when System has already counted, or Agents reads the count once on open (implementer checks `services/Ports.qml`).

### 3.6 Settings (8 doors)

Doors: shortcut, notch menu, launcher row + deep search, Controls footer, Welcome (Displays), crash notice (`Crashes.qml:28`), Sweep intent (`Sweep.qml:302`). These are **doors, not duplicates**, and each lands on the right page (`Island.openSettings(page)`). Two small fixes:

1. Controls footer "Settings" (`CenterContent.qml:357-387`) opens Settings on page `""` (Bar & Island). Open the page that matches what Controls holds: `Island.openSettings("notifs")` from the notifications tab, `"displays"` from Controls.
2. `NotchMenu.qml:40` opens Settings on the last page. Fine.

### 3.7 Caffeine (5 surfaces + stale copy)

Controls tile (`DisplayView.qml:232-238`), hover shelf primary (`IslandHover.qml:773-774`, `QuickShelf.qml:32`), moment (`Moments.qml:448-455`), keyboard (`Shortcuts.qml:156`), Settings → screensaver mention. **SystemPanel no longer has a Caffeine tile** (`SystemPanel.qml:312-313`: Game mode, Controls). Its header comment (`:14`) and the launcher's System subtitle **"CPU, memory by app, GPU, game mode, caffeine"** (`LauncherPanel.qml:106`) are stale.

1. Fix the launcher copy: `sub: "CPU, memory by app, GPU, ports, game mode"`.
2. Everything else stays. The moment is feedback for a key press (Super+\\), the shelf is the quick switch, and Controls is the home.

### 3.8 "Mark all read"

Agents footer button (`AgentsPanel.qml:794-801`), the row's menu (`:427`), the `A` key. These are the kittymux inbox (`Kittymux.ackAll`), not the notification centre's `Notifs.markAllRead()` (`Notifs.qml:858`, which has **no caller anywhere**: dead code). The two "read" concepts are separate and never sync. Reading an agent's Done in the panel does not clear its centre entry, and the reverse is also true.

1. Hide the footer button when nothing is unread. Today a disabled "All read" sits at rest (seen in `agents/provider-health`). Set `visible: (Kittymux.attention || []).length > 0` and let "Usage" take the full width (`AgentsPanel.qml:786-801`).
2. If §3.1.4 is taken (agent Done entries leave the centre), the two "read" concepts stop overlapping.
3. `Notifs.markAllRead` (`Notifs.qml:858`) has no caller anywhere in `shell/`, `bin/` or `lib/` (checked at 69606e03). Delete it.

---

## 4. Setup and plumbing text on resting surfaces

DESIGN/kuwai-ui: "no permanent tutorial lines, and never expose helper names, exit statuses, CLI flags, or file paths in UI text."

| Where | Text today | Fix |
|---|---|---|
| `AgentsPanel.qml:761-784` (`health`), text from `Providers.troubleLine` → `providers.mjs:104-109` → `why(p)` returns the provider's raw `p.reason` (`providers.mjs:95`) | "Codex-2: Sign in with ChatGPT to use Codex · 1 more in Usage"; worst case: "ChatGPT for the shared engineering workspace: Sign in with ChatGPT to use Codex. Your session expired while T3 Code was closed, and the re…" (rehearsal `agents/provider-health*`). The brief's example "Grok CLI is installed but not logged in. Run `grok login`" comes the same way | **Delete the line from the Agents panel.** Usage already owns it (`UsagePanel.qml:625-640`, "Codex needs you" quiet button → Open T3 Code). In `providers.mjs:94-98`, never return `p.reason` verbatim: map it to "Signed out", "Turned off" or "Needs attention", and keep the raw reason only in the button's `Tip` |
| `islandCarousel.mjs:103-110` (→ island job) | "1/3 · swipe right: next · right-click: Usage" in the limits hover card | Drop the gesture hint. Keep "1/3". Gestures belong in Keys/Shortcuts |
| `LauncherPanel.qml:247` | "Couldn't search packages (is pacman there?)" | "Couldn't search packages" |
| `LauncherPanel.qml:183` | calc result `note: "qalc"` (names the helper) | `note: ""` |
| `AgentsPanel.qml:794-801` | Disabled "All read" button at rest | Hide when 0 (§3.8) |
| `IslandHover.qml:243-244` | Weather tip "…from your connection · set a town in Settings → Island" | Fine: a tip, on hover, not resting |
| `LauncherPanel.qml:106` | "…game mode, caffeine" (stale) | §3.7 |

---

## 5. Orange where nothing needs you

DESIGN: "One meaning per colour: … orange = needs-you/warning … yellow = HDR/caffeine."

| Where | Today | Fix |
|---|---|---|
| `AgentsPanel.qml:396-402` | Working rows: `AmbientGlow` tinted `ap.brandOf(agent)`. Claude's `brandTint` is `#d97757` (`Theme.qml:44`), at `strength` 0.85 (`AmbientGlow.qml:11`), breathing forever. It reads as a red-orange wash (rehearsal `agents/typical`, "Rehearsal harness" row) | Motion plan **003**: no glow on working rows; the working state is the `StatusPill` dot (already `brandOf`) and the word "Working" |
| `IslandHover.qml:483`, `:653` | Usage rings: normal ink = `mag.e.tint` (Claude `#d97757`); near = `Theme.orange` `#ff9f0a`. You can't tell a healthy Claude ring from a warning one | Normal ink = `Theme.accent` (or `textSecondary`) with the brand logo inside; near = orange; out = red |
| `IslandHover.qml:812` | Usage icon badge orange when an agent is **out** | `Theme.red`, or remove the icon (§3.2.2) |
| `IslandHover.qml:788`, `DisplayView.qml:229` | Night Shift switch/tile tone `Theme.orange` | `Theme.yellow` is taken (caffeine/HDR). Use the neutral accent tile style (`Theme.accent`). The owner prefers neutral colour (no Night Shift warmth); Night Shift should not look like a warning |
| `DictationPage.qml:24` | Dictation "busy" (Listening/Writing, `dictation.mjs:62-63`) is `Theme.orange` | `Theme.dictation.listening` / `.writing` (the dictation palette, DESIGN "One palette") |
| `Notifs.qml:113-114` | Bell badge orange for *any* missed notification | Accent for ordinary missed. Orange only when one is `warning`, red when `critical` |
| `AgentStack.qml:63` | Needs-you ring orange | Correct |
| `MeetingMark.qml:18` paused = orange | Settled in DESIGN ("Paused: orange pause bars") | Leave |

---

## 6. Decisions for the owner

1. **Agent "Done" in the notification centre**: drop them (the Agents panel is the record), or keep them quiet (no missed dot)?
2. **The word "Focus"**: is it DND (hover shelf, `Theme.focus`), or the desktop mode? One must be renamed.
3. **Hover usage icon** (`IslandHover.qml:806`): remove, or keep with a red badge?

## 7. How to check any of this after a change

```sh
TMPDIR=/var/tmp/kw-x bin/kuwai-rehearse agents/typical agents/provider-health agents/provider-health-worst agents/servers island/agents-hover island/usage-hover controls/new-machine cleanup sweep
TMPDIR=/var/tmp/kw-x bin/kuwai-rehearse --gate
```

`agents/servers` and `agents/servers-busy` must change if §3.5 lands (the card becomes a line). Update their expectations with `--accept` only after looking at the sheet.
