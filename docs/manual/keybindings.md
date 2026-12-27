# Keybindings

## Find a shortcut

- Hold **`Super`** for a moment, or press **`Super+/`**. Type what you want to do and press `Enter` to run it.
- In a terminal, `kuwai binds screenshot` lists every shortcut with that word.
- To change one, open **Settings → Shortcuts** with `Super+Ctrl+I`.

Holding `Super` opens the panel after 0.9 seconds and it stays when you let go. Close it with `Esc`, a click away or a tap of `Super`. If you don't want that, run `kuwai feature hold_super off`.

## Customising shortcuts

- Open **`Settings → Shortcuts`** (`Super+Ctrl+I`) and click any row to record a new chord. Conflicts are flagged before replacing; overrides are stored in `~/.config/kuwai/keys.tsv` and applied live (`kuwai keys`).
- **Function keys:** `F7` and `F8` control brightness by default, and `F9` and `F10` are dictation's: Talk and Do. Switch **`Settings → Keyboard → Function keys`** to **Plain** (`kuwai set fKeys plain`) to leave all four to applications (games, editors); dictation stays on `Super+Ctrl+D`.
- For custom app bindings, edit `~/.config/kuwai/hypr/user.lua`.

## Shell and island (`hypr/kuwai/binds.lua`)

| Keys | Action |
| --- | --- |
| `Super+A` | Launcher (apps, windows, files, `=` calc, `!` processes/ports, `+` packages) |
| `Super+N` | Notifications centre |
| `Super+Ctrl+Space` | Controls (Wi-Fi, Bluetooth, Sound, DND, Display) |
| `Super+Ctrl+Alt+W` | Wi-Fi networks |
| `Super+Alt+B` | Bluetooth |
| `Super+Alt+N` | Toggle Do Not Disturb |
| `Super+Ctrl+N` | Go to what needs you: the notification on screen, else the agent that has waited longest, else the Notifications centre |
| `Super+Shift+J` | Notes |
| `Super+H` / `Super+Shift+H` | What's live: music, agents, timers and the rest, one at a time (again: next, `Shift`: back, hold and let go: open) |
| `Super+Ctrl+Enter` | Take the keyboard to the notch: its card, else the toasts, else what's live, else the notch menu ([keyboard reference](../KEYBOARD.md)) |
| `Super+Shift+Backspace` | Dismiss the newest peek, toast or card without taking focus |
| `Super+Shift+N` | Agents panel (every kitty pane, T3 thread, and hooked agent) |
| `Super+Ctrl+A` | Jump to the agent waiting on you |
| `Super+V` | Clipboard island |
| `Super+Shift+V` | Clipboard pins |
| `Super+Ctrl+J` | Quick note (`~/Notes/inbox.md`) |
| `Super+Ctrl+Shift+J` | Remind me |
| `Super+Alt+C` | Calendar |
| `Super+Alt+M` | Meeting (the one being recorded, and past meetings) |
| `Super+Ctrl+I` | Settings |
| `Super+Shift+T` | Themes |
| `Super+Shift+W` | Wallpapers |
| `Super+Ctrl+Shift+U` | Software Update |
| `Ctrl+Shift+Esc` | System: live curves and the apps using the machine |
| `Super+Ctrl+Shift+A` | Local AI Assistant (opt-in) |
| `Super+Ctrl+L` | Turn off the screens and nothing else: no lock, no sleep, music and agents go on. Any key or the mouse wakes them. |
| `Super+L` | Lock screen. While locked, `Tab` moves between the password, the player, notifications and power; `Esc` goes back to the password. |
| `Super+Backspace` | Power menu (hold to confirm) |
| `Super+/` | Keyboard shortcuts sheet |
| `Super+Shift+/` | Desktop mode picker (focus, default, glass, gaming, battery) |
| `Super+Alt+G` | Set a game preference for the foreground app |
| `Super+Shift+C` | Toggle Caffeine to prevent idle sleep. Automatic locking still works. |
| `Super+Ctrl+Shift+C` | Toggle Stay awake to keep the screen on and unlocked until you stop it, the hold expires or you lock manually. |
| `Super+Ctrl+G` | Focus session (25 min DND; press again to stop) |
| `Super+,` / `Super+.` | Emoji (`:`) / Nerd Font glyphs (`;`) |
| `Super+Alt+I` | Peek island details (in minimal mode) |
| `Super+Alt+Shift+I` | Tuck/untuck the island |
| `Super+Ctrl+Alt+I` | Toggle island rest style (minimal / everything) |
| `Super+Alt+H` | Show the capsules the island has hidden |
| `Super+Ctrl+Alt+Backspace` | Restart the island. Your windows stay open |
| `Super+Ctrl+Alt+Z` | Note a frozen window, so a report can say when it happened |

