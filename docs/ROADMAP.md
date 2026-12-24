# kuwai / rice: the road to 8.5

> The open list is [OPEN.md](OPEN.md), checked against the code on 24 December 2026. This page is history: a box here that looks open is done, dropped or listed there.

The goal: a desktop that feels like Apple made it for Linux people. Calm,
consistent, fast, safe, and with a few original ideas (the island, the
updater, agents in the notch) done better than anyone. Not more features:
fewer, finished ones.

Ratings (2026-11-05, my judgement /10): **ours 6.6 → 7.9 after Phases 1–2, 5, most of 3, 6, 7** · Omarchy 7.5 ·
DankMaterialShell 7.4 · Caelestia 7.1 · end-4 6.8 · HyDE 6.1. We lead on the
island, notifications, motion, the updater and agent awareness; we trail on
install, docs, settings UI and reliability.

Each item: **what** · **done when** (the acceptance check). Phases are in
order; inside a phase, items are independent. Owners: *shell* (this
repo's shell work), *island* (the island session), *ai* (the assistant
session), *you* (needs the user).

---

## The rules everything follows

1. **One meaning per colour.** Accent = where you are / selected. White =
   status. Green = good/charging. Orange = attention. Red = bad. Art colour
   = media. Yellow = Caffeine/search matches. Nothing else is coloured.
2. **One primitive per job** (Phase 2). No panel draws its own button,
   chip, card or notice.
3. **Motion explains or it goes.** Springs critically damped; ≤300 ms for
   UI; keyboard-opened things instant or on the fast spring; reduced motion
   = fades only; enter slower than exit; never from scale 0.
4. **Nothing exists while unseen.** LazyLoader/Loader for every panel,
   window and decoder; timers run only while their output is visible; no
   polling where a file watch, socket event or signal exists.
5. **Children die with the shell.** Every long-lived Process is wrapped in
   `setpriv --pdeathsig KILL` (inhibitors, monitors, listeners).
6. **Root does one narrow thing.** Only `kuwai-update-root`, only installed
   root-owned, only validated requests. No shell strings built from data;
   arguments are argv.
7. **The lock is never weaker than the session.** No content leaks on the
   lock or login screen; a crash while locked stays locked.
8. **Every change lands on stable through `rice promote`**, after
   `kuwai-check` passes (Phase 1).

---

## Phase 1: reliability first (target: Reliability 8)

- [x] **Test hook** (`qs ipc … call test …`, dev only): inject a moment,
  a device connect/disconnect, a charger state, an agent list (working /
  waiting / done), a timer, an alert, a notification burst. **Done when**
  every island state in `docs/ISLAND.md` can be shown without real hardware.
- [x] **`kuwai-check`**: the shell loaded with no "caused by"; no orphaned
  helpers (inhibitors, gdbus, systemd-inhibit) outside the running shell;
  memory under budget (Pss_Anon < 450 MB idle); one sleep guard; hypridle
  off while the shell owns idle. **Done when** `rice promote` runs it and
  refuses on failure (`--force` to override).
- [x] **State screenshots**: `kuwai-check --shots` drives the test hook
  and saves island / toast / centre states to `~/.cache/kuwai/shots/<commit>/`
  (never opening keyboard-grabbing panels unless `--interactive`).
- [ ] **Split the branch** (*you* + all): island moments · proximity ·
  agents · idle · updater · AI into separate PRs.

## Phase 1.5: ship the assistant-agent track (target: Reliability 8 + daily driver)

Order matters: each slice should pass `rice doctor` and `kuwai-check` before the next.

| Slice | What | Done when |
|-------|------|-----------|
| **A. Notify reliability** | `kuwai-notify` everywhere shell/kuwai/scripts need it; DND/share-mute; crash poll | Alarms, reminders, battery, assistant, screenshots, recordings work with broken libnotify; README/manual say so |
| **B. Doctor** | `bin/kuwai doctor` (kuwai + owner + DND + feeds + ZapZap hint) | One command explains a dead notify session and what to run |
| **C. Agent limits** | `kuwai-usage --watch`; peek at 90%/cap with provider + account; **no** clock badge | Opt-in setting; manual updated |
| **D. Assistant opt-in** | Overlay gate, crash→diagnose, lazy stubs, CI compile | Default off; promote only after sandbox plan (Phase 6) for “on by default” |
| **E. Manual + CI** | `docs/manual/*`, shell-check workflow | New user can fix notifications without reading the whole repo |

**Do not** in this phase: Quattro-style always-on bar usage, new peek surfaces for the same event, or assistant on by default.

## Phase 2: one design system (target: Consistency 9)

- [x] **Primitives** in `components/ui/`: `Button` (primary · secondary ·
  danger · quiet), `IconButton`, `Chip`, `Card`, `Notice`, `Switch`,
  `Segmented`, `Slider`, `Menu`, `Tooltip`, `ListRow`, `Sheet`, `Field`,
  `KeyHint`, `Badge`, `Ring`. Built only from `Theme` tokens.
