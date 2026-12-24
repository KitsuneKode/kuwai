<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="site/public/assets/brand/kuwai-wordmark.svg">
    <img src="site/public/assets/brand/kuwai-wordmark-dark.svg" alt="kuwai" width="216" height="72">
  </picture>
</p>

<p align="center">A Hyprland desktop for Arch Linux, built around one island at the top of the screen that shows what your machine and your coding agents need from you.</p>

<p align="center">
  <a href="#install">Install</a> ·
  <a href="https://kuwai.kitsunekode.in">Website</a> ·
  <a href="https://kuwai.kitsunekode.in/docs/">Docs</a> ·
  <a href="https://kuwai.kitsunekode.in/docs/llms.txt">llms.txt</a> ·
  <a href="CHANGELOG.md">Changelog</a>
</p>

<p align="center">
  <img src="docs/media/clips/island-opens.webp" alt="The pointer rests on the island at the top of the screen and it grows into the glance: the app, workspaces, time, date, CPU, memory, GPU and temperature" width="760">
</p>

kuwai is two parts: a Hyprland 0.57 session configured in Lua (`hypr/`) and a Quickshell shell (`shell/`) for the island, its panels, notifications, the lock screen and the login screen. One design system covers all of them ([docs/DESIGN.md](docs/DESIGN.md)).

Four optional companions work with the island. **Reaper** captures and annotates screenshots and records the screen. **KirX** connects coding agents and their terminal panes. **Shuush** handles voice dictation. **Shiori** finds local files and screenshots. Run `kuwai suite status --json` to see which are installed.

## Highlights

| Signal | Measured | Notes |
| --- | --- | --- |
| **Live memory** | **~250–380 MB** shell alone · **~550–570 MB** with its helpers | Shell alone is its private memory (`Pss_Anon`), the only figure with a budget (450 MB). With its helpers is the whole `kuwai-shell.service` cgroup (PSS): 548–569 MB across 13 processes on one machine on 2026-12-15, and kuwai's other units held about 75 MB more. `bin/kuwai-check` prints both |
| **Idle CPU** | **~1%** | 0 orphan processes; streaming helpers die with the shell (`pdeathsig`) |
| **Automated tests** | **5,650+** | 3,435+ Bun + 2,175+ pytest + 51 Lua tests run on every `kuwai promote` |
| **Visual UI scenes** | **892** | Rendered and verified at two text sizes via `bin/kuwai-rehearse` |
| **Developer panels** | **Built-in** | Live Dev Network (RSSI, ping sparkline, DNS, SSH) & Security Posture tabs |
| **Zero-friction capture** | **1-click** | OTP Copy across notch/toasts/center, Visual OCR Screenshots, Notch Drop Shelf |
| **Supply chain** | **Signed tags** | GPG-verified releases; root only runs verified release copies |

## What it feels like

**Agents ask in the notch.** When an agent wants to run a command, its capsule turns orange. Hold to allow, and the pane carries on.

<img src="docs/media/clips/agent-ask-allow.webp" alt="An agent asks to run a build command; its orange capsule opens the Agents panel, Hold to allow is held, and the pane prints the build" width="760">

**One key to the agent that's waiting.** `Super+Ctrl+A` takes you to the pane that needs you, from any workspace.

<img src="docs/media/clips/agent-jump.webp" alt="An agent's capsule turns orange while a notes window is open; Super+Ctrl+A slides the screen to the agent's pane and its question" width="780">

**Dictation.** Hold `F9` and speak. The pill shows your words as you say them, and the text lands where you were typing. Needs `voxtype`.

<img src="docs/media/clips/dictation.webp" alt="The dictation pill transcribes a spoken sentence and it is typed into an agent's prompt" width="810">

**Notifications.** Important ones peek out of the notch. Pull one down to read it, push it up to dismiss it.

<img src="docs/media/clips/notification-pull.webp" alt="A message peeks out of the notch and is pulled down to open with Open and Reply buttons" width="620">

**The launcher.** `Super+A` finds apps, windows, files and settings. Start with `=` and it does the maths as you type.

<img src="docs/media/clips/launcher-math.webp" alt="The launcher's calculator answering 1440 times 1.25 as it is typed: 1,800" width="722">

**Wallpapers and themes.** `Super+Shift+W` picks a wallpaper, and it arrives through a ring behind the panel.

<img src="docs/media/clips/wallpaper-change.webp" alt="A night-sky wallpaper changes to an aurora: it is clicked in the picker and spreads from a ring behind the panel" width="800">

More clips, and how each was made: [docs/media/clips/MANIFEST.md](docs/media/clips/MANIFEST.md).

## What you can check

- `kuwai check` fails when the shell, at rest, uses 5% of a CPU core or more, or holds more than 450 MB of memory of its own (more while a live wallpaper plays). It also prints what the shell and its helpers hold together; that figure is larger and has no budget yet. `kuwai promote` runs it before a change reaches your desktop.
- Every release is a signed git tag. The installer and `kuwai update-self` refuse a tag that isn't signed by a key in [release-signers/](release-signers/README), and run nothing from it.

## Install