## Wallpapers and screensavers

| Keys | Action |
| --- | --- |
| `Super+Alt+]` / `Super+Alt+[` | Next / previous still wallpaper |
| `Super+Ctrl+]` / `Super+Ctrl+[` | Next / previous live wallpaper |
| `Super+Ctrl+Alt+]` / `Super+Ctrl+Alt+[` | Next / previous screensaver |
| `Super+Alt+Shift+S` | Start screensaver now |

## Windows, workspaces, and columns

| Keys | Action |
| --- | --- |
| `Super+Q` / `Alt+F4` | Close window |
| `Super+W` | Float / tile window |
| `Super+F` / `Super+F11` | Fullscreen |
| `Super+Shift+F` | Maximise (bar and gaps stay) |
| `Super+Ctrl+F` | Pin window on every workspace |
| `Super+G` | Show the game bar during play, group tabs elsewhere |
| `Super+Ctrl+Alt+G` | Show the game bar anywhere |
| `Super+[` / `Super+]` | Previous / next tab, column, or window |
| `Super+J` | Rearrange layout |
| `Super+Esc` | Jump to urgent window or previous window |
| `Super+Tab` / `Super+Ctrl+Up` | Mission Control (workspace overview) |
| `Super+Shift+Tab` | Previous workspace on this screen; in Mission Control, step back (as `Shift+Tab`) |
| `Alt+Tab` / `Alt+Shift+Tab` | Window switcher (hold `Alt`) |
| `Alt+\`` / `Alt+Shift+\`` | Switch windows on this workspace (hold `Alt`; a quick tap goes back to the last one here). With the switcher up, `\`` narrows it to this workspace and `Tab` widens it again |
| `Super+Ctrl+Tab` / `Super+Ctrl+Shift+Tab` | Switch windows on this workspace (as `Alt+\``; hold `Super+Ctrl`, let go to switch) |
| `Super+Alt+\`` / `Super+Alt+Shift+\`` | Switch windows of the current app |
| `Super+Arrows` | Focus left / right / up / down |
| `Super+Shift+Arrows` | Move window |
| `Super+Alt+Arrows` | Resize window |
| `Super+Alt+Scroll` | Narrower / wider window |
| `Super+Ctrl+S` | Resize mode (`h/j/k/l` or arrows, `Shift` faster, `=`/`-` column width, `Enter`/`Esc` exit) |
| `Super+Left Click` / `Super+Z` | Drag to move window |
| `Super+Right Click` / `Super+X` | Drag to resize window |
| `Super+1…0` | Go to workspace 1–10 on this screen |
| `Super+Shift+1…0` | Take the window to that workspace |
| `Super+Alt+1…0` | Send the window there and stay |
| Repeat `Super+1…0` | Close the scratchpad or console first. Otherwise focus the next screen showing or using that number, or its current workspace if no match exists. On one screen or with global workspaces, go back. |
| `Super+Ctrl+Left` / `Right` | Previous / next workspace |
| `Super+Ctrl+Shift+Left` / `Right` | Carry the window to the previous / next workspace |
| `Super+Ctrl+Down` | First empty workspace on this screen |
| `Super+Alt+Shift+H` / `L` / `Super+Scroll` | Previous / next busy workspace |
| `Super+Alt+L` | Cycle workspace layout (scrolling, dwindle, monocle, floating) |
| `Super+Ctrl+Alt+L` | Switch this workspace between scrolling and split tiles |
| `Super+S` / `Super+Shift+S` / `Super+Alt+S` | Toggle scratchpad / move window / send window (stay) |
| `Super+\`` / `Super+Shift+\`` | Drop-down console / move window to console |
| `Super+O` / `Super+Shift+O` | Minimise window / restore last minimised |
| `Super+Alt+O` / `Super+Ctrl+Shift+O` | Pick a minimised window / restore all of them |
| `Super+Alt+W` / `Super+Alt+Shift+W` | Picture-in-picture: next corner / other screen |
| `Super+Ctrl+Shift+BackSpace` | Click a window to kill it |
| `Super+Delete` | Power menu, on Log Out (hold to confirm). When kuwai's shell isn't running it quits Hyprland at once |

### Scrolling columns and multi-monitor

