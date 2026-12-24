# The Assistant Answers Through the Agents You Already Have

Status: Accepted

Date: 2026-12-24

## Context

The assistant only spoke to Ollama. People who pay for ChatGPT, or use
OpenCode, already have a better model signed in on the same computer. Growing
our own agent, or our own sign-in, would be more code and more risk than
speaking to theirs.

## Decision

One small client, `lib/kuwai_chat_agents.py` (`bin/kuwai-chat`), speaks
JSON-RPC, one message a line over stdin and stdout. It has two dialects:

- **ChatGPT through `codex app-server`.** OpenAI documents it as the interface
  for putting Codex inside another product, with sign-in, history, approvals
  and streamed events ([docs](https://developers.openai.com/codex/app-server.md)).
- **OpenCode through ACP** (`opencode acp`). ACP is an open protocol
  ([overview](https://agentclientprotocol.com/protocol/v1/overview.md)) that
  Gemini, Copilot, Cursor, Kimi and others also speak
  ([agents](https://agentclientprotocol.com/get-started/agents.md)). Each could
  be added as one more entry, once somebody has proved it in the jail.

Both turn into the events the window already draws (`docs/CHAT.md`). Ollama
stays as it was: the choice that works offline and sends nothing out.

What we looked at:

| Way in | Our code | Sign-in | Steps ask first | Stop, continue | Left running |
|--------|----------|---------|-----------------|----------------|--------------|
| `codex app-server` | one dialect | in Codex | yes, each one | yes, history can be handed over | nothing |
| ACP, native (`opencode acp`) | one dialect | in the agent | yes, each one | yes | nothing |
| ACP for Codex through `codex-acp` | same dialect | in Codex | yes | yes | Node and a 2.5 MB package to install; it wraps `app-server`, and the plan's limits get lost |
| `opencode serve` | an HTTP client and a password | in OpenCode | yes | yes | a server on a port |
| Pi's RPC mode | a third dialect for one agent | in Pi | no built-in approval | yes | nothing |

**kuwai never reads, stores or passes on a token.** The agent's own program
opens its own folder. Signing in opens the vendor's own command in a terminal.

**The jail.** The agent runs in bubblewrap: the system read-only, an empty
home, its own data folder, and one work folder. A clean environment, and
nothing of the person's agent settings: config, hooks, rules, skills, plugins,
memories and MCP servers are covered over. It dies with kuwai, leaves after
five quiet minutes, and one minute after the window closes.

**What it may do.** A chat has no shell and no files; web search is on, and
OpenCode asks before it opens a page. In Agent mode every command and every
file change waits for a yes in the approval card, and silence is a no. kuwai
only ever answers "this once". Codex runs an approved command in a second
sandbox: no network, no sign-in, writes in the chat's folder only. OpenCode
has no sandbox of its own, so it gets files and no shell.

**The chat is kuwai's.** History is kept here as before and handed to the agent
when a chat is opened again, so nothing depends on the vendor's session files.
Codex threads are never written to disk; OpenCode's session is deleted at the
end.

## Alternatives Considered

**Claude** is not offered. Anthropic says third-party developers may not route
requests through a person's Free, Pro, Max or Ultra plan
([terms](https://code.claude.com/docs/en/legal-and-compliance.md)). Whether
starting the person's own, unchanged Claude Code counts is not clear from that
page. That is a question for the owner, not for code.

**A private data folder for OpenCode** made it copy its saved sign-ins into the
new folder. It uses its own folder instead.

**Resuming the vendor's own session** would tie a chat to one agent and one
machine's files. Handing the text over works for all of them.

## Consequences

- Words sent to an online agent leave the computer. The window says who answers
  and where the words go, and asks before a chat that began elsewhere moves.
- Free OpenCode models may learn from what is sent
  ([list](https://opencode.ai/docs/zen.md)). The picker says so.
- OpenCode's web search sends the search words to its search service without
  asking.
- The agent itself needs the network, so it can also reach the local network.
- The agent can read its own sign-in, as it must. An approved command cannot.
- A Codex sign-in kept in the system keyring is not visible in the jail; it
  shows as signed out.
- A new version of either program can change its protocol. The person then reads
  that it needs an update, and the local model still works.
