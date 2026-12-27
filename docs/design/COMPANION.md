# Desktop Companion (Fox Reactions Prototype)

An opt-in, silent, zero-idle-cost reaction mode for kuwai's ink-black kitsune fox
living in the top island notch.

## Reference study: Cat Cursor (`@bitan_builds`, status `2136065279038029899`)

Watched frame-by-frame (`00:00`–`01:34`, 95 s, with audio) before designing:

- **Format:** Three tabs (`Playground`, `Sprite sheet`, `Mechanism`). A sticker-outlined
  cat silhouette (toggleable between black cat and orange tabby) replaces the cursor
  and reacts to desktop events with animated poses, vector cues, and audio meows/purrs.
- **Playground interactions observed:**
  - *Move* (`00:00`–`00:02`): walks/trots facing travel direction with upright tail.
  - *Left/right click & window edges* (`00:02`–`00:11`, `01:05`–`01:13`): lifts paw to
    click, walks down Finder context menus (`Open`, `Open With`, `Duplicate`, `Get Info`),
    bats files/windows, and walks along the window title bar.
  - *Drag yarn* (`00:12`–`00:14`, `00:57`–`01:02`): pulls and bats a yarn ball forward.
  - *Shake hard* (`00:15`–`00:18`, `01:17`–`01:19`): spins and tumbles with dizzy sparkles.
  - *Load* (`00:19`–`00:21`): sits upright watching attentively.
  - *Rest* (`00:22`, `01:26`): curls up and sleeps with floating `Z`s.
  - *Volume* (`00:24`–`00:27`): leans forward with open mouth and a `MEOW!` bubble as the
    vertical volume slider moves, paired with an audible meow.
  - *Scroll* (`00:28`–`00:30`): rolls into a spinning ball (`Roll`).
  - *Middle click* (`00:32`–`00:35`): slams both front paws (`Both paws`) with impact ticks.
  - *Shake gently* (`01:20`–`01:25`): spins and purrs (`Purr and turn`) with vibration arcs
    and floating hearts.
- **Mechanism & Sprite sheet (`00:37`–`00:54`):** Exposes 16 articulated bone-rigged
  animations (`Idle`, `Walk`, `Run`, `Sit`, `Loading`, `Lie down`, `Sleep`, `Wake up`,
  `Left paw`, `Right paw`, `Both paws`, `Spin and fall`, `Purr and turn`, `Stretch`,
  `Meow`, `Roll`) with an 8-direction pad, frame scrubber, speed selector, and bone view.
- **Takeaways adopted (idea only, never artwork or sound):**
  1. Every event gets a distinct silhouette plus one crisp geometric cue that reads in
     under a second without audio.
  2. Physical spring follow-through makes state transitions feel alive and interruptible.
  3. Kept out: replacing the cursor, chasing clicks, playing sounds by default, or running
     continuous idle animations.

## kuwai's 12 reactions

Built on kuwai's existing ink-black kitsune fox (`foxShape.mjs`, dark and light adaptive)
anchored to the island notch or its exclusive top strip:

| # | Reaction | Trigger | Visual silhouette & micro-sign (no sound, < 1 s) |
|---|---|---|---|
| 1 | `agent_waiting` | Agent enters `needs` (approval / question) | Alert forward tilt, tall ears, wide orange eyes, raised orange flame toward agents + orange `!` beacon |
| 2 | `agent_done` | Agent finishes a task | Joyful upward green eye arcs, curled tail with green flame + green `✓` glint |
| 3 | `agent_milestone` | Long verified run / command / update succeeds | Iconic nine-tail kitsune fan opening center-outward (pale/orange/green flames) + radiant crest |
| 4 | `agent_failed` | Agent crashes/errors or command exits non-zero | Recoil shudder, ears pinned flat, furrowed red `> <` eyes, bristled red ember tail + sharp red `×` |
| 5 | `all_quiet` | Active agents drop to 0 with nothing waiting/failed | Serene lowered mint eyes, relaxed S-curve tail with dim ember + two gentle exhale curls |
| 6 | `volume_up` | PipeWire sink volume rises (unmuted) | Eager forward lean, silent open-snout yip, tall ears, raised cyan flame + 2–3 sound wave arcs |
| 7 | `volume_down` | PipeWire sink volume drops (unmuted, > 0) | Tucked attentive pose, ears angled back listening, lower cyan flame + 1 quiet wave arc |
| 8 | `volume_muted` | PipeWire sink muted or hits 0 | Ears folded flat, clamped `- -` shut eyes, extinguished tail tip + muted barred ring |
| 9 | `battery_low` | Laptop crosses low (<= 20%) or critical (<= 10%) | Heavy drooped head, sagging ears, half-lidded amber/red eyes, limp tail + low-battery bar |
| 10 | `battery_plugged` | Charger connected | Snappy upright perk, tall ears, bright green eyes, tall green flame + green lightning bolt |
| 11 | `long_idle` | Wayland `IdleMonitor` fires after 5 min idle | Tight sleeping curl, downward resting eye arcs, dim ember + stepped vector `Z z` |
| 12 | `late_night` | Late-night window (bedtime / 23:00–05:00), once/night | Cozy tilted night watch, soft indigo half-moon eyes, lantern tail + crescent moon & star |

## Guarantees

- **Off by default, one switch:** `Settings.desktopCompanion` (`default: false`), single
  `Toggle` under Settings → Island → Fox.
- **Silent by default:** Strictly visual; never invokes audio playback.
- **Reduced motion:** Snaps directly to each reaction's settled pose with opacity fade
  only (`Theme.enterMs` / `Theme.exitMs`); zero travel, recoil, or `FrameAnimation`.
- **Zero timers & 0% CPU at rest:** No repeating timers, no `Pointer.want()` polling,
  PipeWire tracker bound only while enabled, Wayland `IdleMonitor` for idle detection,
  stage `Loader` unmapped when inactive, and `FrameAnimation` stopped the instant springs
  settle.
- **Non-intrusive:** Rendered outside `IslandBar`'s input `mask: Region` (100%
  click-through, `WlrKeyboardFocus.None`). Immediately yields to open panels, hover cards,
  notification peeks, device/alarm cards, `ActConfirm`, auth prompts, screen sharing,
  recording, DND, and fullscreen. Checks `Hyprland.toplevels` so it never overhangs a
  window or covers an agent's question.
