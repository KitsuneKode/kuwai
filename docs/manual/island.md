# Island

The island is kuwai's top-edge status surface. At rest it shows workspaces, the clock, status, and any active live item (timer, recording, dictation, or media). Hovering reveals a glance row; clicking or pulling down grows the full panel.

## Bar modes and rest styles

- Switch between **Island** (default) and **Waybar**: `Settings → Bar & Island`, or `kuwai bar island|waybar`.
- Toggle rest density (`minimal` vs `full`): `Super+Ctrl+Alt+I`.
- Tuck or untuck the island: `Super+Alt+Shift+I`.
- Peek details while in minimal mode: `Super+Alt+I`.
- Try every island state without real agents: `kuwai demo` (`--fast`, `--step`, or `--screen NAME`).

## Capsules and sections

Background activity floats beside the notch in separate capsules (Settings → Bar & Island → *Separate pills*):

- **Agents** (left): each provider's mark once, the three most used (one that needs you always among them), and one dot for their state (orange: one needs you, red: one failed, blue: working, green: done). No count. An agent that needs you lights this capsule, never a second one and never the centre; ignored, its halo pulses about every 90 s. A finished one flashes it green once and waits in the Agents panel, never as a notification. Hover lists every agent, one line each (it scrolls past six or seven).
- **Usage limits** (right): one mark for every account that is near, at or past a limit, with a live countdown to its reset. Hover lists every account's Session and Weekly: how much is used and when it resets.
  Hover it for every account's Session and Weekly windows, the most urgent account first: a bar each, how much is left and when it resets (six lines at most; click an account for Usage on it).
- **System news** (updates available, high CPU/temperature/memory warning, or idle projects when `sweep` is installed).
- **Minimised windows** (`Super+O`).

**Agents, Usage, System, and Cleanup** share one header strip inside the island. Switch between them by clicking the strip or pressing **`Alt+1`** through **`Alt+4`**.

- **Agents (`Super+Shift+N`, `Alt+1`)**: Lists kitty/kittymux panes, T3 Code threads, and desktop agents reporting through `bin/kuwai-agent-hook`, waiting items first. `Super+Ctrl+A` jumps straight to the waiting agent. Native `PermissionRequest` hooks (Claude Code/Codex via kittymux) and T3 operate tokens let you click Allow or Deny without typing keystrokes into a pane.
- **Usage (`kuwai usage`, `Alt+2`)**: Per-account limit bars and reset countdowns plus local token spend (`bin/kuwai-spend`).
- **System (`kuwai system`, `Alt+3`)**: four sections, Overview, Activity, Network and Security (GPU, Screen time and Ports are switches inside them). Overview's CPU, GPU and Battery cards open a detail view (`1`, `2`, `3` jump between them; `Esc` or `←` goes back): package power from RAPL against its sustained and burst limits, P- and E-core clocks, throttling and undervolt; whether the NVIDIA card is asleep and what holds it awake (a display, or processes with `/dev/nvidia*` open); battery health, cycles and wakeups. `bin/kuwai-power-probe` reads these only while a detail view is open. On Lenovo laptops with conservation mode, the battery detail and Power offer **Limit charge to 80%** and **Top up once** (`bin/kuwai-battery-limit`). Activity and Ports filter as you type (a letter, `/` or `Ctrl+F`; `Esc` clears, then leaves), and memory is counted by app (browsers once).
- **Cleanup (`Alt+4`)**: Unused agent skills (30/90/180 days) with token counts and Trash + **Put back**, recoverable tool caches (`bin/kuwai-storage`; Docker and the systemd journal are listed "check first" with the commands that shrink them: only `docker image prune` and `docker builder prune` can be run from the panel, after a second click; volumes, stopped containers and the system journal are commands to copy), and idle project builds when `sweep` is installed (`bin/kuwai-sweep`; hold a project to move its build folders aside into its own Sweep trash folder).

**Files (Shiori)** opens from the launcher (*Files (Shiori)*): a file finder in the island that searches by kind, source and date, folds finished words into chips, shows images and screenshots as a grid (`Tab` switches), and previews the chosen file beside the list. A file sent to the Trash waits behind an Undo. It needs Shiori's `kura` helper on your `PATH`, which runs only while the panel is open.

The launcher also asks Shiori as you type (three letters, or `f ` / `/` for files alone) and lists files, screenshots, meetings, dictations and notes under apps and actions. Files opens on a **Recents** shelf with All, Files, Shots, Meetings and Dictations filters (`Alt+1`–`5`).

Custom capsules can also be published from scripts with `kuwai capsule set NAME --text "…"`.

## Bitwarden in the launcher

Press `Super+A` and type `pw ` (including the space), then part of a login’s
name, username or folder. For example, `pw github work` can narrow two GitHub
logins to the one in your Work folder. Use the arrow keys to choose a login.

| Press | Copy |
| --- | --- |
| `↵` | Password |
| `Alt+↵` | Username |
| `Ctrl+↵` | Current one-time code, if the login has one |

