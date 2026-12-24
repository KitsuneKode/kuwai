# Where to change kuwai

Start with the name you see on screen. For an island panel, find its key in
`titles` in [Island.qml](../shell/services/Island.qml). Look up that key in
the `panelLoader` map in [IslandBody.qml](../shell/modules/island/IslandBody.qml).
Follow the component to its view. For a preference, search the label in
[settings-schema.json](../shell/config/settings-schema.json) and follow its key.

## Dependency direction

Arrows inside the shell mean “may import”. A layer can also use its own files.
The two entry points select which surfaces and services load.

```text
shell/shell.qml or shell/greeter.qml
  └─ modules/       panels and windows
       ├─ components/  reusable controls ────────┐
       ├─ services/    state and actions ────────┤
       └─ config/      settings, paths, theme ◄──┘

hypr/init.lua + hypr/kuwai/  ◄── IPC and state ──►  shell services
                                                       │ argv
                                                       ▼
                                                bin/ ───► lib/
```

Controls can also import pure service scripts such as `keynav.mjs`. Keep
service singletons out of controls and UI imports out of services. The
[boundary test](../tests/shell/import-boundaries.test.mjs) checks QML and
JavaScript imports. Dynamic loaders still need review.

## Where a change goes

- **Panel.** Add a file under `shell/modules/island/`, register its title
  and loader above, and use `components/ui/` and `Theme.sp()`. Island owns
  navigation. IslandBar owns the window, sizing and focus. Load optional
  content on demand, unmap it when hidden and stop its work.
- **Helper.** Put the command in `bin/`, reusable logic in `lib/` and one
  caller in the service that owns the result. For a restartable read-only
  stream use `StreamWatch`, bind `wanted` to demand and run the child under
  `setpriv --pdeathsig`. Use `TickListener` for a shared clock.
- **Setting.** Add the type, default, group and search terms to the schema,
  a typed reader in `shell/config/Settings.qml` and a row on its Settings
  page. Call `Settings.set`. Queued edits overlay the last accepted document
  until the write completes. Other views bind to that same state.
- **Test.** Exercise pure rules with Bun in `tests/shell/`, commands with
  pytest and fake helpers, and compositor logic in `tests/hypr/test_*.lua`.
  Give each panel state a fixture in [scenes.json](../tests/ui/scenes.json).
  [Rehearsal](design/REHEARSAL.md) checks layout. Compile with
  `bin/kuwai-ui-test --backend x11 --compile-components --output DIR`.

## How the shell's files are loaded

Qt can keep the compiled form of QML and script files on disk, but only for
files it opens by path. Quickshell hands it an address of its own instead
(`qs:@/…`). Qt looks through its search path first, so kuwai puts itself there:
a folder with one link, `qs`, that leads to `shell/`. `import qs.services` then
finds real files. The path given to `qs -p`, `Quickshell.shellDir` and
`kuwai-shell`'s IPC calls stay the same.

- **Each folder lists its components in `qmldir`.** Qt reads that list, so a
  component that is missing from it doesn't exist. `bin/kuwai-qmldir --write`
  brings the lists up to date, `--check` names the folders that are behind. The
  tests, `kuwai-check`, the push hook and both workflows check it. While you
  develop, the shell does it on a reload and loads again. If the shell isn't
  running yet, run `--write` yourself. After a merge that adds, removes or
  renames a component, run it once.
- **[qml-cache.sh](../shell/qml-cache.sh) opens the two folders** before Quickshell
  starts: 8 is the search path, 9 the compiled files. `shell.qml` and
  `greeter.qml` name them in their first lines. Programs the shell starts don't
  see these settings. After a crash Quickshell starts again in the same process
  and does pass them to its helpers. Apps start in units of their own, without them.
- **Every version has its own folder**, named after the contents of the shell's
  files, where they are, and the installed Quickshell and Qt. A changed file is
  a new folder, whatever its date says. The three newest stay, about 17 MB each.
- **Only the user who runs it can write it.** The folder must belong to that
  user and be closed to everyone else. Otherwise nothing is kept, and the shell
  starts as slowly as it did before.

| What runs | Finds components by | Keeps compiled files in |
|---|---|---|
| The shell, stable and while developing | the search path | `~/.cache/kuwai/qml` |
| The test desktop | the search path | its own home, gone when it stops |
| The login screen | the search path | `cache` in its own root-owned folder; only the `greeter` user can open it |
| The password prompt | Quickshell's way | nowhere, on purpose: it must not read compiled code a user can change |
| The screensaver (`shell-saver`) | one file, nothing to find | nowhere |
| The rehearsal, `kuwai-ui-test` and the speed test | the search path | the run's own folder |
| `kuwai-loadtest`, `kuwai-nohyde` | the search path or the lists | the run's own folder |

`KUWAI_QML_CACHE=0` turns it off for one start. In Qt 6.8 to 6.11 a compiled file
is matched by the date of its source, from 6.12 by its contents. The folder per
version is what makes both safe.

## What must stay isolated

A view requests an action. Its service checks the result and publishes state.
For example, `SessionState` watches the session file once and Island reads
its workspace settings. Never replay a write, recording or prompt on exit.
Use `Apps.open/run/launch` for apps that must survive the shell.

Treat external text as plain text, check links with `Links.safeLink` and pass
arguments separately. Never let root run user-controlled code. Keep the
greeter and authentication paths separate. Work in a separate checkout.
Use the [sandbox](AGENT-OS.md) for interaction tests. Never drive a live desktop.
