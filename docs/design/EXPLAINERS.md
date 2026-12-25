# Three explainers

The film makes people want kuwai. These show a newcomer how to use it. Each one answers one question, works without sound, and stands on the page where that question comes up. They have the film's look, sound level and end card ([SITE-2](SITE-2.md#the-launch-film)).

`python3 site/clips/launch.py --make start try agents` makes them.

Rules for every shot: one idea, one short caption, movement within the first second. Keys are drawn over the picture and go down at the moment kuwai gets the same keys. Every key and command comes from the 0.4.0 manual.

## 1. Your first five minutes

For somebody who has just logged in. Wide, 60 to 75 seconds. On `/docs/`.

| Shot | Caption | Keys | From the manual |
| --- | --- | --- | --- |
| The pointer goes up to the notch, and it grows a little | This is the notch. | | `island.md`: hovering reveals a glance row |
| A click, and it opens | Click it to open it. | | `island.md`: clicking grows the full panel |
| The launcher, a few letters, the app opens | Find any app. | `Super` `A`, then `Enter` | `first-ten-minutes.md`, Open something |
| Themes, one step to the side, and everything changes | Choose a look. | `Super` `Shift` `T`, `→`, `Enter` | `first-ten-minutes.md`, Make it yours |
| The sheet of shortcuts, and a word typed into it | Forgot a key? Look it up. | `Super` `/` | `first-ten-minutes.md`, Find any shortcut |
| Windows run off the screen, then all of them fit | Put your windows in order. | `Super` `Ctrl` `Alt` `L` | `keybindings.md`, scrolling and split tiles |
| The notch doesn't react. It goes, and comes back | Notch stuck? Start it again. / Your windows stay open. | `Super` `Ctrl` `Alt` `Backspace` | `something-broke.md`, The island is gone or stuck |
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
