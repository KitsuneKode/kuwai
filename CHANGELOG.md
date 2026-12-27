# Changelog

Versions follow [Semantic Versioning](https://semver.org/). Until 1.0 a minor
release may change settings, binds or file layout; when it does, the migration
that carries an existing install across ships with it (`kuwai migrations`) and
is listed here.

## Unreleased

### More than one screen
- Calls, alerts and device cards stay where they appeared. If that screen goes dark, they move once. A battery update leaves the card’s time alone.
- A displaced password prompt clears what you typed and waits for Resume or Cancel. Moving between screens cancels an unfinished Allow press.
- Screen sharing stays visible over films and games. A purple dot means sharing and a red one means recording.
- An old T3 Code list shows when it was last checked. You can read it, but answers wait for a fresh check.

### Settings and Agents

- Keep either panel open beside your work. Use **Open in a window** or
  **Ctrl+Shift+O** to move it out of the notch and back. Choose where each
  opens under **Settings → Island → Panels**.

### Your phone
- Send pictures, files, text and links from an iPhone or Android phone with the LocalSend app.
  Choose **Receive from phone** in Search, or keep a home network **Always ready**. You say yes
  before anything arrives.
- **Remember this phone** after a transfer, and sending to it takes one step. When kuwai is always
  ready, only phones you remembered can ask.
- Up to 200 files at once, without a size limit of our own.
- If your firewall blocks the phone, kuwai says so. **Allow on this network** opens one port for
  that Wi-Fi with your password, and **Phone controls** closes it again.
- An independent review attacked it from the same Wi-Fi, and what it found is fixed. We haven't
  tried it with a real iPhone yet.

### Buckets
- Links you share from the phone land in a bucket, such as Inspiration, Replicate or Templates.
  Text without a link is only saved when you ask.
- **Copy links** puts everything unfinished on the clipboard as one list for any coding agent.
  Or let connected agents read a bucket. That gives them nothing else.
- Sort with Ctrl+1 to Ctrl+9. Save pictures too, including the iPhone's HEIC photos.
- Titles and pictures of links are fetched only after you turn that on.
- Two Apple Shortcuts collect links when the computer isn't near. [Buckets](docs/manual/buckets.md)

### Your projects
- Press Ctrl+Enter on a worktree in Search to open the whole project in a free workspace: a
  terminal, your own editor and, if you like, Codex, Claude Code or opencode. kuwai asks once per
  project, and again only when its setup files change.
- The notch shows how far a long command in Kitty is, when the command reports it.
- With several agents in one folder, Enter goes to the one that has waited longest. Search finds
  tasks by branch.

### Quieter
- At rest the notch shows only what needs you. Working agents, limits and updates wait inside until
  you open it, and nothing takes turns. Prefer the old way? Turn off **Only what needs you** in
  **Settings → Island**.
- The finished count falls as results come into view. Only a new question makes the notch move.
- **Agents** shows what needs you first. Finished results show the last sentence, files changed
  and whether a test command passed. Press G to group them by project.
- Expand a T3 thread in **Agents** to see its helpers and their last updates.
  Two questions from one helper count twice. Open the parent thread to review them.
- Choose **Done** for one result. **Clear 38** includes all
  38 results in that group, even the folded ones. **Undo** brings the batch back.
- Kuu says when each agent finishes, needs you or stops, not only the first one.
- The notch no longer warns about temporary space that is almost empty. It speaks up at 90%.
- **Work in progress · until the job ends or 15:26** now reads **Awake for a task · until it finishes**.
- The dictation pill takes the notch's own colours, by day and by night.

### Typing
- Every text box edits the same way: Ctrl+Backspace and Ctrl+Delete take a word, Ctrl+U clears to
  the start, Ctrl+A selects, and undo brings back only the last step.
- In a password box they no longer wipe the part after the cursor. **Show password** hides again
  when you leave the box or share your screen.
- The key that wakes a dark lock screen is now the first letter of your password.

### Password prompt
- The title says what you are approving, such as **Install updates**. The exact command is
  one click away under **Show details**.
- It says when a password was wrong, how many tries are left and when a pause ends. If the request
  changes while you type, it clears the password and tells you.
- Ctrl+Backspace, Ctrl+U and the other editing keys work.

### Motion
- Search, Controls and Buckets turn around smoothly when you close and reopen them quickly.
- The volume and brightness display stops at once when you dismiss it, and stays still with
  Reduce Motion on.
- The dots on the lock screen react together instead of trailing behind your typing.

### Two screens
- Put a screen above or below the other in Displays. Push past an uneven edge to cross it, or turn off **Slide onto the next screen** in Mouse & Trackpad.
- Floating windows keep their size when they fit and recover it on the way back. Screenshots keep the original pixels at fractional scales. A region recording stays on the screen showing most of the selection.

### Wi-Fi
- **Share Wi-Fi** in Controls shows a code a phone can scan to join. It disappears while you
  share your screen.
- With a second, unused Wi-Fi adapter you can start a hotspot. We haven't tried that on real
  hardware yet.
- Join work and school networks, and hidden ones, without a terminal. kuwai asks for the
  sign-in server's name, checks it, and can remember the network.

### Faster and steadier
- Settings opens about three times sooner.
- Settings and other panels stay open when a window elsewhere closes. They used to close by
  themselves now and then.
- Menus and cards give back all their memory when they close.
- Opening Controls and Notifications again and again no longer adds memory each time, or much less.
- Settings are saved safely when the disk is full.
- Search finds the Git worktrees of your projects.

### kuwai can be used without seeing it, and without a mouse
- kuwai now speaks to the screen reader Orca. Search results, notifications, the assistant's
  answers, errors and progress are read out, once each. We tried 13 everyday tasks with Orca
  and the keyboard only, from starting an app to unlocking the screen.
- `Super+F5` turns the screen reader on or off, also on the lock screen. So do **Settings →
  Accessibility**, the launcher and `kuwai reader on`. When Orca is missing, kuwai says what
  to install.
- The magnifier has a place in **Settings → Accessibility** and in the launcher.
- **Increase contrast** is much stronger: brighter text, clear edges round every control, a
  thicker ring where the keyboard is, and no see-through glass.
- The lock screen, the login screen and the password prompt say that they are checking and
  what went wrong. What you type is never spoken.
- Escape from a message you are reading goes back to your notifications. It used to close
  everything.
- **Reduce motion** and **Reduce transparency** reach the last places that ignored them.
- How it was tested, and what doesn't work yet: [Accessibility](docs/design/ACCESSIBILITY.md).

### Quicker and calmer
- A panel opened with a key can be read about a third sooner. Its content grows with the
  island. It used to come after it.
- The question before **Sleep** says when an agent is working and would be interrupted.
- Sliders answer the press. They used to wait for the release.
- A row or card you are swiping goes back if the drag is interrupted, and Escape lets go of it.
- Every menu looks and moves the same. A check marks the choice in force.
- The Settings search understands more everyday words ("wifi", "shut down", "clear
  history") and opens things that live outside Settings.
- "Answer" and "Allow" on a notification are never red, and only one button is filled.
- The sound button in Controls opens the list of outputs. It used to switch to the next one.
- The assistant's buttons grow with **Text size**.

### See what starts when you log in
- **Settings → Power → Starts when you log in** and `kuwai startup` list the services you
  added, what each uses, and a switch for each. A change counts from your next login.
- The System panel shows the memory Linux only keeps ready as its own part. Before, it was
  counted under "the kernel, drivers and the system's services".

### Updates, recovery and everyday fixes
- Software Update labels a new build when the version stays the same. An update with
  no Arch packages can go ahead. kuwai makes up to three short attempts to connect
  to the release server and explains how to check again.
- Signed system sync prepares files from root’s checked release. Package updates work
  from opened files and keep the package manager locked while recovering an interrupted
  database replacement. Running sync again finishes recorded system changes.
- An update can fetch a broken download again and go back if the new shell starts
  and dies. If the shell can’t load, help and an idle lock are available while it recovers.
  Omarchy’s lock shortcut locks the screen again.
- Installation stops before the reboot offer if checks fail. Undo explains what stays
  and keeps files you edited. Cleanup rechecks its plan before moving files, reports
  what it skipped and lets you restore the batch you chose.
- Game clips can include sound. Recording checks that the game still has focus
  and skips ambiguous audio streams. A failed recording reports the problem
  and removes the unfinished clip. The mixer names each app’s output, and menus and
  confirmations are easier to read over a busy background.
- The Arch virtual machine lab now exercises interrupted installs, updates, login
  and undo. [How to run it](docs/BOOT.md#in-a-virtual-machine).

## 0.5.0 — 2026-12-26

### One lock screen, one login, one screensaver
- The login screen and the screensaver use the clock you chose for the lock
  screen, the same size and in the same place, so nothing jumps between them.
  Your picture and the password sit where the lock screen has them.
- Notifications on the lock screen open into a list you can scroll. A card's
  arrow opens the message right there, with the earlier ones from the same
  conversation. Chats and codes stay hidden until you unlock.
- "Clear all" clears what may be cleared while locked, and "Undo" brings it
  back.

### The assistant uses the agent you already have
- The assistant can answer with your ChatGPT account, through Codex, or with
  OpenCode and its free models. A model on this computer still works, and sends
  nothing out.
- `Ctrl+K` shows who can answer, where your messages go and how much of your ChatGPT
  plan is left. If you're signed out, it opens Codex's own sign-in.
- kuwai asks before a chat that began on this computer goes to an online service.
- ChatGPT and OpenCode run in a closed box, away from your files and the settings of
  your coding agents. In Agent mode every command and every change asks first.
- When something goes wrong, the assistant says what happened and what to do: signed
  out, plan used up and until when, no connection, or an agent that needs an update.

### Agents can do more on their private desktop
- An agent reads a web page as text and fills in its form by name, with choices and files.
  Electron apps and Chrome work by name too.
- It hears how a command ended and what it printed. `kuwai desktop exec -- npm run dev`
  runs a command from the agent's own shell on its desktop.
- A desktop ends a minute after its agent, with everything on it. It used to stay for 20.
- A program that uses up the desktop's memory ends, and the desktop goes on.
- An agent can ask you to sign in somewhere, and sees nothing while you do. It can leave
  you a picture or a short film of what it made.
- You can let a desktop use your own Node, Bun, Rust and Python. The card asks first.
- `kuwai mcp install opencode` adds kuwai to OpenCode.

### Agents work faster on their private desktop, and ask you less often
- An agent can ask for several steps at once, such as filling in a form and saving it.
  You see all of them on one card. Six test tasks need 8 approvals where they needed 15,
  take 2.4 seconds instead of 20 and cost a tenth of the tokens.
- A button that worked no longer counts as a failure. Three of them used to pause the
  agent's permission, so it couldn't even add up on a calculator.
- Codex can see the pictures of its desktop. It never could.
- You can only allow a long request after its last step was on the screen. Until then the
  button says **See the rest**. Denying works at once.
- The answer says what was done, what wasn't and when kuwai can't tell. The same request
  sent twice does nothing the second time.

### kuwai knows more laptops
- kuwai now looks for known problems of your hardware when you install it, after
  `kuwai update-self` and in `kuwai doctor`: a missing driver or firmware, Wi-Fi and
  camera chips that need something extra, docks, touchpads, Macs, Surface and more. It
  says in plain words what it found and what helps ([Your hardware](docs/manual/hardware.md)).
- Nothing is changed by itself. Advice we could not try says **Reported by others, not
  tested by us**. The full installer adds only packages we use ourselves.
- With NVIDIA's open driver, the full installer no longer turns on three old sleep
  services. The driver saves the card's memory without them.

### Stop charging at 80% on many more laptops
- **Limit charge to 80%** was only for Lenovo laptops with conservation mode. It now
  shows wherever Linux offers a limit: many ThinkPad, ASUS, Dell, LG, Huawei, Samsung,
  System76, Toshiba and MSI laptops. We could only try it on a Lenovo.
- kuwai reads back what the laptop kept and shows that. It says when only one of two
  batteries has the limit, and when the laptop forgot it.
- For laptops that forget it at every start: `kuwai system tune --only battery-limit`
  ([how](docs/manual/hardware.md#stop-charging-at-80)).

### Eleven more wallpapers, nothing to download
- **Mountain**, **Curves** and **Kanazawa** come as a day and a night picture, so
  **Day/night** can change between the two.
- **Mount Fuji**, **Susuki grass**, **Small waves**, **Steppe night** and **Chikugo
  evening** are single pictures: Japanese prints and a Russian painting that are free for
  everyone to use.
- They are in **Themes → Wallpapers**, in every theme. Who made each one, its licence and
  what we changed is listed in the credits beside the pictures.

### Rain and Tide, live wallpapers without a video
- **Themes → Live** now has **Rain**, which runs down a window over your own picture, and
  **Tide**, a dark sea under it. Nothing to download or render.
- They keep the graphics chip working while you see them, and stop behind windows, on
  battery and on the lock screen. `kuwai wall draw rain` does the same from a terminal.
- Choosing another picture keeps the rain, and each screen's rain falls over that screen's
  own picture.
- Turning one of them off could restart the shell. It no longer does.
- They ask much less of the graphics chip: on a 1440p screen Rain went from about 90 % of an
  Intel chip to 22 %, and looks the same.
- A video wallpaper asks for less too, about half as much on the same screen: the desktop no
  longer blurs the whole screen again for every frame of it.

### Wallpaper Engine videos, found by themselves
- `kuwai wall import` finds the video wallpapers you have in Steam, also in a library on
  another disk. You can still name a folder: the Steam folder, a library or the Workshop
  folder all work now.
- When Steam or the wallpapers aren't there, it says which of the two is missing and what
  to do. It works with videos only; scenes need another program.
- **How to add** in Themes can be read at every text size: it scrolls, and nothing shows
  through under it.

### kuwai needs less memory
- The shell keeps its compiled shaders in a folder of its own. On NVIDIA, a browser could
  wipe the shared one. The shell then compiled them all again and held on to the driver's
  compiler, about 50 MB. You should see the difference from the second start on.
- The drop shelf is built when you first use it, not at every start.
- The helper that lets a video or a call keep the screen on uses 6 MB instead of 15, and
  no longer needs `python-gobject`.
- The helper behind GitHub and Gmail notices starts at 11 MB instead of 20, and the
  password prompt on NVIDIA at 23 instead of 34.
- The password prompt's two helpers, 6 MB each, run only while something asks for your
  password. After you have used it, the prompt starts afresh the next time you lock.
- Bluetooth pairing waits with 6 MB instead of 16. A request the device takes back at once
  no longer shows.
- The first search after you log in opens as fast as the ones after it. kuwai gets it ready
  in the background 40 seconds after the start.

### The fox says hello
- Reach the notch with the pointer and the fox looks out on the other side, swings once and
  hangs there while the notch opens. It is gone as soon as you leave.
- **Settings → Island → Fox** still turns it off.

### Pulling feels the same everywhere
- Panels, cards, the clipboard, notes and the assistant follow the pointer or two fingers
  one to one. Past the end they give a little and come back with the speed you left them.
- You can catch a panel while it is still closing, and pull it open again.
- `Esc` lets go of a panel you are holding, and it goes back.

### Fixed
- A default install on a fresh Arch stopped at a package Arch doesn't have. It now leaves
  out what your repositories don't offer and says so. Bluetooth works right after an install,
  and the installer asks its questions again.
- With the desktop starting behind your lock screen: when kuwai can't load, the login screen
  comes up directly. Before, a spare lock screen took your password first, and the session it
  opened ended a few seconds later.
- Firmware updates show up by themselves. kuwai read a list that nothing on
  Arch ever downloads, so the row stayed empty for most people.
- A window you drag or resize stays under the pointer. It used to trail behind it.
- The warning that the processor is too hot names the app that is working the hardest.
- `kuwai system sync` works when your cache folder is a link to another disk. It used to
  refuse, so the login screen could stay old for weeks.
- Undoing the installation says so when part of it couldn't be undone, and can be run again.
  It used to say "undone" either way.
- Undoing **wait-online** no longer turns the network wait back on when it was already off
  before kuwai.
- A short critical notification that only the notch would show is shown. It used to vanish.
- Adding a keyboard layout in **Settings** keeps the variant of the others, such as
  nodeadkeys.
- After you delete your last chat, the assistant forgets its summary and its waiting
  messages. A new chat no longer takes the place of an empty one that has a message waiting.
- A Bluetooth device that is connected but not paired disconnects when you click it.
- **Settings** keeps the chosen page or search result in sight when names take two lines.
- **System files need syncing** says **Syncing…** until the sync has ended, and says when it
  didn't finish.
- A program that keeps crashing is told once an hour. One browser used to fill the whole
  list.
- A closed window of an app no longer counts as **A background service stopped**.
- `kuwai doctor --github-ssh` also gives up on a lost connection after 4 seconds and tries
  again, up to eight times.
- In **Themes**, the arrow keys move between the pictures again. From the last one in a row
  `→` goes to **Apply** and the options beside it, and `←` goes back. `Tab` goes straight to
  the options.
- **Colors** under a wallpaper was cut off on most screens. Everything beside the pictures
  now fits without scrolling.
- Changing the theme or the font no longer closes a kitty window that is just opening.
- On a computer without systemd, a slow start could leave two copies of the
  desktop running. kuwai now waits for the first one.
- The installer now offers `bubblewrap`. Without it, the assistant could not use
  ChatGPT or OpenCode.

## 0.4.0 — 2026-12-24

Answer your agents from any terminal, work on your other computers without losing
your place, take back a system update that went wrong, and share your screen
without showing your messages. 0.3.0 was never published on its own, so its notes
below are new to you too.

### Answer your agents from any terminal
- When Claude Code, Codex, Qwen Code, Kiro, Devin or OpenCode needs a yes or no,
  you can answer on the island, in any terminal. It is off until you turn it on:
  `kuwai agents connect claude --answer`, or the switch in **Settings → Agents &
  Assistant**.
- An agent whose window you are in asks there, as before. So does one that asks
  while the screen is locked, or that waited 45 seconds.
- The other agents have no safe way to be answered from outside. `kuwai agents
  connect NAME --answer` and Settings say why.
- Changing an agent's own settings, or a file kuwai uses for this, now asks you to
  hold the button.

### A fox lives in the notch
- When an agent needs you, a small fox leans out of the notch and its orange tail lifts
  toward that agent. When a job of ten minutes or more is done it opens nine tails, at
  most three times a day, and curls up in green.
- It takes the place of the paper moth and keeps the setting you had for it. **Settings →
  Island** has **Fox in the notch**: Off, Quiet or Lively. It stays away while you share
  your screen, record, talk to kuwai or use something in full screen, and during Do Not
  Disturb.

### Three pictures of our own
- **Water eaves**, **Moon reeds** and **Paper fold** come with kuwai, each for night and
  for day. Nothing to download: they are in **Themes → Wallpapers**, and **Day/night**
  can change between the two.

### Your shortcuts stay through an update
- An update no longer lets the desktop read its files while they are being changed.
- If the computer is so busy that your shortcuts don't load in time, kuwai says so and
  loads them again by itself. It also needs much less time for it.
- An update waits for a slow start of the new version instead of going back to the old one.
- `Super+Ctrl+L` turns off the screens and nothing else. Music, downloads and agents go on,
  and any key or the mouse wakes them.
- A web app you add gets the site's own icon.

### Movement the way you like it
- Settings, Appearance, **Movement**: Calm, Natural or Lively, for the panels and the windows
  at once. Things that close never bounce.
- Dictation draws your voice as one soft line instead of jumping bars. In silence nothing moves.
- **Window corners**: slight, medium or round, always one continuous curve.
- **Dim other windows** lets the window you use stand out a little. Video players stay bright.

### Your other computers, one step away
- **Computers** lists the ones you reach over SSH and opens a terminal there that
  comes back by itself after a dropped connection.
- The notch says when a long command there ends, when something needs you, and
  when the connection drops. Nothing is installed on the other computer.
- Drop files on the notch and choose the computer: they land in its
  `Downloads/kuwai`. `kuwai computers` does the same from a terminal.

### Who is calling
- A call from Signal, WhatsApp, Discord, Slack, Teams or a phone paired with KDE
  Connect gets its own card in the island: who it is, their picture, and **Answer**
  and **Decline** when the app offers them. It stays until the call ends.
- Do Not Disturb, screen sharing and your rules for games and fullscreen apply, also
  when the app marks the call as critical.

### Undo the last system update
- **Undo the last update** in Software Update, or `kuwai update undo`, puts every
  package back to the version it had before. You read the list first, and it says
  when a restart is needed.
- The older packages come from this computer. If some were cleaned away, kuwai
  names them and offers to fetch them from the Arch archive. Signatures are always
  checked.
- It refuses, before changing anything, when going back could leave a kernel
  without its modules or a graphics driver in two versions. AUR packages stay as
  they are.
- Clearing old packages from kuwai now keeps the ones an undo needs.
- Run `kuwai update install-helper` once after this update: the part that asks for
  your password has changed.

### Why is my computer slow?
- Ask it in the launcher ("slow", "lag" or "hot" finds it), in the System panel,
  or with `kuwai slow`. kuwai looks for about five seconds and names the likeliest
  cause in one sentence, with a button for what helps.
- It tells apart: memory running short, one busy program, heat, a power mode that
  saves energy, a full or busy disk, many agents or builds at once, a screen on
  the other graphics card, and updates or upkeep. If nothing is wrong, it says so.
- The last slow moments are listed with their cause. Nothing extra runs while the
  page is closed.

### Put a saved machine back
- `kuwai import FILE` shows how this computer differs from one you saved with
  `kuwai export`: apps, screens, settings and shortcuts. It puts back the groups
  you pick, and nothing without a yes.
- The machine as it was is written beside the file first, so the same command
  returns it. Screens go back by themselves unless you confirm them.
- `kuwai export` now also writes down your screens and shortcuts, and every
  setting instead of only the ones you changed.
- Choices brought in with **Import settings** no longer get lost when the session
  writes its own before you sign in again.

### The island
- When something ends while you are looking at another item, its mark turns
  into a tick or a warning before it leaves.
- A focus session stays one item from Focus to Break and back.
- A button that did nothing says so. If the player ignores Pause, its card says
  the player didn't answer and the button is ready for another try. With the
  card closed, the notch says it.
- Weather that couldn't refresh says how old it is and whether you are offline,
  and it loads again when you are back online.
- The usage panel says when you are offline and when it last checked.

### Dropping files on the notch
- The tray arrives with a short fade.

### Settings with the keyboard
- `↑` and `Shift+Tab` through **Settings → Shortcuts** no longer get stuck on a row
  while the computer is busy.

### Privacy
- Chat apps, password managers, notifications and the island stay hidden from
  the first picture of a screen share to the last. Until now the first one, and
  the first change after about half a second without one, could show them.
- A share through the screen-share dialog is noticed as it starts and as it
  ends, so notifications go quiet and come back at the right moment.
- Slack, Element, Fractal, Beeper and Proton Pass are hidden too, and the apps
  already on the list also when you installed them from Flathub.
- Your own screenshots still have them, unless somebody is watching. A picture
  you take with a command of your own needs `kuwai uncover` in front of it.

### Sharing your screen
- Starting a share says so once. It used to say Do Not Disturb first.
- When the share ends, the notch says so, and whether your notifications are
  back. It used to say Do Not Disturb was off, which you had never turned on.
- The two halves of a longer note no longer cross each other while the notch
  opens.

### Reply to all
- A mail to several people offers **Reply** and **Reply to all**, and names who gets
  it. It works on the notification, in the notification center and in the island.
- A reply that promises a file is held once: a file can't be added there, and it
  says so.
- Clicking a mail or GitHub notification opens its page again after the feeds were
  restarted, and marks it read.

### Subtitles for a film in the browser
- **CC** in Now Playing works for a film in Chrome, Firefox and Zen too. It presses
  the site's own subtitles button: no extension, no keys, and the window can stay
  behind another one. It then says whether subtitles are on.
- It works where the page has one subtitles switch, as YouTube does. Where it can't,
  it says why: a site with a menu, a page without subtitles, or a browser that hides
  its buttons. Firefox and Zen do that until accessibility is on for the desktop.

### Your agents' skills in the launcher
- Type `skill` and a word to find a skill of any of your coding agents, by its name
  or by what it does. An ordinary search shows up to three that fit.
- `↵` copies it the way the agent takes it: `/review`, or `$review` for Codex. Came
  from a terminal with an agent or from T3 Code? The island says where to paste it,
  and when that agent doesn't have the skill.

### Install a coding agent
- **Settings → Agents & Assistant** lists the agents you don't have, folded into one
  row. **Install…** shows the maker's own command, and runs it in a terminal after
  you say yes. `kuwai agents install NAME` does the same.

### Which Bluetooth device wins
- **Settings → Sound** has an order for your Bluetooth devices. When two are
  connected, sound goes to the higher one. Pick the other yourself while both are
  here and it keeps the sound until it disconnects.
- A lower device set to Always no longer takes the sound from a higher one; the
  notch asks. During a call the higher one asks too.

### The graphics card that stays on
- On a laptop with two graphics cards, kuwai looks once after you unplug. If the
  NVIDIA card can't sleep, it says which app or that the desktop keeps it on, about
  how much battery time that costs, and what ends it. It says so once per trip.

### Faster and lighter
- kuwai keeps the compiled form of its own files between starts. The first start
  after an update takes as long as before, every later one needs about a third
  of the processor time. With two monitors it holds about 40 MB less at rest.
- The login screen does the same with a folder of its own that only it can open.
  It starts with about half the work and holds about 18 MB less. An existing
  login screen gets this with `kuwai greeter update`.
- Icons and the marks in the island build only what they show, on every monitor.

## 0.3.0 — 2026-12-24

Send files to your phone from the notch, snap windows to the edges, keep an eye
on every coding agent, and put your old setup back exactly as it was when you
remove kuwai. First published with 0.4.0.

### Sharing
- Drop files, text or a link on the notch: **Keep here**, **My phone** or
  **Someone nearby**. The launcher sends the newest screenshot the same way.
- What others send you waits for your yes and lands in `~/Downloads/kuwai`.
  Phones use the LocalSend app or just their browser.

### Agents
- `kuwai agents` lists your coding agents and what each one tells the island.
  `kuwai agents connect NAME` adds kuwai to that agent's own hooks, so it says
  finished, needs you or failed from any terminal; `disconnect` takes it out.
  `kuwai agents run NAME` follows one that has no hooks until it ends.
- One notice per event, and none for the window you are in.
- Clicking or typing on an agent's private desktop takes it over at once.
- Software Update checks agent releases at most once a day, keeps the last
  known versions offline and explains failed updates.

### Windows and spaces
- Drag a floating window to a side for half the screen, a corner for a
  quarter, the top to maximize. A frame shows where it will land first; pull it
  away and it has its own size again.
- In Mission Control a dragged window shrinks to the size of a space and lands
  where the pointer is, wherever you took hold of it.
- What the session has to say ("Nothing minimized", a mode, the resize keys)
  shows in the island instead of Hyprland's own banner.

### Leaving and sleeping
- Shutting down asks open apps to close first. One that has something to save
  is named, and you can cancel or go on (`Let me save first`, in Power & Idle).
- After a sleep that cost far too much battery the island says so once, and
  Battery shows the last sleep.
- A USB drive's card ejects it, and says when it is safe to pull out.
  `kuwai drive` and the launcher do the same.

### Sound
- The ear notice is for headphones only: never for speakers, a car or a TV.
- Volume steps sound even, stop at 100%, and are finer with `Shift`.
- Each app can remember its own output; a call that made your headphones mono
  has **Restore stereo**.

### Lock screen and Settings
- Six lock faces: Quiet, Behind, Day, Listen, Poster and Night. The clock and
  the hint stay readable over a sharp, busy wallpaper.
- Settings is 19 pages in four groups, with search.

### One look
- 31 apps follow the theme. `kuwai look app NAME on|off` picks which,
  `kuwai look undo-apps` puts their own files back.

### Setting up and going back
- `kuwai setup` walks through a new machine; the launcher installs, removes and
  sets up apps. Updates check for room first.
- Software Update can go back to the version of kuwai you had before, and an
  update restarts the background helpers it changed.
- Removing kuwai restores your own mpv configuration too. 0.2.1 left it changed.

### Early warnings
- When programs stall waiting for memory, one calm alert names the app that
  holds the most and opens System. Nothing is closed for you.
- Rehearsals, release checks and `kuwai work` share one low-priority group with
  a memory ceiling, and wait while memory is short.
- A graphics card fault (NVIDIA or Intel) is told once, in plain words.
- `kuwai doctor` has a hardware section: graphics card, SSD health, heat, the
  firmware list, encryption, Secure Boot. `kuwai firmware` refreshes that list.
- Every mounted data disk is watched, and one with no room left says so.
- Temporary space has a limit of its own, and the island warns before it runs
  out. `kuwai doctor --space --clean` offers what is safe to remove.
- **System → Network → Check** says where a GitHub connection breaks: the
  router, DNS, the website, the API or SSH.

### What needs you
- Notifications, Agents and Usage are now one panel with three sections
  (`Alt+1`–`3`, or `Alt+←` and `Alt+→`). System and Cleanup keep their own.
- `Super+Ctrl+N` goes to what needs you: the notification on screen, else the
  agent that has waited longest, else the Notifications centre.
- Changed keys: Notes moved from `Super+Ctrl+N` to `Super+Shift+J`, and
  `Super+Shift+Alt+N` is free. If you had moved Notes to a key of your own,
  set it again in Settings.

### Launcher
- Actions, settings, shortcuts, files and modes have coloured icons with one
  shape and light, and agents and services wear their own marks.
- Every kuwai shortcut can be found by name or by its keys, and run.
- Give a result an alias (`Ctrl+Shift+A`) or a shortcut that works anywhere
  (`Ctrl+Shift+K`).
- Hold `Alt` for numbers, `Ctrl+1`–`9` to open in a workspace, `Ctrl+R` to
  repeat, `Ctrl+C` to copy, `Up` for earlier searches. The full list is in the
  [manual](docs/manual/island.md#keys-in-the-launcher).
- `Ctrl+Enter` on a calculation pins it, as the launcher always said it did.

### Safer approvals
- An agent's command shows its line breaks (`⏎`) and any hidden characters.
  One too long to read in the panel can only be opened or denied there.
- **Hold to allow** now also covers `/bin/rm -rf`, `bash -c`, `git -C … push
  --force`, a script piped into Python, and writes to your shell, git, ssh,
  Claude or Codex settings.
- If the request changes under your pointer, the hold starts again.
- A reply from the assistant can no longer load a picture from the web while
  it is being written.

### Your coding agents
- **Settings → Agents** has a switch for each agent and each of its accounts.
  Off means kuwai stops showing it, checking its limits and alerting for it.
  It stays signed in and on in T3 Code, and it still appears when it's
  waiting for your answer.
- Cleanup covers every agent it knows: older versions where they pile up, and
  caches that are made again. It keeps the version in use and the one before,
  and never touches sessions or sign-in.
- Spend counts Grok Build and Gemini under their own names.

### Fixes
- The assistant's text follows Text size.
- A failed update marks the step that failed.

### SSH agent choice
- `kuwai ssh-agent bitwarden` points ssh and git at Bitwarden's SSH agent
  (`1password` and `none` too; `gcr`, GNOME Keyring's, stays the default).
  Open a new terminal after switching. `none` leaves the choice to your next
  login session. Until the agent starts, ssh falls back to keys in `~/.ssh`.
- `kuwai doctor` says when the chosen agent isn't listening (with where to
  turn it on), or when the shell you run it in still uses the old one.
- Locking and unlocking now tell logind (`LockedHint`), so apps that lock with
  the screen, such as Bitwarden's "On system lock" vault timeout, follow it.

### API keys in Bitwarden
- `kuwai secrets migrate --to bitwarden` copies your keys into Bitwarden
  through `rbw` and checks each copy before switching. Your login keyring
  stays the default and keeps its copies until you add `--prune`.
  Use `--to keyring` to go back.

### Bitwarden in the launcher
- Type `pw ` then a name, username or folder to find a login with `rbw`.
  `↵` copies the password, `Alt+↵` the username and `Ctrl+↵` the current code.
  Logins stay hidden while you share your screen. Copies skip clipboard
  history and expire after 30 seconds.

### Files (Shiori) everywhere
- The launcher searches Shiori as you type (three letters, or `f ` / `/` for
  files alone): files, screenshots by their text, meetings, dictations and
  capture notes, each with a kind pill, right under apps and actions. `↵`
  opens a file (`Ctrl+↵` its folder, `Alt+↵` copies its path); a meeting or
  dictation opens in Files, `Alt+↵` copies its text. Without Shiori, `fd`
  answers as before.
- Files opens on a Recents shelf, with All, Files, Shots, Meetings and
  Dictations filters (`Alt+1`–`5`). Meetings and dictations show their text,
  with Copy text in place of the file actions.

### Now Playing: lyrics
- A Lyrics view (the quote button, or `Y`): synced lyrics from LRCLIB follow
  the song, a click on a line jumps there, plain lyrics when that's all there
  is. Asked only while the view is open, cached in `~/.cache/kuwai/lyrics`.

### Display: Dim
- A Dim slider under Warmth (and "Dim screen" in the launcher) lowers the
  screen below the dimmest backlight through hyprsunset, never under 55 %,
  and comes back after a restart.

## 0.2.1 — 2026-12-08

### The notch from the keyboard
- Super+Ctrl+↵ takes the keyboard to what the notch shows: its card first,
  then the toasts (fanned out, their clocks paused), then the capsules (← →
  between them, M for the notch menu), else the notch menu. Press it again,
  or Esc, and the keyboard goes back to your window.
- Super+Shift+⌫ dismisses the newest peek, toast or card without taking the
  keyboard from your window.
- One set of keys on every card: ↵ or Space does the obvious thing (copy a
  code, approve, open), 1–3 press its buttons, R replies, C copies, S snoozes
  for an hour, ⌫ dismisses, Esc lets go. The keys show only while the
  keyboard is on the card.
- Notification Center: ↵ on a notification that opens nothing now shows the
  whole message instead of clearing it unread; P or Shift+↵ always reads it,
  1–3 press its buttons, C copies. Super+/ starts with the Essentials.

### Power & Idle
- Settings → Power & Idle shows every hold keeping the screen awake right now
  (Caffeine, an app, fullscreen, a call, a screen share) and the next idle
  step, with per-app rules to keep awake or to ignore.
- External monitors' brightness (DDC/CI) rescans and retries by itself when a
  monitor stops answering.

### Reliability
- Tray icons the tray lost come back after the shell starts and after a wake.
- Paste types with your keyboard's own layout, so Ctrl+V lands on non-US
  layouts; the clipboard never keeps password-manager copies, and text and
  images each keep to their own size budget.
- Restart into another system once (BootNext) from Power, without changing
  the default.

### Polish
- Dictation's edge glow follows the theme and moves smoothly along the edge;
  toasts stay on the screen they came up on, and presses and panels feel
  tighter across the shell.

### External brightness (DDC/CI)
- Fixed a `libddcutil` handle leak in `lib/brightness/brightness.py`: cancelling
  a brightness ramp or clearing a monitor's bus during a Hyprland topology event
  no longer leaves `/dev/i2c-*` locked behind `brightness.py`'s own `flock`,
  eliminating recurring `DDC discovery failed: timed out` errors.
- `initialize_ddc()` now drains any active external ramp workers and releases
  all open `libddcutil` handles before running `ddcutil detect`.
- `brightness.py --serve` now releases all open `libddcutil` handles cleanly on
  shutdown, with regression coverage for mid-ramp cancellation and bus resets.

## 0.2.0 — 2026-12-08

### Welcome
- A new install opens Welcome: the four keys that reach nearly everything, and
  clipboard history and GitHub/Gmail notifications to turn on if you want them.
  After an update, the notch says so; a click shows what's new.
- kuwai is an AUR package (`kuwai`): pacman installs everything it needs, and
  `kuwai-setup` sets it up in your home.

### Files (Shiori)
- Files is an island panel (the launcher's "Files (Shiori)"): search by
  kind, source and date, with finished words folded into chips you can
  remove; a thumbnail grid for images and screenshots (Tab switches); a
  preview with the match, where the file came from, its size, age and
  folder; Quick Look, duplicates, copy path or URI. A file sent to
  the Trash waits behind an Undo.
- Its index comes from Shiori's own helper (`kura serve --stdio`), which runs
  only while the panel is open. Shiori's standalone window floats centred.

### System, in detail
- System has four sections (Overview, Activity, Network, Security), with GPU,
  Screen time and Ports as fixed switches inside them.
- The CPU, GPU and Battery cards on Overview open a detail view (1, 2 and 3
  jump between them; Esc or ← goes back): package power from RAPL against
  its sustained and burst limits, P- and E-core clocks, the scheduler,
  throttling and any undervolt; whether the NVIDIA card is asleep, and if
  it is awake, what is holding it (a display, or the processes with
  `/dev/nvidia*` open), and its memory; the battery's state, health, cycles and wakeups. A helper,
  `kuwai-power-probe`, reads these only while a detail view is open.
- On Lenovo laptops with conservation mode, the battery can be held at 80 %
  (Power, or the Battery detail), and "Top up once" charges it full one time.
- Activity and Ports filter as you type (a letter, / or Ctrl+F turns the
  count into a field in place, "3 of 41"; Esc clears, then leaves). Their rows
  stay for a minute after you leave, so reopening doesn't start empty, and a
  cold start waits two readings before saying it can't read.
- Ports names well-known servers (Vite, Postgres, Redis, Ollama and others)
  when it only knows the process; Activity rows say Warm or Hot beside the
  colour.

### Notification Centre
- Clear N on a group marks every row it will take before you click. A cleared
  group folds into one ghost row (the app, how many, Undo with a ring that
  drains) until the undo window ends.
- Groups are ordered by what needs you, then by time. Gmail splits into Gmail
  and Gmail · Updates; mailing-list mail is marked as bulk at the feed, and
  its preview drops image stubs, bare links and unsubscribe footers.
- A row shows two lines (three for chats, eight when selected) and Read for
  the rest; Gmail's Archive is a hover chip (A archives); Shift+Delete clears
  a group.

### Wallpapers and the login screen
- Two new wallpaper transitions: Sweep, a frosted band of light that follows
  the sun, and Fluted, reeded glass opening from the notch (the Wallpaper
  change setting; Auto picks Fluted for a theme, and Sweep for a
  picture that has no subject map).
- Rain and Tide are live wallpapers drawn by a shader over the theme's still,
  at half resolution and about 30 frames a second
  (`kuwai-livewall target SCREEN shader rain|tide`). They draw only when
  uncovered, and never under Reduce Motion, on battery unless allowed, locked
  or blanked.
- Live wallpaper loops are encoded on the integrated GPU (HEVC, then H.264 over
  VA-API) before NVENC or the CPU; `kuwai-livewall prep-loop` makes a seamless
  1440p30 loop and a poster. Video, the pond and shaders pause while an island
  panel is open on that screen.
- The login screen's look is Breath: the picture behind uneven frost, clear
  at the clock and the password, rippling with each key, evaporating as you
  log in. Caustic is the other look (`KUWAI_GREETER_LOOK=caustic`).
- A panel that grows (a list getting longer) stays opaque and at full size as
  its shape follows; only opening, or another panel arriving, fades.

### The notch
- Notifications and Controls (with Sound) are the island's own panels, the
  notch grown (the phone's model): going between Agents, Usage, Notifications
  and Controls is one shape changing, and Esc goes back where you came from.
  Waybar and the floating pill keep the corner card.
- Notifications and Controls work at large text sizes: fields and tabs grow,
  control tiles go one to a row, the filters' tools move under them.
- A row you swipe away that has to stay (an agent you only marked read) comes
  back instead of hiding in its slot; a terminal agent is marked read in place.
- Every menu has the same rows, type and surface (the tray's menus too).
- Notifications opens with a Today row (the date, what's next, the weather);
  Controls has a Sound module (the output's volume; right-click mutes).
- Switching island panels and centre tabs crossfades instead of cutting.
- Text is one notch larger on a real scale (11 · 12 · 13 · 14 · 15 · 16 · 19
  · 22 · 26) and panels are 20 px wider; one colour means "on"; capsules
  keep a coloured edge only when something needs you.
- Capsules on the right can be swiped up to hide them until what they say
  changes (it never worked: the screen's edge stopped the pointer short).
- The Agents panel no longer repeats usage; it lives in the Usage section.

### Polish before the announcement
- Keys are named as a PC keyboard prints them (Super, Ctrl, Alt, Shift, Esc, Tab)
  on every cap, hint and footer; the ⌘ ⌥ ⌃ ⇧ glyphs are gone. Welcome's words are
  plainer and its key column grows with Text size.
- One spelling (UK: centre, colour, minimise) and one casing (kuwai) in the
  shell, the docs and the site.
- Usage, Updates, Agents and Cleanup each show one state at a time (loading,
  empty, error or content, never stacked); a failed refresh over a list says so on
  the list's own header or footer with Retry beside it. Orange means "needs you"
  and nothing else (charts and held packages no longer use it).
- Lock and login share one set of tokens for the clock, its line, the hint and
  the password cell; the farewell's moon and door are drawn, like its other marks.
- Clipboard, Lock, Login, Assistant, the volume and brightness HUD and the toasts
  are staged in the rehearsal, in their main states, at every Text size.

### Install and updates
- Rollback undoes migrations. A migration names what it changes in
  `# touches:` lines; the runner copies those paths first, puts them back at
  once if the migration fails, and `kuwai rollback` (and a promote or
  update-self that fails partway) puts them back when returning to a release
  that doesn't have that migration. A path you changed since is kept and named.
  `kuwai migrations --undo N…` does it by hand.
- A fresh Arch install works: the core packages now include what the desktop
  calls at once (awww, pacman-contrib, libpulse and pipewire-pulse, hyprsunset,
  hyprpicker, xdg-utils, polkit, upower, sqlite, and diffutils, which Arch's
  base doesn't have), install.sh refuses a Hyprland older than 0.57, and the
  island is the default bar.
- The stable copy is its own clone, so moving or deleting the folder you
  installed from doesn't break `update-self`, `rollback` or `version`.
- `bin/kuwai-cleanroom` (and a CI job) installs on a fresh Arch container as a
  new user and checks every step through to an uninstall that puts the home
  folder back.
- Screenshots need only grim and slurp (grimblast is gone); recording falls
  back to wf-recorder; an agent opens in whatever terminal you have.

### Motion
- Unlocking gives you the desktop at 400 ms instead of 760: the lock lifts
  with the shackle, not after it, and the release is computed from the tokens.
- Super+V, Super+N and Super+/ each have one entrance: the shelf, the centre
  and the key palette no longer stagger their rows after the panel arrives.
- Closing the island is quicker than opening it, and the clock and capsules
  come back together instead of one after another.
- A working agent's glow breathes slower and shallower, and holds still while
  you're in the panel; an alarm stops swinging while the pointer is on it.
- A toast moves on one curve and finishes fading before it is removed; a
  notification peek fades in once.

### Software Update
- Before you update, it names what pacman adds beyond the list (new
  dependencies, replacements); afterwards it says which steps happened, and a
  run where the Arch update worked but something after it didn't says "Partly
  done" instead of claiming nothing changed.
- Pruning the package cache after updating is a setting, off by default.
- Config files an update left beside yours (.pacnew) are compared with the
  right older version, each file reports how it went, and backups get names of
  their own instead of overwriting one another.
- "Only when you open Software Update" means no checks run by themselves.
- One preflight line before you update: anything that blocks it disables
  Update and says why; a new kernel, Arch news and handing off to the
  platform's own updater fold into "Before you update". Files to review are a
  vertical list.
- Firmware: on mains power, `fwupd` updates appear as a card and are applied
  one device at a time, never inside the pacman transaction.

### Cleanup
- Idle projects (with sweep) have Hold to clean on each row (or hold ⌫): the
  project's build folders move into a trash folder inside it. A click never
  cleans.
- Coding-agent leftovers are listed as "Comes back on its own": older Claude
  Code versions (never the one in use), `~/.npm/_npx` and Playwright's
  browser cache.

### On Omarchy
- kuwai can sit on top of a stock Omarchy install: Omarchy's base config
  loads first, then kuwai's, and your own `monitors.lua`, `input.lua` and
  `looknfeel.lua` still apply. Your `hyprland.lua` is kept aside and comes back with
  `lib/omarchy.sh overlay-off`, which also undoes the rest (see
  `docs/OMARCHY.md`).

### Security
- kuwai installs only signed releases: `kuwai setup` fetches one release tag
  and checks its signature (a key in `release-signers/`) and every file
  against the digest the tag carries before anything in it runs
  (`kuwai-verify` does the checking, and can check any copy by hand);
  `kuwai update-self` checks a release the same way, and refuses a tag that
  moves.
- What runs as root comes from root's own copy of a signed release, checked
  by root again each time: the login entry, the login screen, alarms that
  wake the laptop, the password prompt and the update helper. From a clone
  they install only with `--trust-clone`, which says it trusts every file.
- The update helper's password prompt names the whole transaction (how many
  Arch packages and exactly which versions, held packages, AUR packages);
  if pacman resolves anything else after it syncs, nothing is installed.
- Release keys can change: a release signed by a key root trusts can add a
  key, and the next one, signed by the new key, can drop the old one.
- The password prompt can run from a copy only root can change
  (`kuwai auth pin`).
- Clipboard history and the GitHub/Gmail feeds run only if you said yes
  (`kuwai collect`); installing asks.
- The login screen's installer shows its plan first, installs only committed
  code, and gets only the display settings it needs.
- One rule for secrets covers everything the assistant reads and its sandbox
  log; a terminal's last command goes to it only if you turn that on.
- Ending a process from the launcher can't hit a newer process that reused its
  number; the sandbox never removes a container it didn't make; calendar links
  stay out of process lists and must be HTTPS.
- Allow on an agent's request is bound to that request: the panel shows the
  request's own command in full, and the answer carries its id (kittymux's
  mux-ask ignores any other).
- Notification text keeps only bold, italic, underline and line breaks; an
  image tag, closed or not, can no longer make the shell fetch a URL.
- Package files are copied to a root-only folder before `pacman -U`, so a file
  swapped after the check is never the one installed.
- The assistant: secret-shaped text is removed from what it reads off the
  clipboard and selection; chat mode no longer reads the clipboard or runs the
  system audit; a page is rendered from the bytes already fetched, with the
  browser's network off. The sandbox folder is private to you.
- The login screen never takes code from a folder you can write; a theme
  reinstall keeps the old copy until the new one is in place.

### Under the hood
- `shell/services/reaperContract.mjs` and `Clipboard.qml` wire version 1 of
  Reaper's recording contract (`state.json`, boot/PID start-tick liveness,
  keystroke badge on the recording satellite, and seamless fallback to
  `recording.active`).
- First-class WhatsApp / ZapZap notification adapter (`NotifAdapters.qml`) and
  tray-hidden app waking from Notification Centre history (`Notifs.qml`).

## 0.1.0 — 2026-11-25

The first release. kuwai is a desktop for Arch Linux: its own Hyprland session
(Lua config, Hyprland 0.57 or newer) and its own Quickshell shell, built
around one status surface at the top of the screen, the island.

An earlier `0.2.0` label was written into `VERSION` and this file before
anything was tagged. Nothing was ever released under it, and everything it
listed is part of 0.1.0.

### Install and updates
- `install.sh` with `--dry-run`, `--deps` (packages from `packages/core.txt`,
  `optional.txt`, `fonts.txt`; `--yes` for no prompts), `--doctor` and
  `--uninstall`, which puts back everything it replaced, user services included.
- kuwai is its own login session. Its Hyprland config lives in
  `~/.config/kuwai/hypr/`, so the plain Hyprland session and `~/.config/hypr`
  stay yours. An install that used `~/.config/hypr` moves across with
  `./install.sh --separate-session`.
- A login screen on greetd (`sudo greeter/install`, `--undo` restores the one
  you had) that shares its design and password pill with the lock screen.
- The stable channel. Your session runs from `~/.local/share/kuwai`.
  `kuwai promote` moves it forward only after `kuwai-check` and a load test
  pass, and rolls back on its own if the shell fails to come up.
  `kuwai rollback` returns to the previous release.
- `kuwai update-self` updates stable to the newest release tag, checks it,
  runs its migrations and restarts. `KUWAI_UPDATE_REF` picks another ref, and
  a stable copy that is already ahead is left alone.
- `kuwai version` prints the version, the commit stable runs and the channel.
- `kuwai migrations`: when a release changes something an earlier one left on
  disk, the change is made once, in order, and recorded.
- The shell runs as `kuwai-shell.service`, so systemd restarts it when it
  crashes. `kuwai doctor` checks the session, notifications and shell.
- `kuwai backup` snapshots your own files, with diff and restore.
  `kuwai export` writes a portable machine manifest, with secrets left out.

### The island
- The notch holds the time and whatever is live: a recording, dictation, a
  timer or music. Hover for a one-row glance; click or pull it down to open
  everything. It grows and folds like the Dynamic Island, with continuous
  flared shoulders and a spring when a capsule changes state.
- Capsules float beside it, each with its own state colour: your agents
  (kitty panes and T3 Code threads, one mark per agent), an agent waiting on
  you (its own orange capsule), usage limits (which only say when you can
  carry on), system news and minimised windows (Super+O).
- Agents, Usage, System and Cleanup are sections of one panel, switched from a
  header strip or with Alt+1–4. Every panel works from the keyboard.
- Agents: calm cards with a status pill, grouped by where they run. A working
  agent shows its last three steps and its context fill. Answer Allow or Deny
  (Claude Code, Codex, T3 approvals) from the notch, through the agent's own
  hook; you never type into the pane.
- Usage: one bar per limit and account (Claude, Codex, Devin and more), plus
  what each agent spent and the tokens it used, read from this machine's logs.
- System: memory by app, with a browser's processes counted once.
- Cleanup: skills no agent has used in 30, 90 or 180 days, what they cost
  every session, and duplicates. Everything goes to the Trash and Put back
  restores it.
- Privacy dots for the mic, camera and a shared or recorded screen, each
  naming who is using it.
- While you were away: after the screensaver or an unlock, a short recap of
  what happened.
- Idle projects (with [sweep](https://github.com/KitsuneKode/sweep)): old
  projects holding space worth getting back.

### Notifications and the centre
- kuwai runs its own notification server, with a Sonner-style toast stack.
  Important notifications peek out of the notch, and apps can offer their own
  buttons there.
- One notification centre (Super+N), with Notifications, Sound (a per-app
  mixer and outputs) and Controls (Wi‑Fi, Bluetooth, DND, Night Shift,
  Caffeine, mic, Reduce Motion, battery, brightness).
- Swipe a notification away and undo a clear. Stale news leaves on its own.
  Chat messages never show on the lock screen.
- One rule decides who may interrupt. An agent asking you reaches you
  everywhere. Under Focus, DND or screen sharing nothing grows the notch.
- GitHub and Gmail feeds (`kuwai feeds`). Bot reviews and failures toast; the
  rest waits in the centre.

### Launcher, clipboard and assistant
- Launcher: apps, a dock of what you use most, a real calculator (units,
  currency, percentages), processes and ports (`!`), and packages from the
  Arch repos and the AUR (`+`).
- Clipboard island (Super+V): a shelf of cards with fzf search, Quick Look,
  actions, OCR, pins, rendered Markdown, code and Mermaid, and masked secrets.
  A delete is held for five seconds before it is final.
- Assistant (Super+Ctrl+Shift+A): a local agent on Ollama that uses tools and
  asks before it acts, with sandboxed chats.
- Timers, a pomodoro, reminders and alarms that grow out of the island; a
  shortcuts sheet (Super+/); settings with search and a reset beside every
  changed row.

### Look
- 13 themes, each with a native `theme.toml` and `palette.toml`: Kuwai Night,
  Aurora, Chrome Sunset, Crimson Noir, Deep Field, Earthlight, Garage, Matcha,
  Neon District, Pixel Dusk, Sakura Night, Violet Hour and Void. Wallpapers are
  downloaded, pinned and credited, never shipped in the repo.
- `kuwai look`: an atomic palette and wallpaper switch with WCAG contrast
  checks, user templates and hooks. `kuwai-look install` adds a theme from a
  repository after validating it.
- Wallpaper changes grow out of the island. Live wallpapers get a
  GPU-decodable copy, so the shell never decodes video in software.
- Inter, with its optical sizes, is the default face (SF Pro is used if you
  have it). Dates and times follow your locale.
- Accessibility: every surface is named for screen readers, and there are
  Increase contrast and Text size settings.
- `kuwai demo`: a 45-second tour of the island with pretend agents.
  `kuwai-wallcheck` tells you whether a picture makes a good wallpaper.

### Under the hood
- Design tokens for every size, duration and colour (`bin/kuwai-tokens
  --check`), layer and HyDE-isolation gates, and a comment ratchet.
- `kuwai-rehearse --gate` renders every island panel in every state in an
  isolated window, at standard and large text, before a promote.
- `kuwai-update` builds AUR packages with a storage report, bounded caches and
  cleanup. HDR follows the signal on the wire (`kuwai-hdr`).
