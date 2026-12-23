# Your coding agents

The island shows what each agent is doing. When one needs permission, you can answer from any window.

## What works with what

| Where the agent runs | See it in the island | Allow or deny from the island |
| --- | --- | --- |
| Claude Code or Codex, in the kitty terminal | With [kirX](https://github.com/KitsuneKode/kirx) | With kirX and its permission hook |
| Any agent in T3 Code | Yes | With a T3 Code token that may answer |
| Other agents that kirX knows, in kitty | With kirX | No. The island takes you to the terminal |

kirX is a separate free project by the same author. kuwai works without it, but agents in a terminal won't appear.

## Connect Claude Code and Codex

Install kirX by following [its README](https://github.com/KitsuneKode/kirx#readme), then run:

```sh
kirx hooks --install --ask
```

It adds hooks to the agents' own settings and backs up the file first. `kirx hooks --remove` takes them out again.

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
