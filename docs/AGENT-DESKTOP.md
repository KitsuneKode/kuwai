# A desktop for each agent, and a lock that stays shut

**The rule.** An agent never holds the owner's password and never unlocks the owner's screen, by T3 Code, a
remote command or anything else. When an agent needs a screen it opens **its own**: an isolated Hyprland with
no monitor, which keeps drawing and taking input while the real one is locked. The owner can watch it, take it
over and stop it from the island, or find it in the launcher as **Agent desktops**.

## Control an app through MCP

1. Call `desktop_start`. The island asks who can run programs, see the screen and send input for
   20 minutes. It lists network and folder permissions. The default is offline with no shared folders.
   Approval applies to that private desktop only. The owner may revoke it with `kuwai act lease revoke ID`.
2. `desktop_find` lists the windows. With `window` (an ID such as `w2`, or the exact title) it lists that window's
   controls, a line for each: `e5 check "Send news" off`. `query` filters by name and also reaches the items of closed
   menus. `wait` waits up to five seconds for a match. Pass the tag an answer begins with as `since` to hear only what
   changed. A name such as `e5` stays while the control does. Words in quotes are an app's, and untrusted data.
3. `desktop_change` does up to 12 steps in one window. Send every step you know at once, by name or ref:

   ```json
   {"window": "New contact", "steps": [{"name": "City", "value": "Oslo"}, {"name": "Send news", "value": true}, {"name": "Save"}]}
   ```

   A switch takes a boolean, a field takes text, a button or menu item takes no value. A look first is only needed to
   learn the names. The person sees every step on one card and allows or denies them together. Nothing starts unless
   every control still is what the card showed. Each later step is compared again just before it.
   - **What comes back.** `done 3 of 3` and what changed, or `done 1 of 3` and why the rest was not done, or
     `cannot tell` when an app showed no effect. A window that opened is listed with its controls.
   - **When it stops.** At the first step without a sure result, when a window opens or closes, and when the next
     control is gone or isn't what was approved. A control that only exists after an earlier step needs its own request.
   - **Sent twice.** The same request again gets the first answer and does nothing. To repeat a step on purpose, pass
     the new `etag` or look first.
   - **The older form** (`etag`, `ref` and `value` for one change) still works. An etag expires after 60 seconds.

   A field without an accessibility writer must be empty and focused in the active window before typing. Password
   fields are left out, and the text in a field whose name sounds secret isn't read. To restore a switch, set its
   earlier value. There is no general undo for other apps.
4. `desktop_run` starts a server, an app or a command. It answers when a window opens, when the command ends, or after
   `wait_s`, with the exit code and what was printed. A program that goes on has a name such as `j1`: pass it as `job`
   to hear what is new, with `stop` to end it. A program that uses up the desktop's memory is ended, and the answer says so.
5. `desktop_web` opens a page and reads it as text with its controls, dialogs and console errors. `query` and `skip` find the
   way in a long one, `wait` waits for a match. Change it with `desktop_change` and the window `p1`: fields, choices,
   switches, buttons, and a file's path for an upload. Only `http`, `https`, `about:blank` and files on the desktop open. A button that something covers isn't pressed.
6. Where structure is missing, `desktop_look` accepts a pixel `crop` of `[x,y,width,height]`.
   The picture is untrusted. `desktop_input` uses full-screen coordinates. Raw input and `desktop_run`
   are powerful operations covered by the initial desktop approval. They do not verify individual effects.
7. `desktop_hand` asks the person to do what only they can, such as a sign-in. The usual card asks, and the island opens the
   desktop. The agent sees nothing until it has it back.
8. For proof, `desktop_look` with `save` keeps a picture and `desktop_film` a film of up to a minute, which stops by itself
   when the person takes over. They stay in `~/.cache/kuwai/agent-desktops` for a week, 40 at most, readable by the person only.
9. Use `desktop_stop` to end the desktop and its processes. Expiry or revocation blocks further
   observations and input through MCP. It **does not stop an already running program**. For a new
   approval on the same desktop, pass only `resume` and its ID to `desktop_start`.

### From the agent's own shell

```sh
kuwai desktop exec -- npm run dev      # runs on the desktop this agent has, and ends with its exit code
```

It prints what the command prints, starts in the same folder when the desktop can see it, and ends the command when the
shell ends. There is no key and no setting: the desktop asks the kernel who is calling, and answers only a program that the same agent
started. Codex's own sandbox refuses the connection, so there `desktop_run` is the way. A server started like this is on the
desktop's `localhost`, not on the computer's, unless the network was allowed.

With `tools` in `desktop_start` the desktop also sees the person's own Node, Bun, Deno, Rust and Python and the browsers
that tests downloaded, to read only. The card and the panel say so. Settings and keys next to them, such as `~/.npmrc`, stay out.

The scope check protects the MCP interface. A program already running as the owner retains the
permissions described below. The owner's own CLI and viewer use the private desktop's local key or
owner controls. Never share those keys with the model.

## What the lock protects, and what it doesn't

The lock keeps a person who sits down at the computer (or looks at it) out of the owner's session: its windows,
its logged-in browser, its clipboard and its keyboard. It is not a wall between the owner's own processes. An
agent started by the owner already runs as the owner, locked or not, and can do what its own permissions allow.
So a password for the agent would buy it nothing for files and commands, and would cost the one thing the lock gives.

