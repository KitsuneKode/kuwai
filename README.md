<h1 align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="site/public/assets/brand/kuwai-wordmark.svg">
    <img src="site/public/assets/brand/kuwai-wordmark-dark.svg" alt="kuwai" width="216" height="72">
  </picture>
</h1>

<h3 align="center">Still running, or waiting for you?</h3>

<p align="center">kuwai is a free Hyprland desktop for Arch Linux, built with Quickshell. The notch at the top of the<br>screen shows which coding agent needs you, and lets you answer without leaving your window.</p>

<p align="center">
  <a href="#install">Install</a> ·
  <a href="https://kuwai.kitsunekode.in">Website</a> ·
  <a href="docs/manual/README.md">Manual</a> ·
  <a href="CHANGELOG.md">What's new</a> ·
  <a href="#why-is-it-free">Why is it free?</a>
</p>

<p align="center">
  <img src="docs/media/clips/agent-ask-allow.webp" alt="An agent asks to run a build command; its orange capsule opens the Agents panel, Hold to allow is held, and the pane prints the build" width="760">
</p>

<p align="center"><a href="https://kuwai.kitsunekode.in/#film">Watch a day on kuwai</a>, a film of under a minute with sound.</p>

**Who it's for.** People on Arch Linux who work with coding agents, several screens or other computers, and want one place that says what needs them. You don't need an agent to use it.

**What comes with it.** The notch, which we call the island, also takes a file you drop on it and sends it to your phone, controls your music, and gets out of the way when a game starts. Windows, launcher, notifications, settings, lock screen and login screen come in the same design.

**What's different**

