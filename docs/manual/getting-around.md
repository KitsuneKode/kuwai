# Getting around

Every way to move between windows, workspaces, screens and panels, in one place. The full list of shortcuts is in [keybindings.md](keybindings.md); `Super+/` shows the live ones, and Settings → Shortcuts rebinds them.

## Working across Git branches

In Search, choose **Git worktrees** or type `worktree ` followed by a project or branch. **Needs you** comes first. When several agents are waiting in a checkout, the row shows how many and Enter goes to the oldest request. To find a particular task, search its branch or T3 worktree name in regular Search. Enter focuses a known agent or terminal, or opens a terminal in the checkout. Use the row menu to open a separate terminal, or Ctrl+C to copy the path.

Press **Ctrl+Enter** on a worktree or choose **Open project…**. The first time, check the branch, editor and tools. Shell hooks, editors and agents can run code from the project. Press **Esc** to go back, or use **↓** and **Enter** to open without an agent or start Codex, Claude Code or opencode if installed. Enter on a worktree with a running T3 thread still goes to that thread.

Next time, **Ctrl+Enter** goes back to the open terminal or editor. If both are closed, it opens the checkout with your last choice. Use the row menu’s **Review project…** to choose a different agent or **Forget this project**. Changing the choice while the project is open leaves your windows alone and saves the choice for the next launch.

Each checkout has its own choice. A commit or branch switch keeps it. Adding, changing or removing a recognized setup file brings back the review and tells you what changed. For example, mise can select runtime versions and package.json can name a package manager. Search checks the files again just before opening. Linked or oversized settings files block opening. The check covers only recognized files. Search runs no setup commands, installs nothing and grants no agent permissions.

Kitty opens on the first free workspace on this screen, or stays here if all are occupied. The shell, a terminal editor and your chosen agent get separate tabs. VS Code, Cursor, VSCodium and Zed open a window beside Kitty. Search checks `KUWAI_EDITOR`, `VISUAL`, `EDITOR`, the default app for plain text and finally Neovim. Use an editor name without arguments. If no supported editor is available, you still get the terminal.

Search checks folders reported by agents and Kitty tabs, plus Git repositories up to two levels below the Projects folder used by Sweep. It spends up to four seconds looking for repositories, so a large collection may be incomplete. Terminals that report neither a folder nor a worktree identifier can’t be matched.

Run `kuwai dev pick` from a repository. Type part of a branch or path,
press **Enter** to open it or **Escape** to cancel. The keyboard picker uses
`fzf`. For a specific project, use `kuwai dev -C ~/Projects/rice pick`.

| Command | What it does |
| --- | --- |
| `kuwai dev list` | Show local worktrees, including detached checkouts and missing folders. |
| `kuwai dev open main --preview` | Say whether an existing terminal will be focused or a new one opened. |
| `kuwai dev open main` | Focus the Kitty window started for this checkout, wherever it is, or open one in that folder. |
| `kuwai dev open` | Use the worktree containing your current folder. |
| `kuwai dev fit half` or `wide` | Make the focused scrolling column one half or two thirds of its own display, then bring it into view. |
| `kuwai dev fit focus`, `visible`, `all` or `grow` | Fill with the focused column, fit visible columns, fit all columns or expand into free space. |
| `kuwai dev` | Check the focused workspace, host CPU and stalls, T3 agent memory, swap and logged pressure stops. |

The picker never switches Git branches on disk, executes project scripts or
moves existing windows. Only Kitty terminals launched this way have a
worktree identifier. A different preferred terminal opens a fresh window.
A reused shell keeps its current directory and running jobs. A fit command
affects the focused workspace only. Add `--preview` to check before fitting.
Use `kuwai dev list --json` and `kuwai dev status --json` in scripts.

## When an agent stops

**Out of credits** is a workspace billing message. A weekly percentage can
still show unused allowance. Hover the row for the retry estimate when T3
provides one. The estimate doesn’t guarantee funding. **Retry in** identifies
a timed limit. A numbered account never inherits another account’s timer.
Kuwai leaves T3’s retry schedule and provider selection alone.

