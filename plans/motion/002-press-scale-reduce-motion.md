# 002 — Gate every press scale on Reduce Motion, from tokens

- **Status**: TODO
- **Commit**: 69606e03
- **Severity**: MEDIUM
- **Category**: Accessibility · Cohesion & tokens
- **Estimated scope**: 25 files, 29 one-line edits (no structure changes)

## Problem

kuwai-ui §5: "press scale `Theme.pressScale` (0.97) / `Theme.pressScaleRow` (0.985) /
`Theme.pressScaleSmall` (0.96), **always gated on `!Theme.reduceMotion`**". DESIGN.md:
"Reduced motion: … travel, **scale**, glides and the morph go."

29 press-scale bindings ignore Reduce Motion, and 11 of them hand-type a depth outside the
token set (0.9, 0.92, 0.94, 0.95). Five are in shared primitives, so every Controls tile, mode
tile, action-menu row and rest mark scales under Reduce Motion. Each has a
`Behavior on scale { NumberAnimation { duration: Theme.pressMs … } }` beside it. That Behavior
stays as it is: when the bound value no longer changes, nothing animates.

Current lines (verbatim, leading spaces trimmed):

| # | Location | Current |
|---|---|---|
| 1 | `shell/components/ui/ControlTile.qml:49` | `scale: area.pressed ? 0.97 : 1` |
| 2 | `shell/components/ui/Tile.qml:21` | `scale: area.pressed ? 0.97 : 1` |
| 3 | `shell/components/ActionMenu.qml:167` | `scale: pressed ? 0.97 : 1` |
| 4 | `shell/components/RestMark.qml:55` | `scale: area.pressed ? 0.96 : 1` |
| 5 | `shell/components/Segmented.qml:165` | `scale: optArea.pressed && !Theme.reduceMotion ? 0.97 : 1` |
| 6 | `shell/modules/notifications/CenterRow.qml:127` | `scale: tapH.pressed ? 0.985 : 1` |
| 7 | `shell/modules/notifications/NotifCard.qml:563` | `scale: actionArea.pressed ? 0.97 : 1` |
| 8 | `shell/modules/notifications/NotifCard.qml:638` | `scale: closeArea.pressed ? 0.94 : 1` |
| 9 | `shell/modules/notifications/NotificationsView.qml:216` | `scale: chipArea.pressed ? 0.97 : 1` |
| 10 | `shell/modules/notifications/SoundView.qml:379` | `scale: muteArea.pressed ? 0.94 : 1` |
| 11 | `shell/modules/island/AlarmCard.qml:204` | `scale: secArea.pressed ? 0.96 : 1` |
| 12 | `shell/modules/island/AlarmCard.qml:222` | `scale: priArea.pressed ? 0.96 : 1` |
| 13 | `shell/modules/island/MediaPanel.qml:138` | `scale: artArea.pressed ? 0.96 : 1` |
| 14 | `shell/modules/island/MediaPanel.qml:369` | `scale: btnArea.pressed ? 0.97 : 1` |
| 15 | `shell/modules/island/PowerPanel.qml:149` | `scale: area.pressed && !modelData.hold ? 0.95 : 1` |
| 16 | `shell/modules/island/SysMarks.qml:104` | `scale: limArea.pressed ? 0.96 : 1` |
| 17 | `shell/modules/island/ThemePanel.qml:747` | `scale: cardArea.pressed ? 0.97 : 1` |
| 18 | `shell/modules/island/CalendarPanel.qml:146` | `scale: navArea.pressed ? 0.94 : 1` |
| 19 | `shell/modules/osd/Osd.qml:793` | `scale: platterArea.pressed ? 0.94 : 1` |
| 20 | `shell/modules/lock/LockIsland.qml:154` | `scale: actArea.pressed ? 0.97 : 1` |
| 21 | `shell/modules/lock/LockMedia.qml:124` | `scale: bArea.pressed ? 0.9 : 1` |
| 22 | `shell/modules/lock/PasswordPill.qml:151` | `scale: goPress.pressed ? 0.9 : 1` |
| 23 | `shell/modules/lock/HoldButton.qml:67` | `scale: btn.holding ? 0.92 : 1` |
| 24 | `shell/modules/assistant/AssistantOverlay.qml:560` | `scale: tbArea.pressed ? 0.97 : 1` |
| 25 | `shell/modules/assistant/ai/Suggestion.qml:17` | `scale: area.pressed ? 0.97 : 1` |
| 26 | `shell/modules/assistant/ai/MessageAction.qml:15` | `scale: abArea.pressed ? 0.97 : 1` |
| 27 | `shell/modules/assistant/ai/ChatMessage.qml:521` | `scale: srcArea.pressed ? 0.97 : 1` |
| 28 | `shell/modules/assistant/ai/PromptInput.qml:597` | `scale: modelArea.pressed ? 0.97 : 1` |
| 29 | `shell/modules/assistant/ai/PromptInput.qml:668` | `scale: btnArea.pressed ? 0.97 : 1` |

