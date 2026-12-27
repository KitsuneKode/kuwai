# Your coding agents

The island shows what each agent is doing. When one needs permission, you can answer from any window.

To keep the list beside your work, press **Super+Shift+N**, then **Ctrl+Shift+O**, or run `kuwai agents --window`. The same key inside the window returns it to the notch. [Choose where it opens](settings.md#keep-settings-or-agents-open) in Settings. Sharing hides agent details and locking closes the window.

## Connect an agent

```sh
kuwai agents                  # your agents, and what each one tells the island
kuwai agents connect claude   # from now on it says: finished, needs you, failed
kuwai agents disconnect claude
```

Connecting adds a few lines to the agent's own settings and keeps a copy of the file as it was. It works from any terminal. Disconnecting takes out only those lines.

These can be connected: `claude`, `codex`, `cursor`, `gemini`, `copilot`, `opencode`, `grok`, `amp`, `antigravity`, `auggie`, `devin`, `droid`, `kimi`, `kiro`, `pi` and `qwen`.

For one that isn't in the list, such as `aider` or `goose`, start it with `kuwai agents run aider`. The island follows it until it ends.

## Get an agent you don't have

**Settings → Agents & Assistant** ends with **Agents you don't have**. Choose **Show**, then **Install…** next to the one you want. You see the command its maker gives, and nothing runs until you choose **Run**. It then runs in a terminal, where you can follow it.

```sh
kuwai agents install          # the ones you don't have, with each command
kuwai agents install aider    # shows the command, asks, and runs it
```

The addresses are written in kuwai and point to the agents' own makers. kuwai doesn't check what a maker's installer does. A few agents need Node.js first: `kuwai pkg install nodejs npm`.

## What works with what

| Where the agent runs | See it in the island | Allow or deny from the island |
| --- | --- | --- |
| Claude Code, Codex, Qwen Code, Kiro, Devin or OpenCode, connected, in any terminal | Yes | Yes, once you turn it on |
| Any other connected agent, in any terminal | Yes | No. The island takes you to it |
| Claude Code or Codex, in the kitty terminal | Yes | Also with [kirX](https://github.com/KitsuneKode/kirx) and its permission hook |
| Any agent in T3 Code | Yes | With a T3 Code token that may answer |

To turn it on for an agent:

```sh
kuwai agents connect claude --answer      # the island may answer this agent
kuwai agents connect claude --no-answer   # it only says what it's doing again
```

**Settings → Agents & Assistant** has the same switch. Sessions already open pick it up the next time they start. Codex also asks you to trust the change once: open Codex and enter `/hooks`.

From then on the agent asks on the island first. It asks in its own terminal instead when:

- its window has the keyboard, or you go there while it waits
- 45 seconds pass
- the screen is locked, or kuwai isn't running
- the question isn't about a command, a file or a web page
- it runs in tmux or on another computer, where kuwai can't tell which window is its own

OpenCode asks in both places at the same time. A **Deny** there also refuses the other questions open in that session.

The other agents can't be answered from outside, and `kuwai agents connect NAME --answer` says why. For example, Gemini CLI has no way to do it, and with GitHub Copilot a yes from outside would skip your own rules.

If you use kirX in kitty, it keeps answering there and you see one card. To set that up, install kirX by following [its README](https://github.com/KitsuneKode/kirx#readme), then run `kirx hooks --install --ask`. `kirx hooks --remove` takes it out again. kirX is a separate free project by the same author.

## Answer from the island

1. An agent asks. Its mark beside the island turns orange.
2. Click the mark, or press `Super+Ctrl+A` to go straight to the agent.
3. Read the command.
4. Choose **Deny** or **Allow**.

Commands that delete, force or need root say **Hold to allow**. Hold the button until it fills.

With the panel open, `Ctrl+Enter` allows and `Ctrl+Backspace` denies. Plain `Enter` never answers.

For an edit, the card names the file, not the change. A command too long to show in full can only be denied, or opened in its terminal.

If you don't answer within 45 seconds, the agent asks in its own terminal as usual. The same happens while the screen is locked.

## Let T3 Code answer too

T3 Code needs a token that is allowed to answer. The steps are under [Usage limits in the notch](island.md#usage-limits-in-the-notch).

## See how much you have left

Press `Super+Shift+N`, then `Alt+3` for **Usage**. The island warns you once when a limit is close, and shows when it resets.

## Try it without an agent

```sh
kuwai demo
```
