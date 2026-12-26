# kuwai on Omarchy

kuwai can run on stock Omarchy 4 as its desktop. In that setup Omarchy's own
shell never runs: kuwai keeps the island, notifications, lock, sleep, idle and
the polkit prompt, all with kuwai's own UI. Omarchy keeps the packages,
updates, boot, login screen and system tuning.

Checked against Omarchy **4.6.2** (22 December 2026) by reading its source,
with tests that build its folder layout, and by loading its real Hyprland files
through `Hyprland --verify-config`. The last run in a virtual machine was on
4.6.0rc1 ([below](#what-stage-1-showed-2026-11-30)); nothing newer has been run live.

## Before switching

1. Run `Hyprland --version` in your existing Omarchy session. The overlay
   requires 0.57 or newer, which Omarchy ships since 4.6.0; 4.5.0 is too old.
2. Back up your own Hyprland configuration and hooks. Check that
   `OMARCHY_PATH` is set and `/usr/share/omarchy/default/hypr/bootstrap.lua`
   exists. If either is missing the installer selects the Arch path instead.
3. Follow [signed release installation](manual/install.md#install-it).
   Use `bin/kuwai-setup --verify-only` to check a release before installing.
   For a preview use `bin/kuwai-setup --preview --deps` with the current wrapper.
   Older wrappers may pass `--dry-run` through after changing the system copy.
   Reserve `./install.sh --dry-run` for a trusted checkout.
4. Log in again. Expect **one** shell and lock owner. Run `kuwai check`,
   open Settings with `Super+Ctrl+I` (`Super+,` opens Emoji) and review Keyboard Shortcuts and Power & Idle.
   [What you keep, and what is different](#what-you-keep-and-what-is-different)
   says what comes along.
5. To return to stock, use `./install.sh --uninstall` from the matching
   release and log in again. Packages installed with `--deps` remain.
   Preserve edits made after installation separately before rolling back.

## What you keep, and what is different

Kept:

- **Your files.** `monitors.lua`, `input.lua`, `bindings.lua`, `looknfeel.lua` and
  `autostart.lua` in `~/.config/hypr` load as before. A file with a mistake is named
  in a notification, and the others still load. kuwai's own `user.lua` loads last and wins.
- **Your keys.** A key you bind or unbind in `bindings.lua` replaces kuwai's and is on the
  shortcuts sheet under Launch.
- **Omarchy’s stock shortcuts**, including `Super+Space` (Search in place of
  the menu), `Super+K` (shortcuts), `Super+Ctrl+L` (lock), `Super+Ctrl+V` (clipboard),
  `Super+Ctrl+B`/`D`/`X` (Bluetooth, displays, agents), the power key, the app keys and
  the fine volume and brightness steps. They are on the sheet under Omarchy. If your
  `hyprland.lua` turned default or app keys off, they stay off. With the stock lock shortcut enabled, it replaces kuwai’s screen-off action on that chord.
- **Display choices** made in Omarchy's display panel, and a touchpad or touchscreen you switched off.
  A scale or rate chosen in kuwai wins.
- **Themes.** `omarchy theme set` recolours kuwai.
- **Commands.** `omarchy update`, `omarchy menu`, `omarchy system lock` and `omarchy restart shell`
  reach kuwai.

Different:

- **Keys kuwai already uses.** The ones you will notice: `Super+W` floats a window (`Super+Q`
  closes), `Super+C`/`V`/`X` are Editor, Clipboard and resize rather than copy, paste and
  cut, `Super+T` is a terminal, `Super+L` locks, `Super+Escape` jumps to what needs
  you, and `Super+Shift+F` maximises. Put `o.rebind(...)` in `bindings.lua` to have yours back.
- **The Omarchy menu is Search.** Its Install, Remove, Setup and Style pages have no page in
  kuwai; use the `omarchy` command in a terminal. Pickers that Omarchy's scripts open
  in its menu (`omarchy menu select`, `file`, `input`, `images`) stop with an error.
- **The top bar, its plugins, the dock and `shell.json`** belong to Omarchy's shell and do nothing.
  So do the bar, gap, corner and glass switches, and the saved layout of a workspace.
- **A theme brings its colours, not its wallpapers** or its `hyprland.lua` borders.
- **A line you added to `hyprland.lua` itself** is not read. The file is kept as
  `~/.config/kuwai/omarchy-hyprland.lua.bak`; move the line to
  `~/.config/kuwai/hypr/user.lua`.
- **Clicking an Omarchy notification** opens a web link, the manual or About. Anything else,
  such as "migrations are waiting", has to be started by hand (`omarchy migrate`).
- **`omarchy shell …`** talks to Omarchy's own shell and says it isn't running. `omarchy-shell …`
  in the session reaches kuwai.

## The seam

There is one question, "which platform is this?", and it is answered in three
places that agree:

| Where | What | Answer |
|---|---|---|
| Hyprland (Lua) | `K.platform` in `hypr/kuwai/core.lua` | `"omarchy"` or `"arch"` |
| Shell (QML) | `Platform.name` / `Platform.omarchy` in `shell/services/Platform.qml` | the same |
| Helpers (sh) | `kuwai_platform` / `platform_is NAME` in `lib/platform.sh` | the same |

The answer is `omarchy` only when **both** `/usr/share/omarchy/default/hypr/bootstrap.lua`
exists **and** `OMARCHY_PATH` is set. Otherwise it is `arch`. The check reads
one file and one variable: it starts no process, and the shell reads the file
once at load. `KUWAI_PLATFORM=arch|omarchy` forces the answer (for the VM and
the tests), and `KUWAI_PLATFORM_MARKER` moves the file the check looks for (tests).
Python helpers ask `lib/platform.sh` (`platform()` in `bin/kuwai-update`,
`look.omarchy.here()`).

## The adapter

All Omarchy-specific code lives in the adapter:

- `hypr/kuwai/omarchy.lua`: Hyprland. On Omarchy it sets `omarchy_default_bindings`
  and `omarchy_default_gestures` to `false`, so Omarchy's own binds and its 3/4-finger
  gestures never load on top of kuwai's (Hyprland rejects a second gesture on the same
  fingers). Then it reads the user's files, saved displays and switched-off touch devices, and binds the stock keys
  kuwai leaves free. Omarchy's `monitor-workspaces.lua` loads without its event handlers: kuwai also gives each
  screen its own ten workspaces, and two managers would move the same windows. `o.workspaces` goes to kuwai's.
  A bind to one of Omarchy's global shortcuts (`{ menu = … }`, `{ panel = … }`, `{ ipc = … }`) runs the matching command. It also sets `GSK_RENDERER=gl` on NVIDIA machines unless you set it yourself.
  `hypr/kuwai/gpu.lua` stays in charge of `AQ_DRM_DEVICES`, VA-API and GLX: Omarchy's
  `nvidia.lua` decides by `boot_vga`, which is wrong on a hybrid laptop whose external
  monitor is wired to the NVIDIA card.
- `shell/services/Omarchy.qml` with `omarchy.mjs` (pure, tested with bun): the shell.
  - **Stay awake.** It watches `~/.local/state/omarchy/indicators/stay-awake` (written by
    `omarchy-toggle-idle` and by `omarchy update`). `Idle.held` includes it, so the
    screen never dims, locks or sleeps in the middle of an update. Nothing is polled: one
    file and its folder are watched.
  - **Notification hints.** `omarchy-exec-argv` is what a click runs. `omarchy-actions`
    gives up to three buttons, and the first one is also the click. `omarchy-glyph` is the
    status glyph. A command is a JSON argv, and only three are accepted: `omarchy-launch-about`,
    `omarchy-launch-manual`, and `xdg-open` with one web or mail link. It runs as words through
    `Apps.run` and never through a shell. kuwai is stricter than Omarchy here: any program
    on the session bus can set these hints (a Flatpak app that may send notifications
    included), so a click never starts a command that changes something.
  - **Lock PAM.** When `/etc/pam.d/omarchy-lock-password` exists, the lock checks
    passwords with it, and fingerprints with `omarchy-lock-fingerprint` when that file
    exists. Omarchy's fingerprint setup writes those files and never touches
    `/etc/pam.d/login`. A password typed during a fingerprint scan stops the scan
    and checks the password. On Arch both stay `login`, as before.
- `lib/omarchy.sh`: helpers. `omarchy.sh update STATUS` runs `omarchy update` in a
  terminal in its own unit in `app.slice`, waits for it to finish and returns its exit status.
  It also installs three stand-ins in the stable checkout's `bin/compat`, which comes before `/usr/bin` in the session:
  `omarchy-launch-shell` and `omarchy-restart-shell` start kuwai (never while locked), and `omarchy-shell`
  (`lib/omarchy-bin/`) answers the calls Omarchy's scripts make. When kuwai isn't running it hands over to the real one.
  `--uninstall` removes them.
- `lib/look/omarchy.py`: reads `colors.toml` (the existing `kuwai-look import-omarchy`) and
  `follow()`, which brings Omarchy's current theme into kuwai (see below).

The branches outside the adapter are each one line behind the seam:

| Branch | On Arch | On Omarchy |
|---|---|---|
| `hypr/kuwai/startup.lua`, `greeter/sync` | the login screen is kept in sync | skipped: Omarchy's greetd and splash own the login |
| `kuwai-look follow-omarchy` | does nothing (`skipped: platform`, exit 1) | brings in `~/.local/state/omarchy/current/theme/colors.toml` (`~/.config/omarchy/current/theme/` before 4.6) as the `omarchy-current` theme and applies it; the wallpaper stays kuwai's |
| `Idle.qml` | unchanged | also holds for Omarchy's stay-awake |
| `NotifAdapters` / `Notifs` | unchanged | understands the hints above |
| `kuwai-update run --repo` | `pacman -Syu` through `kuwai-update-root`, as before | Arch packages go through `omarchy update` (snapshot, migrations, its pacman guard); kuwai still reviews the AUR diffs and installs the builds with `pacman -U` |
| `Lock.qml` | `login` | Omarchy's lock PAM files |

**The theme only goes one way.** `follow-omarchy` sets `KUWAI_THEME_ORIGIN=omarchy`
before it applies the theme, and kuwai's `look-changed.d` hooks inherit that value.
A change started in kuwai runs its hooks with `KUWAI_THEME_ORIGIN=kuwai`, and
`follow-omarchy` does nothing when it sees that. A hook that pushes kuwai's look to
Omarchy (stage 1) must do nothing when it sees `omarchy`, and it must never call
`omarchy-theme-set`. That script reloads Hyprland and about twenty apps, and it
releases its lock before it runs hooks. A digest of the last colours followed makes
a repeated call free.

## The fence

`bin/kuwai-omarchy-ratchet --check` (in the test suite, in `kuwai-check` and in
AGENTS.md's checks) fails when a line of code outside the adapter names Omarchy,
unless it goes through the seam:

- Lua: `K.platform == "omarchy"`
- QML: `Platform.omarchy`, `Omarchy.<member>`
- sh: `platform_is omarchy`, `omarchy.sh`
- Python: `platform() == "omarchy"`, `look.omarchy`

The three platform files and the few files older than the seam have a line budget in
`docs/design/omarchy-baseline.json`: `bin/kuwai-look` (the colours import),
the copy in `AssistantOverlay.qml`, a sample sentence in `Meeting.qml`, and
`system/tune/install`, whose usage text credits Omarchy. A budget can only go
down (`--update` never raises one). Every other file has a budget of 0.
Comments and docs are not counted.

## Hardening that also helps Arch

- **Memory allocator.** Quickshell is linked with jemalloc, which ignores the
  `GLIBC_TUNABLES` that `bin/kuwai-shell` used to set. Both launches in `bin/kuwai-shell`
  and `systemd/kuwai-auth.service` now set Omarchy's
  `MALLOC_CONF=narenas:2,tcache_max:4096,background_thread:true,dirty_decay_ms:1000,muzzy_decay_ms:0,thp:never`
  (a value already in your environment wins). `Apps.run` removes `MALLOC_CONF` from
  everything the shell opens, so apps never inherit it. A test checks that this
  Quickshell accepts every key.

  **Measured** (2026-11-30, Quickshell 0.3.2, 16 cores, the rehearsal sandbox: bwrap, Xvfb,
  Mesa llvmpipe, the full `tests/ui/scenes.json`; A without, B with, run side by side, sampled every 5 s):

  | Run | Without | With | Difference |
  |---|---|---|---|
  | Panel churn, 4 passes over 338 scenes (20 min): mean RSS | 493 MB | 478 MB | −15 MB |
  | the same: peak RSS | 670 MB | 645 MB | −25 MB |
  | the same: mean PSS | 301 MB | 285 MB | −16 MB |
  | One pass, anonymous + swapped: peak | 403 MB | 355 MB | −48 MB (−12 %) |
  | the same: mean | 305 MB | 283 MB | −22 MB |
  | 8 min idle afterwards, anonymous + swapped | 315 MB | 309 MB | −6 MB, flat in both |

  It lowers the peaks under churn and is neutral at idle. That is smaller than the
  ~110 MiB Omarchy reports for its shell: in this sandbox one software-rendered process
  runs, and the machine was swapping, which is why anonymous + swapped memory is the
  idle figure rather than RSS. The live GPU shell (NVIDIA driver allocations included)
  is measured in stage 1.
- **`kuwai-sleepguard`.** Deadlines are measured on `/proc/uptime` (CLOCK_BOOTTIME), so an
  NTP step can neither cut the wait short nor stretch it past logind's window. The
  budget leaves logind a fifth of `InhibitDelayMaxUSec`, and never less than a second
  (4 s of the default 5 s, 12 s of the 15 s that `system/tune` and Omarchy ship). It is
  capped at 30 s. The deadline starts when `PrepareForSleep` arrives, the window is read
  before sleep rather than during it, and each `kuwai lock --wait` is cut to the time left.
- **`lock status`.** `qs ipc … call lock status` returns `{"secure": bool, "requested": bool}`,
  next to `lock state`. This is the contract `omarchy-restart-shell` expects from a shell
  provider.

## Stage 1: what the VM had to prove

Stage 1 ran in a QEMU/KVM VM, never on this laptop. That VM is gone, so a newer
release needs a new one. It must show:

1. One GPU Quickshell (`kuwai-shell`), the software `kuwai-auth`, and no `omarchy-shell`,
   including during and after `omarchy update` (which restarts the shell twice).
2. No unlocked-suspend window: `systemctl suspend` and a QMP wake leave kuwai's lock up,
   and hyprlock takes over when `kuwai-shell` is killed before the sleep.
3. `omarchy update` end to end: a snapshot, migrations, kuwai restarted rather than
   Omarchy's shell, the AUR handled only by `kuwai-update`, and the stay-awake respected.
4. A theme change in Omarchy recolours kuwai once, with no loop.
5. Notifications from `omarchy-notification-send --exec/--action/-g` behave as described above.
6. The lock with `omarchy-lock-password` and `omarchy-lock-fingerprint` (a virtual fprint
   device, or the password path only).
7. Snapper rollback across a kuwai upgrade is caught by `kuwai doctor`, and undoing the
   overlay restores stock Omarchy.

### What stage 1 showed (2026-11-30)

The VM: the official Omarchy 4.5.0 ISO, 2.75 GiB, 4 cores,
std VGA (no render node, so Quickshell drew into shared memory), LUKS and Limine as the
installer makes them.

- **Hyprland version.** Omarchy stable (4.5.0) ships Hyprland 0.56.2, which kuwai refuses.
  `omarchy-channel-set rc` (4.6.0rc1, Hyprland 0.57.2) was the way in; everything below ran on rc.
- **Overlay.** `./install.sh --deps` placed the overlay; after a new login there was one kuwai
  shell, `kuwai-auth`, no Omarchy shell, and none of Omarchy's 256 binds (kuwai's 224, the lid
  switches shared). `K.platform` read `omarchy`, both default flags `false`.
- **Wallpaper.** Omarchy 4.6 runs `owed`, whose background layer covered kuwai's. The overlay
  now masks `owed.service` beside `omarchy-sleep-lock.service`; `omarchy-theme-set` still works without it.
- **Theme.** `omarchy-theme-set catppuccin` and `gruvbox` each recoloured kuwai once (Omarchy 4.6
  keeps `colors.toml` under `~/.local/state/omarchy/current/theme/`); a repeat and a kuwai-origin
  call were skipped.
- **Lock.** Passwords go through `omarchy-lock-password`. With libfprint's virtual device enrolled
  and `omarchy-apply-lock` run, a scan unlocks through `omarchy-lock-fingerprint`, and a password
  typed during a scan aborts it and is checked by `omarchy-lock-password`. A fingerprint set up while
  the shell ran was missed until a restart: `/etc/pam.d` is watched now.
- **Sleep.** Suspend with kuwai up: locked 194 ms after logind's notice, locked after a QMP wake.
  With the shell stopped, hyprlock had no config (Omarchy 4.6 ships none) and the machine slept
  unlocked: kuwai brings `lib/hyprlock.conf` when you have none, and hyprlock was up before sleep.
  When nothing can lock, the guard tries until its 12 s deadline and logind proceeds at its own 15 s.
- **Updates.** `kuwai-update run --repo` opened `omarchy update` in a terminal: a snapper
  snapshot, kuwai's shell restarted (not Omarchy's), stay-awake held during, `ok`. Saying No at
  Omarchy's prompt stopped kuwai-update (Omarchy itself exits 0 there; the confirm shim reports it).
  Installing the helper added no kuwai pacman guard beside `00-omarchy-update-guard.hook`.
  An AUR package was reviewed, approved, built with paru (installed with yay first) and installed.
- **Notifications.** `omarchy-notification-send --exec` and the first `--action` run on a click (then any
  `omarchy-*` command; since 15 December only the three above);
  `touch`, `sh -c`, a path and a hostile action are refused. Omarchy sends at urgency low by
  default, which kuwai files without a popup.
- **Stay awake.** With the file present nothing dimmed or locked; removed, the lock came on time.
- **Uninstall.** `./install.sh --uninstall` and a new login gave back Omarchy's shell, `owed`,
  its sleep lock and the same 256 binds; the Hyprland, systemd and hook files matched the
  pre-kuwai listing. Packages installed with `--deps` stay.
- **Memory** (`MALLOC_CONF` as above, 5 s samples):

  | Phase | RSS mean / peak | Anonymous mean / peak |
  |---|---|---|
  | Idle after start, 3 min | 309 / 323 MB | 162 / 163 MB |
  | Panel churn, 5 min | 396 / 420 MB | 225 / 247 MB |
  | Idle after churn, 3 min | 386 / 408 MB | 219 / 235 MB |

  Flat under churn, no swap. Omarchy's own shell on the same VM, two minutes after login:
  656 MB RSS, 503 MB anonymous.
