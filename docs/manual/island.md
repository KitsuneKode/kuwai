# Island

The island is kuwai's top-edge status surface. At rest it shows workspaces, the clock, status, and any active live item (timer, recording, dictation, or media). Hovering reveals a glance row; clicking or pulling down grows the full panel.

## Bar modes and rest styles

- Switch between **Island** (default) and **Waybar**: `Settings → Island`, or `kuwai bar island|waybar`.
- Toggle rest density (`minimal` vs `full`): `Super+Ctrl+Alt+I`.
- Tuck or untuck the island: `Super+Alt+Shift+I`.
- Press **Super+Alt+I** to open details with keyboard focus. Tab through the controls, press Enter or Space to activate one, and press Escape to return. Hovering leaves the keyboard with your app.
- Hover over the eye to preview hidden activity. Click once to keep the list open. Choose an item to restore it or select **Show all hidden**. Click the eye again or press Escape from the keyboard menu to close it.
- Each provider with an available account gets a ring in provider order. When accounts change, the most constrained usable account supplies its readings. Select the ring for that provider in Usage. **+N** opens Usage when the remaining rings do not fit.

- Try every island state without real agents: `kuwai demo` (`--fast`, `--step`, or `--screen NAME`).

## Long commands

Set **Settings → Island → Finished commands** to choose how long a command must run. In a background Kitty pane with shell integration, the notch briefly shows the percentage the program reports through OSC 9;4. Click to go back to the pane. Progress needs Kitty’s tab bar watcher and an available notch. Older versions and commands without a measured percentage still get the usual finish notice. Turn the setting off to silence both.

## Capsules and sections

At rest the notch keeps to **Only what needs you**: a question from an agent, a problem, your own timer and a count of
finished tasks. Working agents, limits and updates wait inside until you open it. Turn that off in **Settings → Island** to
see every activity, as described below.

By default, a waiting question follows the active screen in this mode. Open Agents and the mark clears while you read. Your per-screen activity choices still apply. If T3 Code stops answering, its last list shows the time it was checked. Decisions wait for a fresh list.

Background activity floats beside the notch in separate capsules (Settings → Island → *Separate pills*):

- **Agents** on the left use a blue dot for work in progress, amber for a request, red for a failure and green for completion. Hover to read the list. Grouping keeps the status colors and softens the border.
- **Usage limits** on the right show amber near the limit and red when a window is spent. Hover to check session and weekly usage, or select an account to open Usage.
- **System news** (updates available, high CPU/temperature/memory warning, or idle projects when `sweep` is installed).
- **Minimised windows** (`Super+O`).

Press `Super+H` to go through everything that's live, one at a time: again for
the next, `Shift` for the one before, `Enter` to open it, `Space` to pause or
stop it, `Esc` to close. Hold the keys and let go to open the one you stopped
on. Scrolling or swiping on the notch or a capsule goes through the same list.

If several activities share a pill, hover to see the list. Both sides use the same rule. Under **Settings → Island →
Cycle stacked pills**, **On change** shows each item once, then returns to
the priority item. **Manual** waits for you. **Always** keeps cycling.
Automatic changes pause while you interact, while an urgent item needs your
attention, or when Reduce Motion is on.

When a job temporarily pauses locking, the menu shows the end time under
**Keep unlocked**. You can end that hold early or lock manually.

**Notifications, Agents and Usage** share one header strip: what wants your attention. **System and Cleanup** share another: how the machine is doing. Click a section, press **`Alt+1`** to **`Alt+3`**, or step with **`Alt+←`** and **`Alt+→`**. A count beside Notifications is unread alerts; beside Agents, the agents waiting for you.

