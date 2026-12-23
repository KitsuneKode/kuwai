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

## What must stay isolated

A view requests an action. Its service checks the result and publishes state.
For example, `SessionState` watches the session file once and Island reads
its workspace settings. Never replay a write, recording or prompt on exit.
Use `Apps.open/run/launch` for apps that must survive the shell.

Treat external text as plain text, check links with `Links.safeLink` and pass
arguments separately. Never let root run user-controlled code. Keep the
greeter and authentication paths separate. Work in a separate checkout.
Use the [sandbox](AGENT-OS.md) for interaction tests. Never drive a live desktop.
