# Chat: the assistant's window

The assistant (`Super+Ctrl+Shift+A`) answers through a model on this computer, or
through an agent the person already has. Why it is built this way, and what the
jail keeps out: [ADR-017](decisions/ADR-017-assistant-on-the-agents-you-have.md).

| Who answers | Started by | Where the words go |
|-------------|-----------|--------------------|
| A local model | `kuwai-ollama agent <request.json>` (`bin/kuwai_agent.py`) | nowhere, except a web search the person allows |
| ChatGPT | `kuwai-chat run codex CHAT chat\|agent` (`codex app-server`) | OpenAI |
| OpenCode | `kuwai-chat run opencode CHAT chat\|agent` (`opencode acp`) | the service that runs the chosen model |

`kuwai-chat list` says which of them this computer has: `ready`, `signed-out`,
`old` or `missing`. Agents switched off in Settings (`Config.agents`) are left out,
the same switch the Agents panel uses.

## Events

Both helpers print one JSON event per line, each with `ts`, in the words T3 Code
uses for its providers:

- `turn.started {model}`
- `item.started {id, itemType, title, input}`
- `item.delta {id, text}`
- `item.completed {id, status, output}`
- `request.opened {id, itemId, kind, summary, detail}`, where `kind` is `command`,
  `write`, `page` or one of the local agent's own
- `request.resolved {id, decision}`
- `turn.completed {status, error, reason, resetsAt, stats}`

`shell/services/ai/turn.mjs` folds them into the parts of a message.

`kuwai-chat run` stays for the whole chat and adds three:

- `agent.ready {agent, models, model}` when it can take a question
- `agent.limits {limits: [{used, resetsAt}]}` whenever ChatGPT says how much of the
  plan is used
- `agent.failed {agent, reason, error, resetsAt}` when it has to stop

`reason` is one word: `signed-out`, `limit`, `offline`, `busy`, `missing`, `old`,
`gone` (the model), `too-long`, `picture`, `stopped` or `failed`. `trouble()` in
`shell/services/ai/agents.mjs` turns it into the sentence the person reads and the
one thing to do next.

On stdin it takes `turn.start {messages, summary, model}`, `turn.steer {text}`,
`turn.stop` and `request.resolve {id, decision}`. When stdin closes, it stops the agent's whole
process group and leaves.

## A chat

- kuwai keeps the history, in the same store for every model. An agent that starts
  in the middle of a chat gets the earlier messages with the next one.
- Each chat remembers who answers it, also after a restart.
- Before a chat that began on this computer goes to an online agent, or to another
  service, the window asks: send it along, or start a new one.
- One agent runs at a time. It leaves a minute after the window closes, or after
  five quiet minutes.

## Adding an agent

An agent that speaks ACP needs a class beside `OpenCode` in
`lib/kuwai_chat_agents.py` (its folders, what to cover, its flags) and an entry in
`AGENTS` in `agents.mjs`. First prove these in the jail, with a pretend model:

1. A chat has no shell and no files.
2. In Agent mode every command and change asks first, and a no is a no.
3. Nothing of the person's own setup is loaded: settings, hooks, skills, MCP servers.
4. A command can't read the sign-in or reach the network.
5. Nothing is left running, and no session is left behind.

An agent with no sandbox of its own gets no shell.

## Tests

`tests/agent/test_chat_agents.py` talks to a stand-in for both agents
(`tests/agent/fake_vendor.py`), without a network or a sign-in.
`tests/agent` also covers the local agent, against a pretend Ollama.
`tests/shell/assistant-agents.test.mjs` covers the picker's rows and the error
sentences, `bun test shell/services/ai` the rest. Every state of the window has an
`assistant/` scene in `tests/ui/scenes.json`.