- **Agents (`Super+Shift+N`, `Alt+2`)**: Lists kitty/kittymux panes, T3 Code threads, and agents in other terminals once connected (`kuwai agents connect NAME`), waiting items first. `Super+Ctrl+A` jumps straight to the waiting agent. Native `PermissionRequest` hooks (Claude Code/Codex via kittymux) and T3 operate tokens let you click Allow or Deny without typing keystrokes into a pane.
- **Usage (`kuwai usage`, `Alt+3`)**: Per-account limit bars and reset countdowns plus local token spend.
- **System (`kuwai vitals`)**: four sections, turned with `[` and `]`: Overview, Activity, Network and Security (GPU, Screen time and Ports are switches inside them). Overview's CPU, GPU and Battery cards open a detail view (tabs at the top change between them; `Esc` goes back): package power from RAPL against its sustained and burst limits, P- and E-core clocks, throttling and undervolt; whether the NVIDIA card is asleep and what holds it awake (a display, or processes with `/dev/nvidia*` open); battery health, cycles, wakeups and the last sleep (how long, and how much battery it used). These are read only while a detail view is open. Where your laptop allows it, Power offers **Limit charge to 80%** and the battery detail **Top up once** ([which laptops](hardware.md#stop-charging-at-80)). Activity and Ports filter as you type (a letter, `/` or `Ctrl+F`; `Esc` clears, then leaves), and memory is counted by app (browsers once). Open a row to stop it: hold **Hold to stop**, or answer the question where something would be lost.
- **Cleanup** (`Alt+2` from System) opens Review. Use Ctrl+Tab to cycle through Review, Projects, Caches, Skills and Recovery. Review shows what can move and why other items stay. **Keep** protects a download group until you unpin it. **Show** opens the location. Caches uses the tool’s own clearing command and can remove files permanently. Recovery covers recorded Trash moves, not these permanent operations.

In Skills, the time filter reflects available history. Unmeasured usage can’t prove a skill is obsolete. Shared or linked skills stay out of bulk selection. Space selects an eligible skill. Delete opens a confirmation with Cancel focused. Removing a skill can affect future sessions.

Under Projects, Enter opens the selected project in Sweep. Hold Backspace to move eligible build folders to project trash. Kuwai checks again for activity and only moves safe folders after 30 idle days. Worktrees and protected projects stay available for review. If the count has expired or the projects folder changed, choose **Count again**. Project trash still occupies disk space. **Recovery** lists individual batches from Cleanup and recorded Sweep moves. Close active projects before restoring. Undo applies only to the batch you just moved. If a destination is occupied, Recovery keeps that item for another try. A link goes back with its original target. A missing receipt requires checking desktop Trash or the project’s own trash folder.

For sign-in notifications, **Copy** copies only the detected code temporarily. The desktop needs the code in the notification or in the enabled Gmail feed. A hidden or truncated phone or browser preview can omit it. Kuwai never opens a sign-in link to find the code.

Open **Files (Shiori)** from the launcher to search by kind, source or date. Shiori turns completed filters into chips and previews the selected file beside the list. Press `Tab` to switch between list and grid. After choosing **Move to Trash**, press `Ctrl+Z` to undo it before the timer expires or you close the panel. If a search fails, press `Enter` to try again.

Install Shiori File Finder (`shiori-finder`). The island checks `~/.local/bin` and then `PATH` for the finder, skipping the unrelated Shiori bookmark manager. To use a custom build, set `SHIORI_BIN` to its executable path. This override takes priority over automatic detection.

The launcher also asks Shiori as you type (three letters, or `f ` / `/` for files alone) and lists files, screenshots, meetings, dictations and notes under apps and actions. Files opens on a **Recents** shelf with All, Files, Shots, Meetings, Dictations and Notes filters (`Alt+1`–`6`).

Custom capsules can also be published from scripts with `kuwai capsule set NAME --text "…"`.

## Skills in the launcher

Press `Super+A`, type `skill ` and a word: `skill review` finds the skills whose name
or description fits, in every coding agent on this computer. Claude Code's plugins
count too, as `/plugin:skill`. An ordinary search shows up to three that fit.

