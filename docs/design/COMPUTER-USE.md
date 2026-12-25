# Computer use, layer by layer

Tried on 25 and 26 December 2026 on private desktops only, by a script that makes the calls an agent would. No model
ran. *Before* is commit `2a9acae0`. How to use the result is in [AGENT-DESKTOP.md](../AGENT-DESKTOP.md).

## The jobs, before and after

| Job | Before | After | Calls | Cards | Tokens | Seconds |
|---|---|---|---:|---:|---:|---:|
| Start the dev server, read its page | awkward: a picture, no text or console | text and the console error | 3 → 2 | 0 → 0 | 1,168 → 174 | 2.7 → 2.3 |
| Fill in and send a web form | awkward: Tab, keys and two pictures, no file | by name, with a file to upload | 3 → 1 | 0 → 1 | 2,256 → 140 | 1.7 → 4.0 |
| A GTK 4 app | works | works | 2 → 2 | 1 → 1 | 105 → 221 | 3.1 → 4.5 |
| A Qt 6 app | works | works | 2 → 2 | 1 → 1 | 101 → 103 | 1.0 → 1.2 |
| An Electron app | awkward: names failed, then two pictures | by name | 5 → 3 | 0 → 1 | 2,252 → 236 | 4.4 → 4.5 |
| Drag, right click, shortcut, scroll, typing, clipboard both ways | works | works | 10 → 10 | 0 → 0 | 1,537 → 1,634 | 5.6 → 4.4 |
| A command that passes and one that fails | awkward: the first takes the whole wait, the second reads as a broken desktop | output and exit code | 2 → 2 | 0 → 0 | 117 → 81 | 4.1 → 0.9 |
| The agent's own shell on the same screen | impossible | works | – → 0 | – → 0 | – → 0 | – → 0.3 |
| An agent killed half way, with a server running | stays until 20 minutes unused | gone after the grace, with the server | | | | – → 4.3, with a grace of 4 |
| Hand over a sign-in and take it back | impossible to ask | works | – → 3 | – → 1 | – → 103 | – → 0.6 |
| A clip and a picture for the person | impossible | an MP4 and a PNG | – → 4 | – → 0 | – → 119 | – → 1.1 |

Tokens are characters / 4, and 1,000 for a picture of 1280 × 800. One run each on a busy computer, so a second more or
less says nothing. GTK's tokens went up because an answer now has what the app printed. The web form takes longer
because it is checked against the card again before each step, and it costs a card that raw typing didn't.
The definitions of the tools and the guide are paid once: 1,512 → 1,940 tokens, 15 → 18 tools.

```sh
python tests/act/agent_jobs.py                    # about a minute, exit 1 if a job fails
python tests/act/agent_jobs.py --repo CHECKOUT    # the same jobs with an older version
python tests/act/agent_jobs.py --job form --show  # one job, and what the agent hears
```

Two agents at the same time were already apart, and still are.

**From three agents**, with a throwaway home, and no message to a model:

| | Takes the entry | Connects | Its own shell on the desktop |
|---|---|---|---|
| Claude Code | yes, one command | not tried: it wants the folder trusted by a person first | tried with a stand-in that starts its shell in the same way |
| Codex | yes, one command | not tried | no: its sandbox refuses the socket. `desktop_run` does the same |
| OpenCode 2.6.7 | yes, one command since now | yes, 18 tools | not tried |

## The layers

| Layer | What it does today | Gap that is left | Evidence |
|---|---|---|---|
| Screen | One private Hyprland for each agent, drawn on the graphics card, 640 × 480 to 1920 × 1200. Works behind the lock | No new size after the start, no second monitor, no scale | A page at 1600 × 1000 |
| Input | Click, drag, scroll, keys, text in any alphabet. A take-over cuts typing off within 30 ms | Touch and gestures | `agent_jobs.py --job input`, `private_desktop.py` |
| Structure | GTK, Qt, Electron and Chromium by name, several steps on one card | Canvas and games need pictures. An Electron from `node_modules` must be started with `--force-renderer-accessibility` | GTK and Qt 3 of 3 steps, Electron 2 of 2 |
| Browser | `desktop_web`: a page as text with its controls, dialogs, new tabs, frames and console errors. Forms, menus and uploads by name | No JavaScript from the agent, no network list. Each desktop starts signed out | Page 0.2 to 0.7 s, 7-step form in one call |
| Shell | `desktop_run` with output, exit code, news and stop. `kuwai desktop exec` from the agent's shell | A program started without either opens on the person's screen, as before | Exit code in 0.02 to 0.5 s |
| Files | One folder, if allowed. `tools` adds the person's own Node, Bun, Deno, Rust and Python, to read only | Installing packages needs write access to the folder | Node, Bun and Cargo answer, `~/.npmrc` isn't there |
| Clipboard | Its own. `wl-copy` and `wl-paste` through `desktop_run`. The person can share selected text | Nothing copies back to the person, on purpose | `--job input` |
| Sign-in | `desktop_hand` asks on the usual card. The agent sees nothing until it has the desktop back | A sign-in is gone with the desktop | `--job hand` |
| Watching | The island shows each desktop live and takes it over. Films and pictures for later | A film has no sound | `scenario agent-desktop`, `--job film` |
| Approvals | One card to start, one for each set of named steps. Password fields are named, never read | Every change asks, a harmless one too | [AGENT-BENCHMARK.md](AGENT-BENCHMARK.md) |
| Clean-up | Ends a minute after its agent, also after a kill, with every program on it | A desktop the person started ends when unused | `--job killed` |
| Limits | 2 CPUs, 2 GB, 1024 programs, three desktops. A hungry program is ended, the desktop stays, the agent is told | Nobody checks the computer's free memory before a third desktop | A hog ended in 0.35 s. Before, it froze the desktop for 21 s |