Right-click a login for the same choices. Paste within 30 seconds. A later
copy stays put. [Vault privacy](security.md#bitwarden-copies) covers sharing
and clipboard history.

The launcher uses the optional [rbw](https://github.com/doy/rbw) client.
On Arch, install it with `sudo pacman -S rbw`. Set your email with
`rbw config set email you@example.org`, then run `rbw login`. For a graphical
prompt under Wayland, run `rbw config set pinentry pinentry-qt` or use
`pinentry-gnome3` in its place.

If the vault is locked, choose **Unlock Bitwarden**. Enter your master
password in the separate pinentry prompt, then reopen the launcher and
type `pw ` again.

## Gestures and the menu

| On | Do | What happens |
|---|---|---|
| a capsule | swipe up | hides it until its state changes (a new agent, another limit) |
| a capsule | swipe left | dismisses it (music goes back into the notch); on a capsule taking turns, it steps back instead |
| the agents or usage capsule | swipe right, swipe left, or ← → | the next or previous waiting agent or limit |
| the notch | swipe right or down | brings hidden capsules back |
| the notch, while music plays | swipe left | music moves out into its own capsule; swipe right brings it back |
| the notch | right-click | a menu: Settings, Wi-Fi, Bluetooth, Sound, Notifications, Show hidden (N), Do Not Disturb. Arrow keys, Home/End, the first letter and Enter work; Esc or a click anywhere else closes it |
| a capsule | click | opens its panel (Agents, Usage, Now Playing) |
| a capsule | right-click | its second action: agents go to the one waiting, usage opens that account, music plays or pauses |

The notch keeps to one main item and at most two capsules a side, with no counts at rest: when a side has more, its second capsule turns slowly through them (hover holds it, ← → or a sideways swipe turns it by hand). Swipe one up to ignore just that one; its side's bud brings it back.

## Usage limits in the notch

`bin/kuwai-usage --watch` reads usage data from T3 Code (over localhost using a read-only token), local Devin CLI profiles, or kittymux's `agent-usage.json` fallback.

- **Approaching** (window ≥ 80%, configurable in `Settings → Island Behaviour`): shows one moment once per window per reset period, remembered in `~/.local/state/kuwai/limits-told.json`.
- **Used up** (100%): shows a moment and keeps an orange ring with the soonest reset time beside the notch until the window resets.
- **Setting up T3 Code tokens (optional):**

```sh
umask 077; mkdir -p ~/.local/state/kuwai
t3 auth session issue --scope orchestration:read --scope diagnostics:read --label kuwai-usage --ttl 365d --token-only > ~/.local/state/kuwai/t3-token
```

To answer T3 permission requests from the notch, issue a separate operate token (`~/.local/state/kuwai/t3-operate-token` at mode `0600`, or store it in the system keyring with `secret-tool store --label kuwai service kuwai key t3-operate-token`).

## Media and Now Playing

- While media plays, the rest row shows album art and live levels (if enabled in `Settings → Bar & Island`). Paused tracks show art and a still silhouette beside the clock.
- Click the media card or hover to open **Now Playing** with a seek bar and transport controls (`Space` play/pause, `←`/`→` ±10 s, `Shift+←`/`→` ±30 s, `N`/`P` next/prev, `S` shuffle, `R` repeat).
- **Lyrics** (the quote button, or `Y`) shows synced lyrics from LRCLIB that follow the song; click a line to jump there. Nothing is asked unless the view is open.
- **Picture-in-picture** appears to the right of Next for recognized videos with one matching non-private window. Keep the video tab selected. Firefox and Zen use their built-in `Ctrl+Shift+]` shortcut. Chrome and Chromium need [Google's Picture-in-Picture extension](https://chromewebstore.google.com/detail/picture-in-picture-extens/hkgfoiooedgoejojocmhlaklaeopbecg) with `Alt+P` assigned. The website can still block PiP.
- For **mpv and VLC**, PiP pins the player in the lower-right corner of its monitor. Press it again to restore the window. **CC** toggles the selected subtitles (`V` in mpv, `Shift+V` in VLC); choose a subtitle track in the player first. Browser players don't expose a standard captions toggle, so use the site's own CC menu. The island doesn't claim to know whether captions are on.
- `bin/kuwai-player` provides one player-specific action (`L`): Cider love rating (via Cider's local API, token in keyring via `kuwai player cider-token`) or copying the current timestamped URL from supported browsers.

### Identify music

Press `Z` in Now Playing to open Shazam, then click the blue button to
listen to the current audio output. Recognition uses SongRec and sends
an audio fingerprint to Shazam. While listening, the bars reflect output
levels. Click Stop or right-click the listening island to cancel.

Search the history by title, artist or album. Repeated matches share one
row. `kuwai-shazam prune` combines old duplicates by track key and makes
a backup before rewriting a changed file. Deleting a song removes its row.

## Privacy dots and cards

- **Privacy dots** beside status show active microphone (orange), camera (green), and screen share/recording (purple), naming the process on hover.
- **Cards** for ringing alarms, due reminders, finished timers, and connecting audio devices grow out of the notch. Answer them from the keyboard with `Super+Ctrl+Enter` (the same key reaches the toasts and the capsules when no card shows; see [KEYBOARD.md](../KEYBOARD.md)), or dismiss the newest with `Super+Shift+Backspace`.
- **Settings**: open with `Super+Ctrl+I`, from the launcher, or `kuwai settings`.

## Apps hidden in the tray

- The tray (in the hover view) holds every app's tray icon from the moment the shell starts; an app that started before any tray existed (Electron apps such as Cider) only shows after you restart it once.
- Opening an app that is closed to its tray icon (from the launcher, its Frequent row, or the assistant) brings its window back through the tray icon, as clicking the icon would, instead of starting it a second time. A music player with no tray icon is raised through its media controls. An app with a tray icon and a window open is focused. Every other app opens as before.