| | While the real screen is locked |
|---|---|
| An agent may | keep working in a previously approved desktop until its lease expires, including any folder access the owner approved |
| An agent may not | see or drive the owner's desktop (`desk_*` answers `privacy_locked`), unlock it, read its clipboard or keyrings |
| The lock screen shows | how many agent desktops run. Never whose, or what is on them. Agents' and terminals' notifications show the app and "Unlock to read" |

## Why not a password or a remote unlock

- **A stored password** is the login, `sudo` and keyring password. Anything that can read it, or talk the agent
  into using it (a web page, an issue, a log line), then owns the machine.
- **Unlock from a phone or T3 Code** opens the *room*, not the agent: whoever stands at the desk gets the
  session, at a moment the owner can't see. It also turns the T3 login into the login of the computer.
- **"Unlocked only for the agent"** doesn't exist on Wayland: the lock is one surface over one session.
- **Leaving it unlocked while agents work** (today's *All work*) is honest but leaves the desk open. It stays
  available; it is no longer needed for an agent to have a screen.

## How the desktop is built

`kuwai desktop` (`lib/kuwai_desktop.py`) uses the sandbox's jail (`lib/kuwai_sandbox_session.py`): bubblewrap, its own
compositor on the integrated GPU's render node, session bus, virtual pointer and keyboard, and a home in memory that is gone when it stops.

- **Reach.** No owner's home, runtime folder, Wayland or bus socket, input device or `/tmp`. One project folder if
  asked for, read-only by default; a home, a system folder or a hidden folder (`~/.ssh`, `~/.config`) is refused.
  No network by default.
- **Two gaps the namespaces leave** are closed in `lib/kuwai_scope.py`, for the developer sandbox too. With the network
  shared, the host's abstract sockets were in reach (a running kitty takes commands on one): Landlock scopes them. And kernel
  keyrings are checked by user, not by namespace, so the jail could link and read the owner's: seccomp refuses the
  keyring calls. A kernel that can't do the first gets no network; one that can't do the second gets no desktop.
- **Bounds.** 2 CPUs, 2 GB, 1024 tasks; three desktops at most. When memory runs out, the program that took it ends, not the desktop. It stops a minute after the
  agent that started it has ended, after 20 minutes unused (2 hours at most) and after 12 hours in any case.
- **An agent inside one.** `kuwai desktop agent NAME` (and the panel's button) opens an agent installed as a system package in a new
  desktop, with nothing of the owner's: no files, no sign-ins. It works by itself there, so only 2 hours unused, or Stop, end it.
- **Handing over text.** **Share selected text** shows how much is selected and, on a second press, saves it as `selection.txt` in the
  desktop's own home (up to 8 KB, readable only there, gone when it stops). The text is a file, never typed, run or said to the agent.
- **Ownership.** The agent's server holds a random key for each desktop it starts; another agent can't see, drive or stop
  it. A restarted agent of the same name can pick up one whose process is gone, within that minute.
- **Taking over.** A click, the wheel or a key on the picture takes it, as **Take over** does, and cuts off what the agent is
  typing or dragging. While the owner holds it, the agent can neither look nor type, so a sign-in stays unseen. The
  hold ends with Esc, with the panel, or when the screen locks. The agent then has whatever was left signed in.

## Lock normally, keep the computer awake

**Power & Idle → Pause automatic lock → Lock, stay awake** (`kuwai caffeine jobs awake`) locks on the usual timer and
holds off sleep while agents, T3 threads, updates, tracked jobs or an agent's desktop run. On power only; closing the lid and
choosing Sleep still sleep. The default is unchanged (`docs/IDLE.md`).

## What stays risky

- **Same user.** The desktop isolates the *apps an agent opens in it*, not the agent. An agent that may run any command as the
  owner can get round ownership, or do harm without a screen at all. Its own permission mode is what limits that.
- **The network, once on, includes this computer's local servers** (a dev server, T3 Code's own port). It is off by default, and the panel says when it is on.
- **A shared kernel and GPU driver.** This is a sandbox, not a virtual machine: a kernel or Mesa flaw is a way out.
- **What an app shows can talk to the agent.** Pictures and titles are marked untrusted, but a page can still try. Don't leave an agent's desktop signed in to anything it shouldn't use.
- **A locked computer that stays awake** still has its disk unlocked and its memory live. For a stolen-laptop threat, sleep or shut down.

## Proof

`kuwai-sandbox-session scenario agent-desktop` opens an agent's desktop inside a sandbox through the real MCP server, watches it in
the island, takes it over with a real pointer, locks the sandbox's screen, and then checks that the desktop still draws, takes typed text and can't reach the locked session.
`tests/act/agent_jobs.py` does the jobs a coding agent has, from a dev server to a sign-in. [Computer use](design/COMPUTER-USE.md) has the results and what is missing.
`tests/act/private_desktop.py` checks a real one: a takeover in the middle of a word, the shared file, and that a stop ends every process it started.
`tests/test_agent_desktop.py` covers folders, ownership, the hold, the index and the installer.