**Already on Omarchy?** Read the [overlay and rollback guide](docs/OMARCHY.md#before-switching) first.
This changes which shell and shortcuts you use at login. It is not a second bar layered on top.

Use a terminal on Arch Linux with systemd, Git, Python and GnuPG. The desktop requires Hyprland 0.57 or newer. Run this as your normal user to preview the newest signed release and decide whether to install it.

```sh
git clone https://github.com/KitsuneKode/kuwai.git ~/Projects/kuwai && ~/Projects/kuwai/bin/kuwai-setup --deps
```

The current setup wrapper verifies the release and shows its plan before asking for system access. Check the signer against `7C78 CB85 5D50 4BDF 3E9B 74AF F150 E88B 5072 0270`. Press Enter to cancel. For a preview alone, use `--preview --deps`.

When setup confirms the login entry, log out and choose **kuwai**. On plain Arch your existing Hyprland session and `~/.config/hypr` stay in place. See [hardware evidence](docs/HARDWARE-SUPPORT.md) and the [15-minute tester checklist](docs/HARDWARE-TESTING.md).

The login screen, alarm wake-up, the AUR package, channels and uninstalling are in [docs/manual/install.md](docs/manual/install.md). Optional packages (OCR, live wallpapers, external monitor brightness, Wi-Fi and Bluetooth controls, GitHub and Gmail feeds, dictation) are listed in [packages/optional.txt](packages/optional.txt).

## Keybindings

Press `Super+/`, or hold `Super`, to see every live binding. Rebind kuwai's actions in Settings → Shortcuts. Full list: [docs/manual/keybindings.md](docs/manual/keybindings.md). How to move between windows (`Alt+Tab`, `Alt+\``), Mission Control (`Super+Tab`), workspaces, columns, screens and the island's panels, on one page: [docs/manual/getting-around.md](docs/manual/getting-around.md).

| Keys | Action |
|---|---|
| `Super+A` | Launcher (`=` calculator, `!` processes and ports, `+` packages) |
| `Super+N` / `Super+Ctrl+N` | Notifications / go to what needs you |
| `Super+Ctrl+Space` | Controls (Wi-Fi, Bluetooth, sound, Do Not Disturb) |
| `Super+V` / `Super+Shift+V` | Clipboard / clipboard pins |
| `Super+Shift+N` / `Super+Ctrl+A` | Agents / go to the agent that needs you |
| `Super+Shift+M` | Shazam — identify playing song, history & Cider / YT Music links |
| `Super+Ctrl+I` | Settings |
| `Super+Shift+T` / `Super+Shift+W` | Themes / wallpapers |
| `Super+Ctrl+Shift+U` | Software Update |
| `Super+L` / `Super+Backspace` | Lock / power menu |
| `Super+Ctrl+Enter` | Answer the island's card (a notification, an alarm) |

## Control and updates

Your session runs from the stable copy in `~/.local/share/kuwai`, kept running by `kuwai-shell.service`.

```sh
kuwai doctor        # check Hyprland, notifications, services and the shell
kuwai restart       # restart the shell (kuwai stop stops it)
kuwai logs          # follow the shell's log
kuwai version       # installed version, the commit stable runs, the channel
kuwai update-self   # move to the newest signed release and run its migrations
kuwai rollback      # go back to the previous release
kuwai demo          # a 45-second tour of the island with pretend agents
```

Working on kuwai from a clone: `kuwai channel dev` runs your clone, and `kuwai promote` moves a checked change onto stable. Something wrong: [docs/manual/doctor.md](docs/manual/doctor.md).

## Privacy

- No telemetry. Settings, history and logs stay in your home folder.
- Clipboard history and the GitHub and Gmail feeds stay off until you turn them on (`kuwai collect`), and so does the local assistant.
- While you share your screen, notifications go quiet and the island, chat apps and password managers are black for everyone watching ([what is and isn't covered](docs/manual/security.md#sharing-your-screen)).
- Root runs only its own copy of a signed release, checked again by root, and never your clone unless you pass `--trust-clone` ([docs/manual/security.md](docs/manual/security.md)).

## Documentation

- [User manual](docs/manual/README.md): install, keybindings, settings, the island, notifications, updates, looks, display, audio, the assistant, doctor and security
- [Keyboard reference](docs/KEYBOARD.md): the notch, notifications and the everyday keys without a mouse
- [Design system](docs/DESIGN.md): material, type, colour, motion and the shared components
- [Roadmap](docs/ROADMAP-public.md), [changelog](CHANGELOG.md), [security policy](SECURITY.md) and [contributing](CONTRIBUTING.md)

## Layout

```text
hypr/         Hyprland 0.57 Lua configuration (see hypr/README.md)
shell/        Quickshell shell: config/, components/, services/, modules/
shell-auth/   The polkit password prompt (kuwai-auth.service)
shell-saver/  Screensaver video player, out of the shell's process
greeter/      Optional greetd login screen
system/       Session entry and the optional alarm wake helper
bin/  lib/    The kuwai command and its helpers
themes/       17 themes, their palettes, wallpaper links and credits
packages/     Arch package lists: core, optional, fonts
packaging/    AUR PKGBUILD
site/         The website (Astro)
tests/        Python, Bun, Lua and UI rehearsal suites
```

## Licence and credits

kuwai is free software under the GNU General Public License v3.0 or later ([LICENSE](LICENSE)).

It ships Geist and Geist Mono (SIL Open Font License) and Phosphor icons (MIT). Wallpapers are not in this repository: `kuwai-theme install` downloads them to your machine, checks each against its checksum, and credits every photographer, artist and licence in `themes/*/CREDITS.txt`. Other third-party icon sets, glyph data and brand marks keep their own terms ([NOTICE.md](NOTICE.md)).

### Inspirations

Design craft, motion physics, and documentation structure take inspiration from [Sonner](https://sonner.emilkowal.ski/), [Rex](https://rex.sh/), [gyotaku](https://github.com/dmmulroy/gyotaku), [Omarchy](https://omarchy.org/), [pocket-dots](https://github.com/pocket-dots), and Panacea — see [NOTICE.md](NOTICE.md).