## What was built, in this order

1. **How a command ended.** Every other job starts with one, and it was the most common wrong answer.
2. **The memory limit.** It existed, but slowed the whole desktop down until nothing answered. Now only the hungry
   program ends. The memory shown is real too: 245 MB where it said 95.
3. **The browser as text**, over the DevTools protocol. The accessibility tree of the whole desktop took 7 s for the
   form and left out paragraphs, tables and errors. DevTools gave 81 nodes in 4 ms. It speaks through a pipe,
   so the browser opens no port.
4. **Electron and Chromium by name**, by starting the accessibility service before them.
5. **An end with the connection**, after a minute, so that a restarted agent can go on.
6. **The agent's shell on the same screen**, and the person's own tools. A desktop finds its agent by asking the kernel
   who is calling. No key is given to the model and no setting is changed.
7. **Asking for a sign-in, films and saved pictures.**
8. **OpenCode with one command.** The entry kuwai printed for it was in a form that version 2 no longer reads.

## Next to T3OS

[T3OS](https://github.com/pingdotgg/t3os) (MIT, alpha 0.0.4, read on 25 December, not run) turns a spare computer into one for agents. Ideas
were taken, no code.

| | T3OS | kuwai |
|---|---|---|
| Where the border is | around the computer. `sudo` asks nothing | around each desktop, next to the person's own work |
| A screen for each agent, gone with it | yes | yes, since now |
| The agent's shell | every command gets the screen, through a hook in the agent's settings | commands with `kuwai desktop exec --` in front, no settings changed |
| How it sees | pictures, with the accessibility library there for an agent that writes its own script | text first, pictures last |
| Approvals | none, by design | start, and each set of changes |
| Servers left behind | "stop too early or never stop" | end with the desktop, and have a name to hear from or stop |
| A browser that stays signed in | not solved | not solved |

Its lessons, checked here:

- **One lost quote froze a shared screen.** A shell here has no private screen unless a command asks for one.
- **`BASH_ENV` is skipped by some agents.** We never used it.
- **Hard links fail across mounts.** Tried: from the shared folder to the desktop's home they fail, inside the folder they
  work. A package cache in that home is copied from, not linked.
- **`/tmp` in memory fills up.** Here it holds 512 MB, the home 768 MB, and both count towards the 2 GB. Large output belongs
  in the project folder.

## Needs the owner

Each of these widens what an agent may do, changes an agent's settings, or is a matter of taste.

1. **Every shell command on the private screen**, without `kuwai desktop exec --`. Needs a hook in each agent's settings.
2. **A browser that stays signed in** between desktops. Saves the same sign-in each day, and leaves it with an agent.
3. **Only the project's own server instead of the whole network.** Today it is all or nothing, and "all" includes other
   servers on this computer. A list of ports on the card would be safer, and is one more thing to read.
4. **JavaScript in a page.** Useful for tests. A card can't show what a script will do.
5. **Asking only about risky buttons.** Left out in [AGENT-BENCHMARK.md](AGENT-BENCHMARK.md) for the reason there.
6. **More than 2 GB**, or fewer desktops when the computer is short of memory.
7. **A folder the agent can change without changing yours**, as a layer that is thrown away. Editors that save by
   replacing a file would leave it with an old copy.

Not decided by anyone, only not built: a new size or a second monitor on a running desktop, sound in films, a check of
the tools in `kuwai doctor`, and a guide file in the project. The guide that agents get on connecting is 570 characters.