If a connection closes under load, compare `kuwai dev` with the time of the
failure. CPU busy is sampled briefly. The ten-second stall figures are the
share of time at least one task waited for CPU, memory or I/O. A high swap
total alone doesn’t show current pressure. The stop count covers only T3
scopes named by systemd-oomd in the available journal for this boot.
Use `kuwai work -- COMMAND` to give a heavy build its own resource budget.

## Windows

| Keys | What it does |
| --- | --- |
| `Alt+Tab` / `Alt+Shift+Tab` | The window switcher, every window by most recent use. Hold `Alt`, tap `Tab` to step, let go to switch. A quick tap goes straight back to the last window without showing anything |
| `Alt+\`` / `Alt+Shift+\`` | The same switcher, only this workspace's windows |
| `Super+Ctrl+Tab` / `Super+Ctrl+Shift+Tab` | This workspace's windows too, held with `Super+Ctrl`; let go to switch |
| `Super+Alt+\`` / `Super+Alt+Shift+\`` | Only the focused app's windows |
| `Super+Arrows` | Focus the window to the left, right, above or below |
| `Super+[` / `Super+]` | Previous / next: a tab in a group, a window in monocle, a column on the tape |
| `Super+Esc` | The window that needs you, or back to the last one |
| `Super+O` / `Super+Shift+O` | Minimise / bring back the last minimised |

In the switcher: `←` `→` step, `Enter` switches, `Esc` cancels, `Q` closes the selected window, `` ` `` narrows to this workspace and `Tab` widens again. Hover picks, a click switches.

## Mission Control

`Super+Tab`, `Super+Ctrl+↑` or a four-finger pinch shows every workspace of this screen in a strip, with the one you are on laid out live.

| Keys | What it does |
| --- | --- |
| `Super+Tab` / `Super+Shift+Tab` again | Next / previous window; let go of `Super` to go to it |
| `Tab` / `Shift+Tab`, arrows, `Alt+h` `j` `k` `l` | Pick a window (`↑` past the top row reaches the workspaces) |
| Typing | Search every workspace by title or app |
| `1`–`0` | Show that workspace (twice: go there) |
| `Page Up` / `Page Down` | Previous / next workspace |
| `Shift+←` / `→`, `Shift+1`–`0` | Move the picked window a workspace over, or to that workspace |
| `Delete` / `Ctrl+W` | Close the picked window |
| `Enter` / `Esc` | Go / clear the search, then close |

With Mission Control closed, `Super+Shift+Tab` goes back to the previous workspace on this screen.

## Workspaces

Press `Super+3` to open workspace 3. Press it again to focus the next screen
where 3 is visible or has windows. The search runs left to right, then top
to bottom for screens at the same position, and wraps. If no other screen
uses 3, focus moves to the next screen without changing what it shows.

An open scratchpad or console closes on the repeat before focus moves.
On one screen or with global workspaces, repeating goes back. In synced
desktop mode, going back restores the previous desktop on every screen.
With Mission Control disabled, both `Super+Tab` and `Super+Shift+Tab` go back.

| Keys | What it does |
| --- | --- |
| `Super+1`…`0` | Workspace 1–10 on this screen (`Shift` takes the window along, `Alt` sends it and stays) |
| `Super+Ctrl+←` / `→` | Previous / next workspace (`Shift` carries the window) |
| `Super+Ctrl+↓` | The first empty workspace on this screen |
| `Super+Alt+Shift+H` / `L`, `Super+Scroll` | Previous / next workspace that has windows |
| Three fingers left / right | Previous / next workspace |
| `Super+S` | The scratchpad (`Shift` moves the window there, `Alt` sends it) |
| `Super+\`` | The drop-down console |

## Columns (the scrolling tape)