## Target

The mapping (tokens from `shell/config/Theme.qml:431-433`):

- `0.97` → `Theme.pressScale`
- `0.985` → `Theme.pressScaleRow`
- `0.96`, `0.95`, `0.94`, `0.9` → `Theme.pressScaleSmall` (0.96). These are small glyph buttons; AUDIT keeps press feedback within 0.95–0.98.
- `HoldButton` `0.92` stays 0.92. A hold is a deliberate phase that may press deeper (AUDIT §4, asymmetric timing). Gate it only.

Pattern (exemplar `shell/components/ui/Button.qml:56`):

```qml
scale: qArea.pressed && b.enabled && !Theme.reduceMotion ? Theme.pressScale : 1
```

## Repo conventions to follow

- Exemplars already right: `shell/components/ui/Button.qml:56`, `shell/components/RaisedButton.qml:43`,
  `shell/components/QuickIcon.qml:54`, `shell/modules/island/IslandHover.qml:369`.
- Keep the condition's existing terms and add `&& !Theme.reduceMotion` last before `?`.

## Steps

Replace each line exactly (indentation unchanged):

1. `ControlTile.qml:49` → `scale: area.pressed && !Theme.reduceMotion ? Theme.pressScale : 1`
2. `Tile.qml:21` → `scale: area.pressed && !Theme.reduceMotion ? Theme.pressScale : 1`
3. `ActionMenu.qml:167` → `scale: pressed && !Theme.reduceMotion ? Theme.pressScale : 1`
4. `RestMark.qml:55` → `scale: area.pressed && !Theme.reduceMotion ? Theme.pressScaleSmall : 1`
5. `Segmented.qml:165` → `scale: optArea.pressed && !Theme.reduceMotion ? Theme.pressScale : 1`
6. `CenterRow.qml:127` → `scale: tapH.pressed && !Theme.reduceMotion ? Theme.pressScaleRow : 1`
7. `NotifCard.qml:563` → `scale: actionArea.pressed && !Theme.reduceMotion ? Theme.pressScale : 1`
8. `NotifCard.qml:638` → `scale: closeArea.pressed && !Theme.reduceMotion ? Theme.pressScaleSmall : 1`
9. `NotificationsView.qml:216` → `scale: chipArea.pressed && !Theme.reduceMotion ? Theme.pressScale : 1`
10. `SoundView.qml:379` → `scale: muteArea.pressed && !Theme.reduceMotion ? Theme.pressScaleSmall : 1`
11. `AlarmCard.qml:204` → `scale: secArea.pressed && !Theme.reduceMotion ? Theme.pressScaleSmall : 1`
12. `AlarmCard.qml:222` → `scale: priArea.pressed && !Theme.reduceMotion ? Theme.pressScaleSmall : 1`
13. `MediaPanel.qml:138` → `scale: artArea.pressed && !Theme.reduceMotion ? Theme.pressScaleSmall : 1`
14. `MediaPanel.qml:369` → `scale: btnArea.pressed && !Theme.reduceMotion ? Theme.pressScale : 1`
15. `PowerPanel.qml:149` → `scale: area.pressed && !modelData.hold && !Theme.reduceMotion ? Theme.pressScaleSmall : 1`
16. `SysMarks.qml:104` → `scale: limArea.pressed && !Theme.reduceMotion ? Theme.pressScaleSmall : 1`
17. `ThemePanel.qml:747` → `scale: cardArea.pressed && !Theme.reduceMotion ? Theme.pressScale : 1`
18. `CalendarPanel.qml:146` → `scale: navArea.pressed && !Theme.reduceMotion ? Theme.pressScaleSmall : 1`
19. `Osd.qml:793` → `scale: platterArea.pressed && !Theme.reduceMotion ? Theme.pressScaleSmall : 1`
20. `LockIsland.qml:154` → `scale: actArea.pressed && !Theme.reduceMotion ? Theme.pressScale : 1`
21. `LockMedia.qml:124` → `scale: bArea.pressed && !Theme.reduceMotion ? Theme.pressScaleSmall : 1`
22. `PasswordPill.qml:151` → `scale: goPress.pressed && !Theme.reduceMotion ? Theme.pressScaleSmall : 1`
23. `HoldButton.qml:67` → `scale: btn.holding && !Theme.reduceMotion ? 0.92 : 1`
24. `AssistantOverlay.qml:560` → `scale: tbArea.pressed && !Theme.reduceMotion ? Theme.pressScale : 1`
25. `Suggestion.qml:17` → `scale: area.pressed && !Theme.reduceMotion ? Theme.pressScale : 1`
26. `MessageAction.qml:15` → `scale: abArea.pressed && !Theme.reduceMotion ? Theme.pressScale : 1`
27. `ChatMessage.qml:521` → `scale: srcArea.pressed && !Theme.reduceMotion ? Theme.pressScale : 1`
28. `PromptInput.qml:597` → `scale: modelArea.pressed && !Theme.reduceMotion ? Theme.pressScale : 1`
29. `PromptInput.qml:668` → `scale: btnArea.pressed && !Theme.reduceMotion ? Theme.pressScale : 1`

