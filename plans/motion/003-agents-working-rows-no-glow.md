# 003 — Working agent rows: no breathing brand glow

- **Status**: TODO
- **Commit**: 69606e03
- **Severity**: MEDIUM
- **Category**: Purpose & frequency (a loop at rest) · colour meaning
- **Estimated scope**: 2 files, 3 small edits

## Problem

Every *working* row in the Agents panel draws an `AmbientGlow` in its agent's brand colour and
breathes it on an infinite loop while the panel is open:

```qml
// shell/modules/island/AgentsPanel.qml:386-402 — current
Rectangle {
    id: plate
    y: row.headH
    width: parent.width
    height: parent.height - row.headH
    radius: Theme.r3
    color: Theme.card
    border.width: 1
    border.color: Theme.cardEdge
    AmbientGlow {
        visible: row.modelData.state === "working" && Settings.agentGlow
        tint: ap.brandOf(row.modelData.agent)
        radius: Theme.r3
        breathing: true
        calm: panelHover.hovered
    }
}
```

```qml
// shell/components/AmbientGlow.qml:11-21 — current
property real strength: tint.hslSaturation < 0.25 ? 0.42 : 0.85
…
SequentialAnimation on breath {
    running: glow.breathing && glow.visible && !glow.calm && !Theme.reduceMotion
    loops: Animation.Infinite
    NumberAnimation { to: 0.8; duration: Theme.breathOutMs * 3; … Theme.easeSine }
    NumberAnimation { to: 1; duration: Theme.breathOutMs * 3; … Theme.easeSine }
    …
}
```

Two rules break:

1. DESIGN.md Motion: "Arrivals that matter get one cue, **never a loop**." "Working" is the
   ordinary state. Several rows breathe at once (6.6 s period), so the panel is never still.
2. DESIGN colour: "orange = needs-you". Claude's brand tint is `#d97757`
   (`Theme.qml:44`) at strength **0.85**: the working row reads as a red-orange wash, louder than
   the actual needs-you rows. Rehearsal `agents/typical` ("Rehearsal harness") and
   `agents/provider-health` ("Port the greeter", "Port detection for the island") show it.

The glow is an owner setting: `agentGlow`, "Glow on working agents", default `true`
(`shell/config/settings-schema.json:947-956`). This plan keeps the option and fixes what breaks
the rules: no loop, a quiet strength, and the default off.

## Target

- No breathing on agent rows: `breathing: false`.
- A quiet glow when the owner turns it on: `strength: 0.3` (both saturated and grey brands).
- Default `false` in the schema, so a new machine shows working rows as plain cards with the
  brand-coloured dot in the `StatusPill` (`AgentsPanel.qml:237`, `:454`), which already says
  "Working".

```qml
// target — AgentsPanel.qml
AmbientGlow {
    visible: row.modelData.state === "working" && Settings.agentGlow
    tint: ap.brandOf(row.modelData.agent)
    radius: Theme.r3
    strength: 0.3
}
```

## Repo conventions to follow

- Settings defaults live only in `shell/config/settings-schema.json` (`Settings.value()` reads them).
- `AmbientGlow`'s `breathing` defaults to `false` (`AmbientGlow.qml:9`), so omitting it is enough.
- No code comments (ADR-010).

## Steps

1. `shell/modules/island/AgentsPanel.qml:396-402`: replace the `AmbientGlow { … }` block with the
   target above (drop `breathing: true` and `calm: panelHover.hovered`, add `strength: 0.3`).
2. If `panelHover` (`AgentsPanel.qml:33`, `HoverHandler { id: panelHover }`) has no other user
   afterwards (`grep -n panelHover shell/modules/island/AgentsPanel.qml`), delete that line too.
3. `shell/config/settings-schema.json:949`: `"default": true` → `"default": false` for key
   `agentGlow`.
4. Run the settings tests that pin schema defaults (`python -m pytest -q -p no:cacheprovider tests -k settings`)
   and update any expectation that names `agentGlow`'s default.

## Boundaries

- Do NOT change `AmbientGlow.qml`: other callers may want a breathing glow.
- Do NOT change the `StatusPill` dot colour (`dotOf`, `:237`).
- Do NOT touch the `needs` rows' styling.
- If the block doesn't match the excerpt, STOP and report.

## Verification

- **Mechanical**: AGENTS.md checks (README).
- **Rehearsal**: `TMPDIR=/var/tmp/kw-003 bin/kuwai-rehearse agents`. In `agents/typical` and
  `agents/provider-health` the working rows are now plain `Theme.card` plates like "Done"
  rows. The only warm colour left in the list is the needs-you pills and the header's
  "3 need you". If the scenes force `agentGlow` on, the glow is a faint tint at the bottom-left,
  clearly quieter than the orange "Approval" pill.
- **Cost check**: `bin/kuwai-check` with the Agents panel open in the sandbox
  (`bin/kuwai-sandbox-session ipc "$id" test agents 4 1`, then `test preview agents HEADLESS-1`):
  after 2 s no `FrameAnimation`/animation is running in the panel (idle CPU at rest).
- **Feel check**: open Agents with two working agents and watch it for 10 s. Nothing pulses.
- **Done when**: `grep -n 'breathing: true' shell/modules/island/AgentsPanel.qml` prints nothing
  and the schema default is `false`.