| Keys | What it does |
| --- | --- |
| `Ctrl+Alt+Arrows`, `Ctrl+Alt+Scroll` | Focus a column left / right, a window up / down; scroll the tape |
| Four fingers left / right | Scroll the tape |
| `Ctrl+Alt+=` / `-`, `Ctrl+Alt+C` / `X` | Wider / narrower; next / previous preset width |
| `Ctrl+Alt+F` / `Ctrl+Alt+Shift+F` | Fit this column / scroll it fully into view |
| `Super+Alt+E` | Fit every visible column |
| `Super+Alt+Shift+E` | Grow this column into the free space |
| `Super+Alt+Shift+G` | Hold the tape still on this workspace |
| `Ctrl+Alt+A` / `S`, `Ctrl+Alt+P`, `Ctrl+Alt+Enter` | Swap column left / right, window to its own column, centre the column |
| `Super+Alt+F` / `Super+Alt+Shift+F` | Tile two windows side by side |
| `Super+Alt+L` | Next layout: scrolling, dwindle, monocle, floating |

## Screens

| Keys | What it does |
| --- | --- |
| `Super+Alt+,` / `Super+Alt+.` | Focus the previous / next screen |
| `Super+Shift+,` / `Super+Shift+.` | Move the window to the previous / next screen |
| `Super+Ctrl+,` / `Super+Ctrl+.` | Move this workspace's windows to the previous / next screen |
| `Super+Alt+Tab` / `Super+Alt+Shift+Tab` | Focus the next / previous screen |
| `Super+Ctrl+Alt+←` / `→` | Move the window to that screen |
| `Super+Ctrl+Alt+Shift+←` / `→` | Move this workspace's windows to that screen |
| `Super+Ctrl+Alt+↑` / `↓` | Move the window to the screen above or below. Add `Shift` to move this workspace's windows. |

## The island

| Keys or pointer | What it does |
| --- | --- |
| Hover the notch | The glance: app, workspaces, time, machine and agents |
| Click the notch, or pull it down | The full panel; a capsule opens its own panel |
| `Super+Alt+I` | Peek at the details when the island is minimal |
| `Super+Alt+Shift+I` | Tuck the island away or bring it back |
| `Super+Ctrl+Alt+I` | Minimal ⇄ everything (workspaces, time, status) |
| `Super+Alt+H` | Show hidden capsules |
| `Super+Ctrl+Enter` | Take the keyboard to the notch: its card, the toasts, the capsules, else the notch menu |
| `Super+Shift+Backspace` | Dismiss the newest notification or card, keeping your window focused |

## Panels

| Keys | Panel |
| --- | --- |
| `Super+A` | Launcher: apps, windows, files and settings (`=` maths, `!` processes and ports, `+` packages, `:` emoji, `skill` your agents' skills) |
| `Super+N` | Notifications, with Agents and Usage beside it |
| `Super+Ctrl+N` | Go to what needs you: a notification, else a waiting agent |
| `Super+Ctrl+Space` | Controls: Wi-Fi, Bluetooth, sound, Do Not Disturb, display |
| `Super+V` | Clipboard |
| `Super+Alt+C` | Calendar, timers, alarms and reminders |
| `Super+Alt+M` | Meeting |
| `Super+Shift+N` / `Super+Ctrl+A` | Agents / the agent waiting on you |
| `Super+Ctrl+I` | Settings |
| `Super+Shift+T` / `Super+Shift+W` | Themes / wallpapers |
| `Super+Shift+C` | Toggle Caffeine to prevent idle sleep. Automatic locking still works. |
| `Super+Ctrl+Shift+C` | Toggle Stay awake to keep the screen on and unlocked until you stop it, the hold expires or you lock manually. |
| `Super+Backspace` | Power |
| `Super+/` | Every shortcut |

Inside any panel: arrows go to the nearest control, `Tab` and `Shift+Tab` to the next group, `Enter` or `Space` presses the one that is lit, `Esc` clears a search and then closes, and `?` lists the panel's keys. `Ctrl+Tab` turns its tabs; `Alt+1`, `Alt+2`… pick across the top (the island's sections, or the clock's: Calendar, Timers, Alarms, Reminders).
