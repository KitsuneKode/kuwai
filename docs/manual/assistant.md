# Assistant (opt-in)

The assistant is a window for quick questions. Open it with **`Super+Ctrl+Shift+A`** or `kuwai assistant [here|open]`. It answers through something you already have:

| Who answers | What you need | Where your words go |
|-------------|---------------|---------------------|
| A model on this computer | [Ollama](https://ollama.com) and a model | They stay here |
| ChatGPT | [Codex](https://developers.openai.com/codex), signed in with your ChatGPT account | OpenAI |
| OpenCode | [OpenCode](https://opencode.ai). It has free models, and uses any account you added to it | The service that runs the model you choose |

kuwai has no account of its own for this, and never sees your password or sign-in.

## Opt-in (off by default)

Turn it on in **`Settings → Assistant`**. Until then, pressing `Super+Ctrl+Shift+A` opens that page and nothing is contacted.

## Choose who answers

Press `Ctrl+K`, or the name beside the message box. The list shows only what works on this computer. If you're signed out of ChatGPT, it offers to open Codex's own sign-in in a terminal.

- The line under the chat's name always says who answers.
- The list says where your messages go, and how much of your ChatGPT plan is left.
- If a chat began on this computer, kuwai asks before it goes to an online service. You can start a new chat there.
- To hide an agent here, turn it off in **`Settings → Agents & Assistant`**.

Free OpenCode models may use what you write to improve them. [OpenCode's list](https://opencode.ai/docs/zen) says which ones do.

## What it does

- **Chat** answers questions. It can search the web.
- **Agent** can also do things. It asks before every command and every change to a file (`Ctrl+Enter` to allow, `Esc` to decline).
  - A model on this computer can work with your window, files, apps and the web, after you say yes.
  - ChatGPT and OpenCode work in an empty folder that belongs to the chat. OpenCode can change files there and can't run commands.
- An online agent can't look at your computer. Attach what it should see: a file, a picture, the window or what you selected.
- Pictures from `Ctrl+V` go to a model that can see them. On this computer, a second model describes them when yours can't.
- Chats stay on this computer. You can carry on after a restart.

## When it can't answer

| It says | What to do |
|---------|------------|
| You're signed out of ChatGPT | Press **Sign in** |
| Your ChatGPT plan is used up | Wait until the time it shows, or choose another model |
| ChatGPT can't be reached | Check your connection, then try again |
| Codex needs an update | Update it the way you installed it |

## Privacy and safety boundaries

- ChatGPT and OpenCode run in a closed box. They see the system read-only and an empty home folder, and none of your files, passwords or the settings of your coding agents.
- An allowed command from ChatGPT runs without a network and can't read your sign-in.
- The agent needs the internet to work. That also lets the agent's own program reach your home network.
- OpenCode's web search sends the search words to its search service without asking first.
- Secret-shaped text is redacted from clipboard/selection reads and sandbox logs (`bin/kuwai_redact.py`).
- File reads and searches follow the same secret-exclusion policy (`tests/agent/test_file_policy.py`), and sandboxed files are opened without following symlinks (`tests/agent/test_sandbox_boundary.py`).
- Chat mode does not read the clipboard or run system audits automatically, and terminal last-command context is off unless enabled.
- Streaming Markdown strips inline remote image fetches (`Turn.liveMarkdown`), and opened links are restricted to web and mail schemes (`Links.safeLink`).

## Crash diagnosis

When `coredumpctl` records a new user coredump, kuwai says which app closed and offers **Reopen** first. When only a part of an app crashed and its window is still there, it says so instead. **Find out why** opens the assistant with a local crash summary ready for you to review and send (requires Assistant opt-in).

## Keys inside the assistant

`Enter` send · `Shift+Enter` newline · `Ctrl+K` switch model · `/` commands · `Ctrl+V` paste image · `Ctrl+N` new chat · `Ctrl+O` apps · `Ctrl+B` sidebar · `Ctrl+Enter` approve pending action · `Esc` decline, stop generation, then close.
