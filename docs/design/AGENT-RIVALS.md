# Agent workflows on 23 December 2026

This comparison uses the makers’ public descriptions. Only kuwai was exercised locally.

| Product | What the maker shows | What kuwai adopts | Remaining gap |
|---|---|---|---|
| [Rex](https://www.superlogical.com/rex/docs/what-is-rex) | A terminal server keeps sessions when clients disconnect and restores the layout on restart. | An agent desktop keeps running when its viewer closes. | No cross-machine reconnect or restored session history after reboot. |
| [Herdr](https://herdr.dev/) | One inbox groups agents by who needs attention, including machines reached over SSH. | One session per explicit thread, pane or hook identity. Show its project and branch. | No remote agent inbox or worker hierarchy. |
| [cmux](https://cmux.com/) | A notification ring identifies the pane that needs attention. Terminals and browser panes share a workspace. | A notice opens the matching pane, thread or unambiguous local window. | No browser beside the terminal or persistent ring on the affected window. |
| [Vibe Island](https://vibeisland.app/guides/approve-ai-agent-permissions-from-notch/) | The notch names the tool and session, with permission controls in place. | The request names the caller, action, scope and duration. One approval binds the private session and a separate confirmation binds a specific control change. | A reporting-only hook cannot relay an answer. |
| [T3OS](https://github.com/pingdotgg/t3os) | A spare computer for agents only: `sudo` without a password, and a private screen for each session. | A desktop ends with its agent, and the agent's shell can use it. | Every shell command on that screen by itself. See [computer use](COMPUTER-USE.md). |
| [Omarchy](https://omarchy.org/manual/development-tools/) | The desktop menu offers command-line agents and development tools. | Installed agents appear together in Software Update, grouped by installation. | Hook setup and adding new agents still use commands. |

For the capabilities each integration actually reports, see [agent states](../states/agents.md).