`↵` copies the skill the way the agent takes it, `/review`, or `$review` for Codex.
When you opened the launcher from a terminal with an agent, or from T3 Code, the
island says where to paste it. kuwai doesn't type it for you. An agent you switched
off in **Settings → Agents & Assistant** isn't listed.

## Bitwarden in the launcher

Press `Super+A` and type `pw ` (including the space), then part of a login’s
name, username or folder. For example, `pw github work` can narrow two GitHub
logins to the one in your Work folder. Use the arrow keys to choose a login.

| Press | Copy |
| --- | --- |
| `↵` | Password |
| `Alt+↵` | Username |
| `Ctrl+↵` | Current one-time code, if the login has one |

Right-click a login or press `Ctrl+.` for the same choices. Wait for the
launcher to close, then paste within 30 seconds. If a field is unavailable,
the launcher stays open. Press Enter to reload logins. A later copy stays
put. [Vault privacy](security.md#bitwarden-copies) covers sharing and
clipboard history.

The launcher uses the optional [rbw](https://github.com/doy/rbw) client.
On Arch, install it with `sudo pacman -S rbw`. Set your email with
`rbw config set email you@example.org`, register with `rbw register` if your
server requires it, then run `rbw login`. For a graphical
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
| the notch or a capsule | scroll, or swipe sideways on a touchpad | goes through everything that's live |
| the notch | swipe right or down | brings hidden capsules back |
| the notch, while music plays | swipe left | music moves out into its own capsule; swipe right brings it back |
| the notch | right-click | a menu: Settings, Wi-Fi, Bluetooth, Sound, Notifications, Show hidden (N), Do Not Disturb. Arrow keys, Home/End, the first letter and Enter work; Esc or a click anywhere else closes it |
| a capsule | click | opens its panel (Agents, Usage, Now Playing) |
| a capsule | right-click | its main action: music and timers pause, a pinned result is copied, usage and updates check again, agents go to the one waiting |
| a capsule | middle-click | puts it aside until it changes |

The notch keeps to one main item and at most two capsules a side, with no counts at rest: when a side has more, its second capsule turns slowly through them (hover holds it, dragging it sideways turns it by hand). Swipe one up to ignore just that one; its side's bud brings it back.

## Usage limits in the notch

kuwai reads usage data from T3 Code (over localhost using a read-only token), local Devin CLI profiles, or kittymux's `agent-usage.json` fallback.

- **Approaching** (window ≥ 80%, configurable in `Settings → Island`): shows one moment once per window per reset period, remembered in `~/.local/state/kuwai/limits-told.json`.
- **Used up** (100%): shows a moment and keeps an orange ring with the soonest reset time beside the notch until the window resets.
- **Setting up T3 Code tokens (optional):**

```sh
umask 077; mkdir -p ~/.local/state/kuwai
t3 auth session issue --scope orchestration:read --scope diagnostics:read --label kuwai-usage --ttl 365d --token-only > ~/.local/state/kuwai/t3-token
```

To answer T3 permission requests from the notch, issue a separate operate token (`~/.local/state/kuwai/t3-operate-token` at mode `0600`, or store it in the system keyring with `secret-tool store --label kuwai service kuwai key t3-operate-token`).

## Media and Now Playing

- While media plays, the rest row shows album art and live levels (if enabled in `Settings → Island`). Paused tracks show art and a still silhouette beside the clock.
- Click the media card or hover to open **Now Playing** with a seek bar and transport controls (`Space` play/pause, `N`/`P` next and previous; `Tab` and the arrows reach every button; on the seek bar `←`/`→` move ±10 s, with `Shift` ±30 s; `?` lists the keys).
- **Lyrics** (the quote button) shows synced lyrics from LRCLIB that follow the song; click a line to jump there. Nothing is asked unless the view is open.
- **Picture-in-picture** appears to the right of Next for recognized videos with one matching non-private window. Keep the video tab selected. Firefox and Zen use their built-in `Ctrl+Shift+]` shortcut. Chrome and Chromium need [Google's Picture-in-Picture extension](https://chromewebstore.google.com/detail/picture-in-picture-extens/hkgfoiooedgoejojocmhlaklaeopbecg) with `Alt+P` assigned. The website can still block PiP.
- For **mpv and VLC**, PiP pins the player in the lower-right corner of its monitor. Press it again to restore the window. **CC** toggles the selected subtitles (`V` in mpv, `Shift+V` in VLC); choose a subtitle track in the player first. The island doesn't claim to know whether those are on.
- For a **film in a browser**, **CC** presses the site's own subtitles button and says whether subtitles are on. It needs no extension and sends no keys, so the window can stay behind another one. It works where the page has one subtitles switch, as YouTube does. On a site with a subtitles menu, such as Netflix, choose there. Firefox and Zen show their page buttons to other programs only while accessibility is on for the desktop (`gsettings set org.gnome.desktop.interface toolkit-accessibility true`, which can make apps a little slower); until then the button says so.
- For Cider, select the heart to change the current favorite. If access has expired, select the plug icon to reconnect and approve Kuwai inside Cider. This requests playback and library access. The app token stays in your desktop keyring. The terminal equivalent is `kuwai player cider connect`.
- When the song has a matching Apple Music link, choose the link icon or **Ctrl+C** in Now Playing. For browser players both copy the page link, with a timestamp for YouTube. No link is guessed from the song title. Artwork is cached locally and a delayed response from a previous song is ignored.

### Identify music

Choose the Shazam button in Now Playing, then the blue button to
listen to the current audio output. Recognition uses SongRec and sends
an audio fingerprint to Shazam. While listening, the bars reflect output
levels. Click Stop or right-click the listening island to cancel.

Search the history by title, artist or album. Repeated matches share one
row. Deleting a song removes its row.

## Privacy dots and cards

- **Privacy dots** show microphone use (orange), camera use (green), sharing (purple) and recording (red). When the notch is hidden or busy, look in the top right. Reaper keeps its recorded screen clear of recording controls and dots.
- **Cards** for ringing alarms, due reminders, finished timers, and connecting audio devices grow out of the notch. Answer them from the keyboard with `Super+Ctrl+Enter` (the same key reaches the toasts and the capsules when no card shows; see [KEYBOARD.md](../KEYBOARD.md)), or dismiss the newest with `Super+Shift+Backspace`.
- **Settings**: open with `Super+Ctrl+I`, from the launcher, or `kuwai settings`.

## Sleep and ongoing tasks

Open **Power** with Super+Backspace. If T3 Code is keeping the machine
awake for agents, **Cancel** is focused first. **Sleep anyway** can interrupt
their work. Kuwai checks the blockers again after locking and stops if another
app or a package update is blocking sleep. Automatic sleep never takes the
override. Run `kuwai sleep check` to inspect blockers without locking.

## Logging out with apps open

Log Out, Restart and Shut Down ask your open apps to close first, so each one can ask about unsaved work. If one is still open after five seconds, the notch says which: **Cancel** stays, and **Shut Down Anyway** goes without waiting. Once you have answered the last app, it goes on by itself. Turn it off with **Settings → Power & Idle → Let me save first**.

## After sleeping

If a sleep on battery cost far more than it should (5% or more, at over 1.5% an hour), the island says so once after you unlock, with **See battery**. It won't say it again for a week. The numbers come from the sleep recorder in `kuwai system tune`; `kuwai sleep stats` lists them all.

## USB drives

Plug one in and the notch shows its name and size. Click the card to open its files, or the eject button to make it safe to unplug. The launcher has **Eject** and **Open** for each drive too, and in a terminal it is `kuwai drive eject NAME`. If an app still holds the drive, the card names it. This needs `udisks2`.

## Apps hidden in the tray

Right-click a tray icon or focus it and press Menu or Shift+F10. Its menu
stays open while you read or move to another row. Select an action, press
Escape in the menu or click outside to close it.


- The tray (in the hover view) holds every app's tray icon from the moment the shell starts; an app that started before any tray existed (Electron apps such as Cider) only shows after you restart it once.
- Opening an app that is closed to its tray icon (from the launcher, its Frequent row, or the assistant) brings its window back through the tray icon, as clicking the icon would, instead of starting it a second time. A music player with no tray icon is raised through its media controls. An app with a tray icon and a window open is focused. Every other app opens as before.

## Screen time

Go to **System → Activity → Screen time**. The Day view compares today with the
same time on earlier recorded days. Completed days use full-day averages.
The Agents switch controls the overlay in the chart. Select a category to
filter the app list and select it again to clear the filter.

Apps are ranked by duration, then name. Choose **Show more** below a long
list to reach the next group of apps. Back returns to the app you selected.
Use the arrow keys to explore the chart or move through the list.

## Launcher actions and to-dos

Open the launcher with **Super+A**. Select a result and press **Ctrl+.**, the Menu key or **Shift+F10**. You can also right-click the result or choose **Actions** in the footer. Escape returns to search. Ctrl+K retains its text editing and navigation behavior.

Use **Pin to launcher** on an application for quick access. Up to eight pinned apps appear in pin order, followed by frequent apps if there is room. On the app strip, use Left and Right to select, or Alt+1 through Alt+8 to launch. Removing a pin from the strip changes the order on the next opening.

### Keys in the launcher

| Press | To |
| --- | --- |
| Hold **Alt**, then **1**–**9** | Open that result. The numbers appear on the rows while Alt is held |
| **Ctrl+1**–**9** | Open the selected app in that workspace, or move the selected window there |
| **Ctrl+0** | Open the selected app in an empty workspace |
| **Ctrl+Enter** | Open another window of the app. On a calculation, pin the result to the island |
| **Ctrl+C** | Copy the path, link, result or name, when no text is selected |
| **Ctrl+R** | Repeat the last thing you opened from the launcher |
| **Up** in an empty search | Bring back earlier searches. Down goes forward again |
| **Ctrl+Up**, **Ctrl+Down** | Jump to the previous or next group of results |
| **Ctrl+Shift+P** | Pin or unpin the app |
| **Ctrl+Shift+A** | Give the result an alias |
| **Ctrl+Shift+K** | Give the result a keyboard shortcut that works anywhere |
| **Ctrl+Shift+W** | Close the selected window |

An **alias** is a short word that puts one result first: give Obsidian the alias `ob`, then type `ob` and press Enter. Save an empty alias to remove it.

A **shortcut** can open any app, launcher action or Settings page. If something else already uses the keys, the card says what does and asks for others. Press Delete to remove a shortcut you gave. For one of kuwai's own shortcuts, the same key opens its editor in Settings.

Every kuwai shortcut is also a result. Type what it does (`move window left`) or its keys (`super+shift+p`) and press Enter to run it. **Quit Hyprland** has to be held. A shortcut that Settings can't change opens there instead of running.

### To-dos

| Type | Result |
| --- | --- |
| `todo` | Open tasks and a completed count |
| `todo buy filters` | Enter adds a checkbox to the Notes inbox |
| `todo find filters` | Search open tasks without creating one |
| `todo done` | Show completed tasks. Enter reopens the selection |
| `todo add done with draft` | Add a task whose title begins with a reserved word |

Enter on an open task marks it complete. In Actions, **Focus for 25 minutes** starts a named timer. **Remind me…** prepares an editable reminder for 30 minutes from now. Check or change the time, then press Enter to schedule it. Finishing a task leaves existing timers and reminders alone.

The list uses Markdown checkboxes in the Notes inbox, including tasks written by hand outside code blocks. No separate task database is needed. The launcher reads the inbox only in to-do mode. If the file changes while you are choosing an action, reload the list with Enter before trying again.