| Keys | Action |
| --- | --- |
| `Ctrl+Alt+Arrows` | Focus column left/right or window up/down |
| `Ctrl+Alt+Scroll` | Scroll the columns |
| `Ctrl+Alt+=` / `-` | Wider / narrower column |
| `Ctrl+Alt+C` / `X` | Next / previous preset column width |
| `Ctrl+Alt+P` | Promote window to its own column |
| `Ctrl+Alt+A` / `S` | Swap column left / right |
| `Ctrl+Alt+F` | Fit active column |
| `Super+Alt+E` | Fit all visible columns |
| `Super+Alt+A` / `Super+Alt+Middle Click` | Fit every column of the workspace |
| `Super+Middle Click` | Maximise the window, or put it back |
| `Ctrl+Alt+Shift+F` | Scroll column into view |
| `Super+Alt+Shift+E` | Grow column into free space |
| `Super+Alt+Shift+G` | Hold the tape still on this workspace |
| `Ctrl+Alt+Enter` | Centre active column |
| `Super+Alt+F` / `Super+Alt+Shift+F` | Tile two windows side by side (right / left) |
| `Super+Alt+,` / `Super+Alt+.` | Focus the previous / next screen |
| `Super+Shift+,` / `Super+Shift+.` | Move the window to the previous / next screen |
| `Super+Ctrl+,` / `Super+Ctrl+.` | Move this workspace's windows to the previous / next screen |
| `Super+Alt+Tab` / `Super+Alt+Shift+Tab` | Next / previous monitor |
| `Super+Ctrl+Alt+Left` / `Right` | Move window to the next screen on that side |
| `Super+Ctrl+Alt+Up` / `Down` | Move window to the screen above or below |
| `Super+Ctrl+Alt+Shift+Arrows` | Move all of this workspace's windows to the screen on that side |

## Launching apps

Press **`Super+A`**, type **`>model`**, then filter by name or effort. Enter opens a new Devin CLI session in the focused app's folder when available. The list comes from your signed-in CLI, not a bundled list. It does not send your search as a prompt or change an existing chat. For an existing task, type **`>resume`** or search for the project or model instead. The local assistant uses Ollama separately.

| Keys | Action |
| --- | --- |
| `Super+T` / `Super+Enter` | Terminal |
| `Super+Shift+Enter` | Terminal in the focused terminal's folder |
| `Super+Ctrl+T` / `Super+Alt+T` | Drop-down terminal / floating terminal |
| `Super+Alt+Enter` / `Super+Alt+Shift+Enter` | Claude Code / Codex in the focused folder |
| `Super+E` | File manager |
| `Super+Shift+E` | Find a file (Shiori) |
| `Super+C` | Editor |
| `Super+Shift+B` | Browser |
| `Super+Shift+Esc` | System monitor app (Mission Center, else btop in kitty) |

## Capture, hardware, and zoom

Screenshots are disabled while locked. With Reaper installed, Reaper takes these screenshots: a frozen picker across every monitor, window snapping, an editor that keeps the shot even on Esc, and a thumbnail with Open and Delete. Without it, or with `KUWAI_SHOT_ENGINE=grim`, grim, slurp and Satty do. Either way the shot is copied and saved to `~/Pictures/Screenshots`. Chat apps, password managers and the island are in your screenshots, except while somebody watches your screen. A shot you start from Reaper's own pill, or with a command of your own, has black boxes instead; `kuwai uncover COMMAND` takes one without ([Sharing your screen](security.md#sharing-your-screen)).

| Keys | Action |
| --- | --- |
| `Super+P` | Screenshot a region with a side preview in Reaper |
| `Super+Alt+P` | Screenshot region (no editor) |
| `Super+Ctrl+P` | Screenshot a region and annotate |
| `Super+Ctrl+K` | Reaper freeze-frame capture with window snapping |
| `Super+Print` | Screenshot a page or window longer than the screen |
| `Super+Shift+K` | Reaper capture pill |
| `Super+Shift+Alt+K` | Copy text from the screen with Reaper |
| `Super+Ctrl+Shift+K` | Recent Reaper captures and pins |
| `Super+Alt+K` | Reaper studio |
| `Super+Ctrl+Alt+P` | Screenshot active window |
| `Super+Shift+Alt+P` | OCR region to clipboard |
| `Super+Ctrl+Shift+P` | Screenshot current monitor |
| `Print` / `Shift+Print` | Screenshot all monitors / current monitor in 3 s |
| `Super+Shift+P` | Colour picker (`hyprpicker -an`) |
| `Super+Shift+Alt+R` | Screen recording setup or stop |
| `Super+Shift+Alt+Space` | Pause or resume a recording. Locking pauses supported recorders; unlock and resume explicitly. |
| `Super+Ctrl+Alt+R` | Record region (press again to stop) |
| `XF86AudioRaiseVolume` / `LowerVolume` / `Mute` | Output volume and mute |
| `Shift+XF86AudioRaiseVolume` / `Shift+XF86AudioLowerVolume` | A smaller volume step |
| `XF86AudioMicMute` / `Ctrl+Alt+M` | Toggle microphone mute (mute only while locked) |
| `XF86AudioPlay` / `Pause` / `Prev` / `Next` | Play or pause, previous, next |
| `Super+F6` / `Super+F7` / `Super+F8` | Previous, play or pause, next |
| `Super+Shift+M` | Name the song that is playing (Shazam) |
| `XF86MonBrightnessUp` / `Down` | Brightness |
| `F8` / `F7` | Brightness on keyboards without those keys |
| `Super+Alt+F7` | Change brightness on this screen, or on all of them |
| `Super+K` | Next keyboard layout (bound only when multiple layouts are configured) |
| `Super+Alt+=` / `-` / `Alt+Shift+Scroll` | Zoom in / out at the cursor |
| `Alt+Shift+Middle Click` | Reset the zoom |
| `Super+F5` | Turn the screen reader on or off, also on the lock screen (needs Orca) |

