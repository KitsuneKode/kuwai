# What kuwai protects

The desktop runs with its owner's permissions. Use a separate account or isolated
desktop for untrusted work. See the [fault report](FAULTS.md) for verification limits.

| Threat | What stops it | Evidence under `tests/` | What remains |
| --- | --- | --- | --- |
| Web page or notification | Plain labels, escaped rich text, web and mail link checks, fixed command arguments and bounded notification history | `security/test_{links,text_format}.py`, `shell/{links,notif-markup,notif-tidy}.test.mjs` | Sender identity and destination safety remain unverified. |
| File, theme or wallpaper | Copied programs open their containing folder. Native theme import rejects scripts and links. Shipped default wallpaper checks include the digest. | `test_kuwai_look.py`, `test_kuwai_wallcheck.py`, `security/test_links.py` | Third-party decoders and manually installed configs remain trusted. Treat Lua as code. |
| Repository opened by an agent | Shared file and search exclusions, bounded log reads and checks on linked job files. MCP fixes the principal at startup. | `agent/test_{file_policy,sandbox_boundary}.py`, `act/test_mcp.py` | Malicious instructions can mislead an agent with tools outside the jail. |
| Something that wants an agent's question answered for you | Answers travel from the button to the waiting agent through the shell's own pipe, never through the socket where questions arrive. Each question has a random number and counts once, for the exact words shown, while the process that asked is alive. Anything else ends in no decision. | `agent/test_agent_answers.py`, `shell/agent-answers.test.mjs` | A program running as you can already press buttons, edit an agent's settings or run the command itself. |
| An online agent answering in the assistant | It runs in a bubblewrap jail: empty home, system read-only, clean environment, the person's agent settings covered over. Every command and change waits for a yes that counts once. ChatGPT's commands get no network and no sign-in; OpenCode gets no shell. Answers are plain text or cleaned Markdown. | `agent/test_chat_agents.py`, `shell/assistant-agents.test.mjs`, `security/test_links.py` | What you write goes to that service. The agent's own program can read its sign-in and reach the local network. OpenCode's web search doesn't ask. |
| Compromised agent as the owner | Managed requests require valid grants, privacy checks, a single-use plan and approval for UI writes. | `act/test_{safety,agent_ui_e2e}.py`, `shell/act-confirm.test.mjs`, `security/test_assistant_ipc.py` | Same-account code can assert a CLI identity, grant leases, edit state or imitate a prompt. |
| Person at a locked laptop | Compositor lock, PAM, fallback locker, display checks, message privacy, wake key handling and power confirmation | `test_lock_recovery.py`, `test_sleepguard.py`, `security/test_lock_privacy.py`, `shell/{stability,lock-power}.test.mjs` | Power interruption remains possible. Verify hotplug, crash frames and key routing physically. |
| Viewer of a shared screen | Capture exclusions that are on before any capture starts, previews withheld while sharing is unknown, meeting text hidden, password-manager hints skipped by clipboard history, capture guard while locked | `hypr/test_privacy.lua`, `shell/share-fail-closed.test.mjs`, `test_kuwai_{clipstore,shot}.py` | Unmarked copies and shared files remain sensitive. Chat in a browser, recorders that read the graphics card and plugged-in screens show everything. Fallback captures inherit the session file mask. |
| Update channel or changed install files | Signed tag, name and tree checks, recorded pins and fast-forward checks. Root checks its own copy and release floor. Four packaged polkit actions require administrator authentication. | `release/test_{provenance,root_copy}.py`, `security/test_root_boundary.py`, `root/test_update_root.py`, `recovery/test_release_refs.py` | Trust depends on bootstrap, extra keys and signer security. Explicit refs bypass signatures. Mirrors can withhold updates. |
| A program that uses the battery limit to reach root | Root gets one fixed script and the word on or off. The script finds the batteries itself and writes only fixed values. The part for every start is root's own copy and reads nothing from your account. | `test_kuwai_battery_limit.py`, `system/test_tune_install.py` | The script is part of kuwai in your account. A program running as you could change it, or ask for your password with a prompt of its own. |
| Another computer you reach over SSH | Host key checks stay with SSH; a new or changed key is only ever accepted by you in the terminal. Computer names are checked, remote commands are fixed, forwarding is off for kuwai's own calls. Command names from there are cleaned, cut to 40 characters and shown as plain text. Files go one way and never overwrite. | `session/test_computers{,_ssh}.py`, `shell/computers.test.mjs` | The shared connection lets any program in your account use that computer without signing in while it is open. A hostile computer can invent command names and bells. |
| Stolen laptop | Lock, private state files, secret redaction and optional keyring | `security/test_{auth_socket,secrets_kept,secret_redaction}.py` | Verify disk and swap encryption, signed boot, recovery keys and backups separately. |

## Answering an agent from the island

Off until you turn it on for one agent. Then that agent's own permission hook asks
kuwai first.

- **What could go wrong.** A yes you didn't give, a yes for other words than you read,
  or a yes that outlives the moment.
- **The way in.** One socket in the session's private runtime folder: folder 0700,
  socket 0600, links refused, the other side's user checked by the kernel on both
  ends. A message has a fixed form and at most 64 KB. At most 16 questions are open.
- **The way back.** The socket can only ask. An answer comes from the button through
  the shell's pipe. It must name the question's one-time number and the exact words
  on the card, and the hook checks both again before it tells the agent.
- **When it ends.** The hook, the agent, the shell or the lock ending closes the
  connection, and that is no decision. So is 45 seconds, an error, a message that isn't
  understood in full, a window that can't be found, and going to the agent's window.
  The agent then asks for itself.
- **What is shown.** Only tools and fields the agent's maker documents are put in
  words. An edit names the real file behind a link, not its new content. Hidden
  characters and line breaks are visible, dangerous commands need a hold, and words
  that don't fit can only be denied. They are drawn as plain text and never run.
- **What kuwai never does.** Allow for good, change what the agent asked for, or
  allow after a time limit or a failure.
- **What remains.** Every program that runs as you is trusted here. It could send a
  made-up question, but the answer goes back only to the program that sent it. It
  could also take the socket's place and say yes to an agent, just as it could edit
  that agent's settings or run the command.

## Who can call the shell

Treat every process that can access the session's Quickshell IPC socket as a local
caller. It can open panels and installed apps, change notification state, control
meetings and read some state. The lock target has no unlock method. The UI target
offers reads. The approval target accepts submit, poll and execute, with a one-use
approval made inside the shell. Stable exposes only compile on the test target.
Dev has broader test controls. The separate auth socket checks peer credentials
and private directory and socket modes. These controls cannot identify a human
among processes running under the same account. See [security reporting](../SECURITY.md).