- You read an agent's command and choose Allow or Deny [from the notch](https://kuwai.kitsunekode.in/agents/). Risky ones have to be held.
- Hyprland hides [listed chat and password apps, notifications and the island](https://kuwai.kitsunekode.in/screen-sharing/) in supported captures. Browser tabs, unlisted apps such as Teams, external menus and tooltips, physical displays and direct GPU capture can still show private content. Sound and anything you send yourself stay outside the cover. Screenshots and Mission Control can briefly lift it. [Capture timing and other limits](docs/manual/security.md#sharing-your-screen)
- It adds a choice at login beside the Hyprland setup you have, and shows what it would change before it changes it. On Omarchy it takes over the shell instead.

It's young, one person builds it, and it has lived on one laptop with NVIDIA graphics. [Omarchy, Dux (DankMaterialShell), Noctalia, Caelestia or end-4 may suit you better](https://kuwai.kitsunekode.in/compare/).

## What you can do with it

**Answer an agent from any window.** Its mark turns orange. Read the command, then choose **Deny**, or hold **Allow** when it deletes files, forces something or needs root. `Super+Ctrl+A` takes you to its terminal instead. `kuwai agents connect claude` adds one agent; sixteen can be connected this way. [Your coding agents](docs/manual/agents.md)

<img src="docs/media/clips/agent-jump.webp" alt="An agent's capsule turns orange while a notes window is open; Super+Ctrl+A slides the screen to the agent's pane and its question" width="780">

**Send it to your phone.** Drag a file, a picture or some text onto the island and drop it on **My phone** or **Someone nearby**. What others send you waits for your yes. A phone uses the LocalSend app or just its browser, over your own Wi-Fi, with no account. [Send and receive files](docs/manual/sharing.md)

**Keep what you find.** Share a link from your phone and it lands in a bucket. Sort them, then copy the whole list for a coding agent, or let your agents read it. [Buckets](docs/manual/buckets.md)

**Move without the mouse, or with it.** `Super+Tab` shows every workspace; type to find a window. Drag a floating window to an edge for half the screen, to a corner for a quarter. Hold `Super` to see every shortcut. [Getting around](docs/manual/getting-around.md)

**Plug in a screen.** The island asks which side it sits on and remembers. A new scale or refresh rate goes back by itself after 16 seconds unless you keep it. `Super+Ctrl+.` moves a whole workspace across. [Use a second monitor](docs/manual/second-monitor.md)

**Play.** The island leaves the game's screen, ordinary notifications wait, and your other screen keeps its controls. `Super+G` opens a small game bar. [Games](docs/manual/games.md)

**Work on your other computers.** Every host in your `~/.ssh/config` is in the launcher and under **System → Network**. It opens in a terminal that comes back after a dropped connection, and the notch says when a long command there ends or something needs you. Drop a file on the notch to send it there. Nothing is installed on the other computer ([how it works](docs/manual/computers.md)).

**Find anything.** `Super+A` finds apps, windows, files and settings. `=` does sums as you type, `+` finds packages, `!` finds the process holding a port.

<img src="docs/media/clips/launcher-math.webp" alt="The launcher's calculator answering 1440 times 1.25 as it is typed: 1,800" width="722">

**Read a message without switching.** Important ones peek out of the island. Pull one down to read and reply, push it up to put it away. [Notifications](docs/manual/notifications.md)

<img src="docs/media/clips/notification-pull.webp" alt="A message peeks out of the notch and is pulled down to open with Open and Reply buttons" width="620">

**Make it yours.** 17 themes, light, dark or by the time of day, and your terminal, editor and other apps follow. [Looks](docs/manual/looks.md)

<img src="docs/media/clips/wallpaper-change.webp" alt="A night-sky wallpaper changes to an aurora: it is clicked in the picker and spreads from a ring behind the panel" width="800">

The agents in these clips are pretend ones from `kuwai demo`. [How each clip was made](docs/media/clips/MANIFEST.md)

## Install

You need Arch Linux with systemd, Git, Python and GnuPG, and Hyprland 0.57 or newer. kuwai adds a session of its own at login and leaves `~/.config/hypr` alone.

> **On Omarchy?** kuwai takes over the shell and the shortcuts there. Read [Before switching](docs/OMARCHY.md#before-switching) first.

**1. See what it would change.** This downloads kuwai, checks the newest signed release and shows the plan. It installs nothing.

```sh
git clone https://github.com/KitsuneKode/kuwai.git ~/Projects/kuwai && ~/Projects/kuwai/bin/kuwai-setup --preview --deps
```

**2. Install it.** Run it as yourself, not as root. It shows the plan again and waits for your yes; Enter alone cancels.

```sh
~/Projects/kuwai/bin/kuwai-setup --deps
```

**3. Log out and choose kuwai.** Then run `kuwai demo` for a 45-second tour with pretend agents, and read [Your first ten minutes](docs/manual/first-ten-minutes.md).

Every release is signed by `7C78 CB85 5D50 4BDF 3E9B 74AF F150 E88B 5072 0270`. An unsigned one is refused before anything in it runs. [How a release is checked](docs/manual/install.md#how-a-release-is-checked)

### Before you say yes

**Can I go back?** Your old session stays at login: choose it. `kuwai rollback` undoes a kuwai update. `~/.local/share/kuwai/install.sh --uninstall` puts back the files and services kuwai replaced, and your packages, notes and settings stay. [Remove kuwai](docs/manual/uninstall.md)

**Will it work on my machine?** It has lived on one Intel and NVIDIA laptop with an external screen. Other machines are tested with stand-ins, which can't prove that yours wakes from sleep. [What has been tested, and what hasn't](docs/HARDWARE-SUPPORT.md) · [Test it on yours in 15 minutes](docs/HARDWARE-TESTING.md)

**What does it know about me?** It sends no telemetry and needs no account. Clipboard history, the GitHub and Gmail feeds and the local assistant are off until you turn them on. [Security and privacy](docs/manual/security.md)

**Do I need coding agents?** No. Everything else works without them.

## Numbers you can check

| | Measured | Check it yourself |
| --- | --- | --- |
| Memory | 250–380 MB for the shell, 350–570 MB with its helpers | `kuwai check` prints both, and fails above 450 MB for the shell |
| Processor at rest | about 1% of one core | `kuwai check` fails above 5% |
| Tests | over 9,600 Python and Bun tests, plus 75 Lua tests | `bun test`, `python -m pytest --collect-only tests`, `tests/hypr/run` |
| Screens | over 1,400 scenes to check at three text sizes for clipped or unreadable text | `bin/kuwai-rehearse` |

Measured in December 2026 on the laptop above.

## Keys to start with

| Keys | What they do |
|---|---|
| Hold `Super` | Show every shortcut, and search them |
| `Super+A` | Find anything |
| `Super+Tab` | See every workspace |
| `Super+Ctrl+A` | Go to the agent that needs you |
| `Super+Ctrl+N` | Go to whatever needs you |
| `Super+Ctrl+Space` | Wi-Fi, Bluetooth, sound, Do Not Disturb |
| `Super+V` | Clipboard |
| `Super+Ctrl+I` | Settings |
| `Super+L` / `Super+Backspace` | Lock / sleep, restart, shut down |

Change any of them in **Settings → Shortcuts**. [All of them](docs/manual/keybindings.md)

## Looking after it

```sh
kuwai doctor        # what's wrong, and how to fix it
kuwai restart       # restart the island; your windows stay open
kuwai update-self   # move to the newest signed release
kuwai rollback      # go back to the one before
kuwai help          # everything else
```

Updates to Arch, the AUR and Flatpak are in **Software Update** (`Super+Ctrl+Shift+U`). It shows what changed in each AUR recipe before anything is built. [Something broke](docs/manual/something-broke.md)

## Works well with

Four separate projects by the same author. kuwai runs without any of them.

| | |
| --- | --- |
| [kirX](https://github.com/KitsuneKode/kirx) | Answer Claude Code and Codex in kitty from the island |
| Reaper | Capture, mark up and record the screen |
| Shuush | Hold a key, speak, and the words are typed |
| Shiori | Search your files and screenshots by what's in them |

## Read more

- [The manual](docs/manual/README.md): every part, one page each
- [How it's designed](docs/DESIGN.md): material, type, colour and motion
- [What it protects, and what it can't](docs/THREATS.md)
- [How it is built](docs/ARCHITECTURE.md) · [Extend it](docs/EXTENDING.md) · [Contribute](CONTRIBUTING.md) · [Roadmap](docs/ROADMAP-public.md) · [Report a security problem](SECURITY.md)
- For agents: [llms.txt](https://kuwai.kitsunekode.in/llms.txt)

<details>
<summary>What's in this repository</summary>

```text
hypr/         Hyprland 0.57 configuration, in Lua (see hypr/README.md)
shell/        The island, panels, notifications and lock screen (Quickshell, QML)
shell-auth/   The password prompt
shell-saver/  Screensaver video player, in its own process
greeter/      Optional login screen
system/       Session entry, alarm wake-up and optional tuning
bin/  lib/    The kuwai command and its helpers
themes/       17 themes, their palettes, wallpaper links and credits
packages/     Arch package lists
packaging/    AUR recipe
site/         The website
tests/        Python, Bun, Lua and screen tests
```

</details>

## Why is it free?

So you can change it. If one thing about your desktop bothers you every morning, you should be able to open the code and fix it, then share your version. kuwai is [free software under the GPL, version 3 or later](LICENSE), and there is no paid edition.

One person builds it. What helps most, in this order:

1. [Try it on your machine](docs/HARDWARE-TESTING.md) and say what happened, above all with a dock, an AMD card or a second screen.
2. Show it to someone whose agent is waiting for them right now.
3. [Buy a coffee](https://buymeacoffee.com/kitsunekode). It pays for time to test updates and write the manual.

## Credits

kuwai ships Geist and Geist Mono (SIL Open Font License) and Phosphor icons (MIT). Wallpapers aren't in this repository: `kuwai-theme install` downloads them, checks each one, and credits every photographer, artist and licence in `themes/*/CREDITS.txt`. Other icon sets, glyph data and brand marks keep their own terms ([NOTICE.md](NOTICE.md)).

Design craft, motion and documentation learned from [Sonner](https://sonner.emilkowal.ski/), [Rex](https://superlogical.com/rex), [gyotaku](https://github.com/xevrion/gyotaku), [Omarchy](https://omarchy.org/), [pocket-dots](https://github.com/diegoMalagrida/pocket-dots) and Panacea. See [NOTICE.md](NOTICE.md).