Then confirm nothing is left (outside the owned files):

```sh
grep -rnE 'scale: .*(pressed|holding).*\?' shell/modules shell/components --include='*.qml' \
  | grep -v reduceMotion | grep -vE 'IslandBar|IslandRest|IslandSplit|clipboard/|QuickLook'
```

Expected output: nothing.

## Boundaries

- Do NOT edit `shell/modules/clipboard/*`, `QuickLook.qml`, `IslandBar.qml`, `IslandRest.qml`,
  `IslandSplit.qml` (owned by other jobs; `ClipCard.qml:268` has the same pattern, note it in the PR).
- Do NOT change the `Behavior on scale` lines, durations or easing.
- Do NOT touch selection/hover scales (`Overview.qml:334,513`, `SwitcherPanel.qml:75`: plan 006).
- If a line doesn't match its "Current" text, STOP and report.

## Verification

- **Mechanical**: AGENTS.md checks (README). `bin/kuwai-tokens --check` must not go up (it counts
  durations, sizes and radii; scale depths are not counted, so expect no change).
- **Rehearsal**: `TMPDIR=/var/tmp/kw-002 bin/kuwai-rehearse controls notifications popups osd lock greeter`.
  Stills are unchanged (nothing is pressed in a still). 0 new faults.
- **Feel check** (sandbox, `bin/kuwai-sandbox-session start --worktree "$PWD"`, then
  `input … move/click`): press-and-hold a Controls tile, a notification's action button and a
  rest mark. Each dips to its token depth over 140 ms and springs back on release. Turn Reduce Motion on inside
  the sandbox (`bin/kuwai-sandbox-session launch "$id" -- sh -c 'mkdir -p ~/.local/state/kuwai && printf "{\"reduceMotion\": true}" > ~/.local/state/kuwai/prefs.json'`;
  Theme watches that file) and press the same things: **no scale change at all**; the hover wash
  (colour) still shows.
- **Done when**: the grep above prints nothing, and with Reduce Motion on a held press
  (`input "$id" drag X Y X Y --ms 800`, the same start and end point) captured mid-hold
  (`capture "$id" --crop …`) shows the control at full size.
