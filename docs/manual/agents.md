# Your coding agents

The island shows what each agent is doing. When one needs permission, you can answer from any window.

## Connect an agent

```sh
kuwai agents                  # your agents, and what each one tells the island
kuwai agents connect claude   # from now on it says: finished, needs you, failed
kuwai agents disconnect claude
```

Connecting adds a few lines to the agent's own settings and keeps a copy of the file as it was. It works from any terminal. Disconnecting takes out only those lines.

These can be connected: `claude`, `codex`, `cursor`, `gemini`, `copilot`, `opencode`, `grok`, `amp`, `antigravity`, `auggie`, `devin`, `droid`, `kimi`, `kiro`, `pi` and `qwen`.

For one that isn't in the list, such as `aider` or `goose`, start it with `kuwai agents run aider`. The island follows it until it ends.

## What works with what

| Where the agent runs | See it in the island | Allow or deny from the island |
| --- | --- | --- |
| Any connected agent, in any terminal | Yes | No. The island takes you to it |
| Claude Code or Codex, in the kitty terminal | Yes | With [kirX](https://github.com/KitsuneKode/kirx) and its permission hook |
| Any agent in T3 Code | Yes | With a T3 Code token that may answer |

To answer from the island in kitty, install kirX by following [its README](https://github.com/KitsuneKode/kirx#readme), then run `kirx hooks --install --ask`. `kirx hooks --remove` takes it out again. kirX is a separate free project by the same author.

## Answer from the island

1. An agent asks. Its mark beside the island turns orange.
2. Click the mark, or press `Super+Ctrl+A` to go straight to the agent.
3. Read the command.
4. Choose **Deny** or **Allow**.

Commands that delete, force or need root say **Hold to allow**. Hold the button until it fills.

With the panel open, `Ctrl+Enter` allows and `Ctrl+Backspace` denies. Plain `Enter` never answers.

If you don't answer within 45 seconds, the agent asks in its own terminal as usual. The same happens while the screen is locked, or when a command is too long to show in full.

## Let T3 Code answer too

T3 Code needs a token that is allowed to answer. The steps are under [Usage limits in the notch](island.md#usage-limits-in-the-notch).

## See how much you have left

Press `Super+Shift+N`, then `Alt+3` for **Usage**. The island warns you once when a limit is close, and shows when it resets.

## Try it without an agent

```sh
kuwai demo
```
