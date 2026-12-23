# Settings

What the good ones do, what they get wrong, and the rules kuwai's Settings follows. Code: `shell/modules/island/SettingsPanel.qml`,
the pages beside it, `shell/services/settingsSearch.js`, `shell/config/settings-schema.json`.

## Elsewhere

| | Does well | Does badly |
| --- | --- | --- |
| macOS System Settings | One window, one list, changes apply at once. Search good enough that [MacStories](https://www.macstories.net/stories/macos-ventura-the-macstories-review/8) tells readers to use it instead of the sidebar | It has to: the list is long and flat and things moved. The same setting sits in several places and search is ["hit-or-miss"](https://cybernews.com/tech/youtuber-geerling-drops-better-system-settings-app-for-macos/); [Six Colors](https://sixcolors.com/post/2022/08/ways-to-make-macos-ventura-system-settings-better/) wants more than one level visible |
| Plasma System Settings | "Highlight changed settings": you see what you changed. Defaults on every page | The highlight depends on each page and [often misses](https://bugs.kde.org/show_bug.cgi?id=497629); Defaults takes the whole page with [no preview of what it does](https://bugs.kde.org/show_bug.cgi?id=145741); a global view was [never settled](https://phabricator.kde.org/T13008) |
| Windows 11 Settings | An [agent](https://learn.microsoft.com/en-us/windows/configuration/settings/agent) takes "my mouse pointer is too small", and display changes revert by themselves | Needs a Copilot+ PC; everyone else gets word matching |
| GNOME Settings | [Instant apply](https://wiki.gnome.org/Design/HIG/Planning/Configuration): no OK button, few choices | Its guidance [says nothing about undo or reset](https://lists.gnome.org/archives/usability/2009-January/msg00026.html) for what it applies |
| Raycast | [One file](https://manual.raycast.com/import-export) with everything, and import shows what is in it first | The file is encrypted, so nobody can read or compare it |
| Linear | [Argues](https://linear.app/blog/settings-are-not-a-design-failure) that a setting people need is not a failure, and gives Settings a home page | One app's settings: it never meets a desktop's length |

## Rules

1. **Type what you want.** Search takes your own words, synonyms and typos, goes to the row and marks it. A row that only shows when
   another is on leads to that other one. New settings get `asks` phrases in the schema when their label isn't what people say.
2. **You see it happen.** A setting changes the real thing at once. When the thing can't be on screen (the lock), the page holds the
   real component with sample content, never a drawing of it.
3. **Nothing is final.** Every changed row has its own reset. Undo (Ctrl+Z) puts back the last change, whichever page it was on; what
   one press changed comes back together. Reset page and Reset all are ordinary changes, so Undo covers them too.
4. **You can see what you changed.** Type `changed`, or About → Your settings.
5. **A restart is said beforehand,** in the row that needs it, with the button to do it.
6. **Dangerous display changes revert by themselves** unless you keep them.
7. **One place each.** A setting has one row. Another page that touches it links to it.
8. **No setting without a consumer,** no row that shows a key, and none that only says "None": an empty list says how to fill it.
9. **A page starts with what people come for** and has titled groups. Rare choices are last.
10. **One file.** Export writes every choice as readable text; import says how many settings it would change, keeps what you had, and
    leaves out what it can't use. Passwords, screen layouts and shortcuts are not in it.
11. **Works without a pointer or a screen:** the key contract in `docs/DESIGN.md`, a name on every control, and text at 200 %.

## Pages

Account, then four groups: **Look** (Appearance, Lock Screen, Screensaver & Wallpaper), **Desktop** (Island, Notifications, Launcher &
Clipboard, Agents & Assistant), **Devices** (Displays & Workspaces, Sound, Keyboard, Shortcuts, Mouse & Trackpad, Dictation & Meetings),
**System** (Time & Alarms, Accessibility, Power & Idle, Software Update, About).

Ids that went (`SettingsIndex.moved`) still open the right page: `bar`, `clock`, `workspaces`, `clipboard`, `assistant`.

## The audit, 2026-12-23

| Found | Did |
| --- | --- |
| Bar & Island and Island Behaviour were two pages about one thing | One page, Island: At rest, On hover, Beside the island, Per screen, Screen recording |
| Clock & Date had two rows, Clipboard one, Workspaces repeated Shortcuts | Merged into Time & Alarms, Launcher & Clipboard, Displays & Workspaces; the repeated keys became a link |
| Lock screen choices sat under Screensaver | Own page with live previews |
| Agent limits and budget sat on the bar's page, the assistant on another | On Agents & Assistant |
| Breaks and bedtime sat among 30 rows on Power & Idle | On Time & Alarms |
| "Who handles idle" came after the timers it switches off and said "below" | First, and says "here" |
| Two rows named "After", three named "Next event", "Look" or "On battery" out of context | Named for what they do |
| 20 settings showed a raw key in search or led nowhere | Real names, or hidden; Weather for, Dim below the backlight, While you were away and People kept private got rows |
| Style at rest had no reset | It has |
