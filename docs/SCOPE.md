# Scope

kuwai is a Hyprland session (`hypr/`) and a Quickshell shell (`shell/`) made
to be used as one desktop. It already does a great deal. The quickest way to
make it worse is to keep growing it in every direction, so this file records
what kuwai takes on, what it keeps but no longer grows, and what it declines.
A request then gets the same answer whoever asks.

The shape of this file follows Noctalia's `SCOPE.md`. The lines themselves are
kuwai's.

## In scope

The core is what a person meets every day, and what an agent is allowed to
drive.

- **The island** and its panels: the bar at rest, hover, the split, the notch,
  capsules and moments.
- **Notifications**: toasts, the centre, the adapters that read what a sender
  meant, and Do Not Disturb.
- **Lock and login**: the lock screen, its password and fingerprint paths, the
  password prompt (`shell-auth/`) and the greeter (`greeter/`).
- **Idle**: dimming, the screensaver, locking, screens off and sleep, with
  everything that holds them back ([IDLE.md](IDLE.md)).
- **The launcher** and search, with search providers and capsules as the two
  ways to extend it without a fork ([EXTENDING.md](EXTENDING.md)).
- **Controls**: sound, brightness, network, Bluetooth, power, displays,
  wallpaper, and the Settings panel that exposes them.
- **Themes**: the design system ([DESIGN.md](DESIGN.md), `shell/config/Theme.qml`),
  looks, wallpapers and the colours taken from them.
- **Contracts** (`contracts/`): `actions.v1`, `desk.v1`, `plan.v1`,
  `result.v1`, `session.v1`, `palette.v1`, `agent-cost.v1`. Other programs
  depend on these, so
  a change to one is additive or gets a new version.
- **`kuwai act`**: typed, checked desktop actions for voice, Kuu and outside
  agents ([ACT.md](ACT.md)).
- The Hyprland configuration those surfaces need: keys, gestures, window
  rules, GPU and monitor handling.
- Bugs, crashes, regressions, cost at rest, accessibility, text size and
  translation in any of the above. These are always in scope.
- The installer, updater, signed releases, tests, rehearsal scenes and
  documentation for all of it.

## Frozen: the optional long tail

These work today and stay. They are frozen: each keeps working, and none of
them grows.

| Feature | Where it lives | Why it is frozen |
|---|---|---|
| **Shazam** (name the song that is playing) | `bin/kuwai-shazam`, `shell/services/Activities.qml` | Depends on an outside service kuwai does not control |
| **Koi Pond** (a live wallpaper) | `lib/koipond/` | A web view and a renderer of its own, about 2,250 lines, for one wallpaper |
| **Screen Time** | `bin/kuwai-screentime`, `shell/services/ScreenTime.qml`, `ScreenTimeView.qml` | About 2,400 lines and a unit of its own, for a feature most people never open |
| **Spend** (what agents cost) | `bin/kuwai-spend`, `shell/services/Spend.qml`, `SpendView.qml` | Follows provider price lists and export formats that change without notice |
| **AI Assistant** (a chat window) | `bin/kuwai-ollama`, `bin/kuwai_agent.py`, `bin/kuwai-chat`, `lib/kuwai_chat_agents.py`, `shell/services/OllamaService.qml`, `shell/modules/assistant/` | Optional. The local agent is frozen. Since 2026-12-24 it can answer through ChatGPT or OpenCode, at the owner's request ([ADR-017](decisions/ADR-017-assistant-on-the-agents-you-have.md)). It costs nothing while closed or off (no model loaded, no helper running, no timer) |

Frozen means:

1. Bug, crash and security fixes are welcome, and so is keeping it working
   when something underneath it changes.
2. No new features, settings, panels or keys.
3. It costs nothing while it is off: no surface mapped, no helper running, no
   timer. It never raises a budget that `kuwai check` enforces.
4. If it starts to cost the core (a failing gate, a slower rest state, a rule
   bent to fit it), it leaves the core. It becomes an extension or it is
   removed.
5. Nothing in the core may depend on it.

A frozen feature leaves this list in one of two ways. It is removed, or
someone makes the case that it belongs in the core and this file changes in
the same commit.

## Out of scope

- **Third-party QML plugins loaded into the shell.** The shell holds the lock
  screen and reads notifications, and QML loaded into it can reach all of
  that. kuwai has no way to wall a plugin off inside its own process, so it
  does not load any. Extensions run as separate programs that speak a small
  checked contract: a search provider, a capsule, `kuwai act`, MCP.
- **Replacing standalone applications.** A file manager, mail client,
  calendar application, music player, terminal, browser, password manager or
  system monitor is an application's job. kuwai shows a glance and opens the
  application.
- **Being a compositor.** Layouts, tiling and rendering belong to Hyprland.
  kuwai configures Hyprland; it does not patch or replace it.
- **A second desktop.** Other compositors, X11, and a GNOME or KDE session are
  not supported. Omarchy is supported through one adapter ([OMARCHY.md](OMARCHY.md)).
- **Paid or metered services in the default path.** Anything that needs an
  account or a key is off until the owner turns it on.
- **Parity with another shell as the reason.** "Another shell has it"
  describes that shell.
- **Settings for their own sake.** A setting is added when two reasonable
  people need different behaviour, not to avoid choosing a default.
- **Anything already reachable** through a setting, a key, a search provider,
  a capsule, `kuwai act` or a script.

Out of scope is not a verdict on the idea. It means the work does not belong
in this project now.

## How a request is judged

1. **Does it need the shell?** If Hyprland, an application, a script, a search
   provider or a capsule can do it, it belongs there.
2. **Does it sharpen something that exists, or open a new front?** Sharpening
   wins.
3. **What does it cost at rest?** It has to fit the budgets `kuwai check`
   enforces. A new helper, timer or mapped surface needs a reason.
4. **Can an agent use it safely?** New controls have names, and new actions
   are typed, tiered and reversible where they can be.
5. **Who looks after it in a year?** Every setting, panel and helper is
   carried forward, tested and rehearsed at two text sizes.

A request that passes all five is worth doing. One that fails is still worth a
conversation.

## Widening the scope

Scope widens on purpose, when the core is steady enough to carry more. When it
does, this file changes in the same commit as the feature.