- [x] **Replace the copies** (UpdatesPanel, SystemPanel, DisplayView's tile → ControlTile; PillButton/RaisedButton are the shared buttons under `Button`): UpdatesPanel's Chip/Card/Notice, RowChip,
  QuickIcon, PillButton/RaisedButton, the several Segmented and toggle
  variants. **Done when** `rg "component (Chip|Card|Button|Notice)"`
  finds nothing outside `components/ui/`.
- [ ] **Tokens audit**: every literal colour, radius, duration and font
  size in `modules/` moves to `Theme` (spacing scale 4/8/12/16/24, radii
  8/12/16/22, type scale 11/12/13/15/17/22/34).
- [x] **docs/DESIGN.md**: each primitive with a screenshot, states and
  do/don't.

## Phase 3: settings you can click (target: Settings 8.5)

- [x] Every `settings.json` key has a row in the Settings panel, grouped
  like macOS System Settings: Appearance · Island · Notifications ·
  Displays · Sound · Power & Idle · Wallpaper & Screensaver · Keyboard ·
  Privacy & Security · Updates · About.
- [x] Search across settings (from the launcher, Spotlight-style); [x] "Reset to default" per row; changes apply
  live.
- [x] Theme switching in the shell (ThemePanel, Super+Shift+T/W; HyDE's engine still does the applying) (wallbash colours, GTK/Qt/kitty
  themes) so HyDE's rofi menus and scripts can go.

## Phase 4: performance and memory (target: Performance 8)

- [~] **Budget** (fresh start 207 MB; hot reloads grow it, so the gate stays 450): shell idle ≤ 350 MB Pss_Anon, ≤ 2 % CPU idle, no
  per-second timers while hidden (checked by `kuwai-check`).
- [ ] Lazy: the assistant overlay (*ai*), clipboard thumbnails (release
  on cool-down), the Notification Centre's Sound/Controls tabs.
- [ ] **AI model offload** (*ai*): unload `llama-server` after N idle
  minutes, load on first use; never run it on battery unless asked. The
  single biggest RAM/heat win (14 GB, ~3 cores).
- [~] Screensaver (`kuwai-check --soak`, run it as you step away): 10 start/stop cycles with no growth; Dusk under 5 %
  CPU.
- [x] Kittymux `agents.json` (kittymux plan 014) replaces the 20 s poll.

## Phase 5: productivity, the Apple way (target: Productivity 8.5)

- [x] **Quick note** (Super+Ctrl+J opens the launcher on `note `; `rice note`): from the island (hover → note) or Super+N twice; a
  sheet that saves to `~/Notes/inbox.md` (Markdown, timestamped); search
  in the launcher.
- [x] **Reminders**: "remind me at 5 to call mum" / "in 20m stretch" in
  the launcher; kept in `~/.local/share/kuwai/reminders.json`; an island
  moment and a toast with Snooze/Done; survive restarts and sleep.
- [x] **Pomodoro**: the timer with cycles (25/5 ×4, 15 long), a ring in
  the notch, Focus on during work blocks (optional).
- [x] **Alarm** (services/Alarms, `system/install` for kuwai-wake; Stop on the lock screen itself still open): a time of day that wakes the laptop (`rtcwake`/systemd
  timer with WakeSystem through the root helper or a user timer), plays
  through the lock screen.
- [x] **Clipboard**: password-manager copies never stored (cliphist reads
  the hint); keys and tokens that look secret leave history after 60 s.
  (Window-class rules for hint-less browsers: still open.)

## Phase 6: security and edge cases (target: Security 8.5)

- [ ] **AI sandbox review** (*ai*): file rules, network, which commands
  run without confirmation; a deny-list for `sudo`, `rm -rf`, `curl | sh`.
- [~] **Lock**: shell crash while locked (stays locked, re-locks: done by design, Lock.qml);
  monitor hot-plug while locked (Lock.qml resurface; test with a headless
  output); notification and OTP text on the lock screen (masked);
  clipboard not readable while locked; media controls only.
- [ ] **Login**: no autologin; the password never reveals its length;
  greeter has no shell or terminal reachable; failed-login back-off.
- [x] **Updater** (tests/root): root helper ops fuzzed with bad paths (symlinks,
  `..`, non-root .pacnew); sudoers only after `visudo -c`.
- [x] **Network fetches** (weather, currency, calendars): timeouts,
  size limits (`curl --max-filesize`), never executed or interpolated.
- [ ] **Portal/screen-share privacy**: password managers blacked out in
  shares and screenshots (kuwai privacy rules) — verify with a share.

## Phase 7: install, docs, story (target: Install 8, Docs 8)

- [x] `install.sh` with `--dry-run`, a doctor (`kuwai doctor` + `rice
  doctor`), uninstall, and a backup of every file it replaces.
- [ ] A README with a 60 s video, the island states, the updater, the
  lock and login screens; a manual like Omarchy's (one page per area).
- [ ] Works on a second machine (no hard-coded paths, monitors or
  `$HOME/Projects`); a VM test.
- [ ] A name and a mascot-free identity: the island is the hook.

## Since (2026-11-10)

- [x] Alarms, reminders and finished timers grow out of the island (AlarmCard,
  docs/DESIGN.md has the recording); locked, the lock island answers them.
- [x] `rice backup`: daily and before every promote, diff and restore.
- [x] ↺ reset-to-default on every setting row; Increase contrast; Text size.

## Areas not to forget

- **Accessibility**: high-contrast theme and large text (done),  every control
  reachable by keyboard and named for screen readers, reduced transparency.
- **Multi-monitor**: per-screen island style, which screen gets toasts,
  hot-plug while locked/asleep, mixed scales.
- **Laptop life**: battery health and charge limit, thermal state in the
  island (the 95 °C days), lid-closed docked mode.
- **Offline**: weather, rates, calendars cached; nothing errors loudly
  offline.
- **Localisation**: 24 h/12 h, date order, RTL text in notifications
  (works), non-Latin input in fields.
- **First run**: a short welcome that sets the essentials (bar, idle,
  wallpaper) instead of reading docs.
