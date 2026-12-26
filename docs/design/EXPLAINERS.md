# Three explainers

The film makes people want kuwai. These show a newcomer how to use it. Each one answers one question, works without sound, and stands on the page where that question comes up. They have the film's look, sound level and end card ([SITE-2](SITE-2.md#the-launch-film)).

`python3 site/clips/launch.py --make start try agents` makes them.

Rules for every shot: one idea, one short caption, movement within the first second. Keys are drawn over the picture and go down at the moment kuwai gets the same keys. Every key and command comes from the 0.4.0 manual, and is the same in 0.5.0.

## 1. Your first five minutes

For somebody who has just logged in. Wide, 60 to 75 seconds. On `/docs/`.

| Shot | Caption | Keys | From the manual |
| --- | --- | --- | --- |
| The pointer goes up to the notch and waits below it | This is the notch. | | `island.md`: what it shows at rest |
| A click, and it opens | Click it to open it. | | `island.md`: clicking grows the full panel |
| The launcher, a few letters, the app opens | Find any app. | `Super` `A`, then `Enter` | `first-ten-minutes.md`, Open something |
| Themes, one step to the side, and everything changes | Choose a look. | `Super` `Shift` `T`, `→`, `Enter` | `first-ten-minutes.md`, Make it yours |
| The sheet of shortcuts, and a word typed into it | Forgot a key? Look it up. | `Super` `/` | `first-ten-minutes.md`, Find any shortcut |
| Windows run off the screen, then all of them fit | Put your windows in order. | `Super` `Ctrl` `Alt` `L` | `keybindings.md`, scrolling and split tiles |
| The same keys, and they slide back | Again, and they go back. | `Super` `Ctrl` `Alt` `L` | `keybindings.md`, scrolling ↔ split tiles |
| The notch doesn't react. It goes, and comes back, and the windows stay | Notch stuck? Start it again. / A few seconds later, it's back. | `Super` `Ctrl` `Alt` `Backspace` | `something-broke.md`, The island is gone or stuck |
| The end card | | | |

## 2. Try it, and go back

For somebody who hasn't installed it and is afraid to. Wide, 30 to 40 seconds. On `/install/`.

| Shot | Caption | Typed | From the manual |
| --- | --- | --- | --- |
| The command is pasted, and the plan runs past | First, only look. | `git clone https://github.com/KitsuneKode/kuwai.git ~/Projects/kuwai && ~/Projects/kuwai/bin/kuwai-setup --preview --deps` | `install.md`, Install it |
| Its last line | Nothing has changed. | | `install.md` |
| The question, and a yes | It waits for your yes. | `~/Projects/kuwai/bin/kuwai-setup --deps` | `install.md` |
| Its last line, which says what to choose | Log out. Choose kuwai at login. | | `install.md`, Start it |
| The desktop you land on | Your old desktop is still there. | | `install.md`, If it doesn't start |
| The files go back | Changed your mind? One line. | `~/.local/share/kuwai/install.sh --uninstall` | `uninstall.md` |
| The end card | | | |

## 3. Answer your agents

For somebody who uses Claude Code or Codex. Wide and tall, 30 to 40 seconds. On `/agents/`.

| Shot | Caption | Typed or pressed | From the manual |
| --- | --- | --- | --- |
| One command, and what it says | One command connects it. | `kuwai agents connect claude --answer` | `agents.md`, What works with what |
| The mark beside the notch turns orange, a click opens the question | Orange means it needs you. | | `agents.md`, Answer from the island |
| Deny, and the agent hears no | Not this one? Deny. | | `agents.md` |
| The next question deletes something, so the button fills while it is held | Hold to allow. | | `agents.md`: commands that delete, force or need root |
| Settings, and the switch goes off | Turn it off any time. | | `agents.md`: Settings → Agents & Assistant has the same switch |
| The end card | | | |

## What is staged, and what isn't shown

Every picture is kuwai drawing itself in a test desktop with a home folder of its own. These parts stand in for something:

- **All three.** The fox is off, except on the end card. From 0.5.0 it says hello when you reach the notch, unless you turn it off.
- **The first film.** The key caps are drawn by the film. The song is a sample, and the load and temperature in the opened notch are those of a calm computer, because this one was busy rendering. The stuck notch is a real one: its process is stopped, so it can't react, and the key ends it and starts a new one. The wait is cut out, and warnings about the memory of the computer it was filmed on are off. On an installed desktop systemd does the restart; in the test desktop kuwai's own start script does.
- **The second film.** The installer is the released 0.4.0, run for real into an empty home. The test desktop has no network, so `git` fetches from a copy on disk made beforehand, and the package tool answers that everything is there. System files go to a test folder; `through.py` prints that folder under its real name, so a viewer doesn't copy a path that exists nowhere else. Two questions about clipboard history and notifications are answered with no between the cuts.
- **The third film.** The agent is a script. kuwai keeps a question for 45 seconds of real time, so that shot is recorded at an eighth of the speed instead of a twenty-fourth. It runs the hook command that `kuwai agents connect` wrote, gives it what Claude Code would, and obeys what comes back. Nothing is deleted or pushed.

Not shown: the password, the package step, and the login screen where you choose kuwai. A login screen looks different on each computer, so the installer's own last line says it instead. The shell on screen is the one in this repository, which can be a little newer than the release.

The pointer must not cross the agent's window before a question. That gives the window the keyboard, and kuwai then leaves the question there, as the manual says.
