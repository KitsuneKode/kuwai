# Settings

Open Settings with **`Super+Ctrl+I`**, from the launcher (`Settings`, or any setting name such as `idle`, `screensaver`, or `24-hour`), or with `kuwai settings [section]`.

Changes apply immediately and are stored in `~/.config/kuwai/settings.json`, validated against [shell/config/settings-schema.json](../../shell/config/settings-schema.json). Every modified row shows a reset action to return to its schema default.

## Keep Settings or Agents open

Use **Open in a window** in the header or press **Ctrl+Shift+O**. Your page, search and selection go with you. Use the same key or **Back to the notch** to return. In a narrow window the button beside Search shows the pages.

**Super+Ctrl+I** and **Super+Shift+N** focus an existing Settings or Agents window. Escape clears a search. **Super+Q** closes the window. Locking closes both.

Both start in the notch. To change that, choose **Settings → Island → Panels** and set **Open Settings in** or **Open Agents in**. For just this time, run `kuwai settings --window [section]` or `kuwai agents --window`.

## Sections

| Section | ID (`kuwai settings <id>`) | What it configures |
| --- | --- | --- |
| Account | `account` | Picture, name, password, fingerprint, automatic login, groups |
| Appearance | `appearance` | Dark, light or by time of day; fonts and text rendering |
| Lock Screen | `lock` | Six faces with a live preview; clock style, weight, size, position and color; the picture; what shows |
| Screensaver & Wallpaper | `saver` | When it starts, its look, live wallpaper, how a wallpaper changes |
| Island | `island` | Shape, what shows at rest and on hover, capsules beside it, per-screen choices, recording controls (`bar` still opens it) |
| Notifications | `notifs` | Quiet hours, where they appear, fullscreen, message privacy, how long they stay |
| Launcher & Clipboard | `launcher` | Web search, pinned apps, short names, clipboard order |
| Agents & Assistant | `agents` | Which agents show, limit alerts, daily budget, the local assistant |
| Displays & Workspaces | `displays` | Arrangement (left, right, mirror), scale, refresh rate, screen text, color profile, workspaces on several screens |
| Sound | `sound` | Outputs in order, EQ, volume limits |
| Keyboard | `keyboard` | Layouts, input method, key repeat, F7 to F10, the Mac key set |
| Shortcuts | `shortcuts` | Find, change and reset any shortcut |
| Mouse & Trackpad | `pointer` | Trackpad gestures, speed, scrolling, clicks, thumb buttons, hot corners (`input` still opens it) |
| Dictation & Meetings | `dictation` | Listening, cleanup, corrections, meetings in the island |
| Time & Alarms | `time` | 24-hour clock, seconds, reminders, alarms, breaks and bedtime |
| Accessibility | `motion` | Screen reader, magnifier, reduce motion, contrast, transparency, larger controls, text size |
| Power & Idle | `power` | Dim, lock, screen off and sleep times; performance; Caffeine; graphics |
| Software Update | `updates` | How often it checks, Flatpak, AUR approvals |
| About | `about` | Export, import and reset your settings; backups; hardware; health check |

## Command-line settings

Use `kuwai set` and `kuwai get`:

```sh
kuwai get                       # print current settings.json
kuwai get clock24               # read one key
kuwai set clock24 false         # update one key immediately
kuwai set textScale 1.25        # scale UI text (1.0 to 2.0)
```

## Background collection (`kuwai collect`)

Clipboard history and GitHub/Gmail notification feeds are off by default and stored in `~/.config/kuwai/collect.conf`:

```sh
kuwai collect                   # show current clipboard and feeds state
kuwai collect clipboard on|off  # enable or disable kuwai-clipboard.service
kuwai collect feeds on|off      # enable or disable kuwai-feeds.service
```

## Desktop modes and automatic features

Desktop look modes (`hypr/kuwai/modes.lua`) and Hyprland automatic features (`hypr/kuwai/features.lua`) are controlled separately from `settings.json`:

```sh
kuwai mode list                       # focus · default · glass · gaming · battery
kuwai mode glass                      # switch desktop mode
kuwai appearance dark|light|auto      # auto: light by day, dark by night
kuwai motion full|reduced|off         # Hyprland motion tier
kuwai feature                         # list automatic Hyprland features
kuwai feature wobble off              # disable one automatic feature
kuwai gpu auto|nvidia|intel           # choose compositor GPU for the next login
kuwai ssh-agent bitwarden              # ssh/git use Bitwarden's agent (gcr · 1password · none)
kuwai ssh-agent none                   # leave the choice to your next login session
```

On a laptop with two graphics cards, the NVIDIA card should sleep on battery. If it can't, kuwai tells you once per trip, about a minute and a half after you unplug: which app uses it, or that the desktop does, and about how much battery time you get back. A trip ends when the laptop has been plugged in for five minutes. It stays silent when a screen is connected to that card, or when power saving for the card isn't set up ([System tune](system-tune.md)).

See [docs/SETTINGS.md](../SETTINGS.md) for the full schema and concurrency contract.

Type what you want in the search field, in your own words ("make text bigger", "stop my laptop from sleeping").
A changed setting has a reset arrow beside it, **Undo** (Ctrl+Z) puts the last change back, **Reset page** resets the
page you're on, and typing `changed` lists everything that isn't at its default. **About → Your settings** exports
every choice to one file and imports it on another computer; what you had is kept beside it.