## Dictation (only when `voxtype` is installed, `hypr/kuwai/voxtype.lua`)

| Keys | Action |
| --- | --- |
| `F9` (hold) | Push-to-talk dictation. With double-tap Shuush, double-tap for hands-free, then tap to finish. A lone tap cancels. Older versions start hands-free on a single tap. |
| `F10` (tap) | Do: send what you dictated (Enter in the window the last take went into, only while it still has focus; in a hands-free take, finish it and send once it is typed). A tap while the island asks confirms |
| `F10` (hold) | Do: say a command, let go to do it, in the window that had focus when you pressed: send, new line, scratch that, undo, press *key* ("press escape", "press shift tab", "press control c", "press up three times"), go to *app or window*, workspace *n*, next / previous window, scroll up / down, copy that, paste, delete last word / sentence, select all, close window, next agent, what can I say. Nothing said is ever typed; a phrase that isn't a command does nothing and the island says what it heard. Closing a window, and Ctrl+C or Ctrl+D into a terminal that may run an agent, ask first: tap Do or say confirm; Esc leaves it |
| `Super+F10` | Kuu: listen for commands, or stop everything it is doing |
| `Super+Ctrl+D` / `Super+Shift+F23` | Start / stop dictation |
| `Super+Shift+D` / `Esc` | Cancel active dictation |
| `Super+Ctrl+Alt+D` | Recover the last cancelled dictation (kept 10 min in RAM) |
| `Super+Ctrl+Z` | Undo the last dictation |
| `Super+Ctrl+V` | Paste the last dictation again |
| `Super+Ctrl+E` | Edit the current selection by voice |
| `Super+Ctrl+Shift+D` | Teach a dictation correction |
| `Super+Alt+D` | Open Voxtype Studio (if installed) |

## Inside panels

- **Mission Control (`Super+Tab`):** `←`/`→`/`↑`/`↓` or `Alt+h`/`j`/`k`/`l` pick a window (`↑` past the top row reaches the workspaces) · `Tab` / `Shift+Tab`, or `Super+Tab` / `Super+Shift+Tab` again, next / previous (hold `Super` and let go to go) · `Enter` go · type to search every workspace by title or app · `1`–`0` show that workspace (twice: go) · `Page Up`/`Page Down` previous / next workspace · `Shift+←`/`→` move the window a workspace over (the empty one included) · `Shift+1`–`0` move it to that workspace · `Delete` / `Ctrl+W` close it · `Esc` clear search, then close where you were. Pointer: click goes · middle-click closes · drag a window onto a workspace (or `+`) to move it there.
- **Island section strip:** `Alt+1` Notifications · `Alt+2` Agents · `Alt+3` Usage. In System, `Alt+1` System · `Alt+2` Cleanup.
- **Notification Centre:** type to search · `↑`/`↓` select · `Enter` open · `Delete` dismiss · `←`/`→` fold/expand group · `Tab` filter · `Ctrl+Tab` switch tab · `Ctrl+D` DND · `Ctrl+Z` undo clear · `Esc` clear search then close.
- **Clipboard (`Super+V`):** `↑`/`↓`/`←`/`→` move · `Enter` paste into previous window · `Shift+Enter` copy · `Space` Quick Look · `Ctrl+E` edit · `Ctrl+P` pin · `Ctrl+O` OCR (in its text: `J` join lines · `Ctrl+F` find, `Enter`/`Shift+Enter` next/previous) · `Ctrl+K` actions · `Ctrl+X` / `Shift+Delete` delete (`Ctrl+Z` undo) · `Ctrl+H` reveal masked secret · `Alt+1`–`9` paste nth item.
- **Settings and Agents:** `Ctrl+Shift+O` moves the open panel between the notch and a window. `Super+Q` closes the window.
- **Settings (`Super+Ctrl+I`):** `↑`/`↓` switch section · type (or `/` / `Ctrl+F`) to search every setting · `Tab` / `Shift+Tab` walk controls · `Esc` clear search then close the notch. The window stays open.
