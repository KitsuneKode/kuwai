# Handoff: who draws above whom during a take (2026-12-04)

For whoever works on shuush or voxtype-fork next. kuwai's side is on branch
`t3/dictation-surface-stacking`. Nothing in shuush or voxtype-fork has to
change for it to work. One optional patch is included.

## What was wrong

kuwai hosts voxtype's OSD (`OsdSurface.qml` with shuush's `KitsuneHud.qml`
inside it) in its own Quickshell process (`shell/modules/voxtype/VoxtypeHost.qml`).
That surface is a full-screen layer on **Overlay** (`voxtype-osd`).

- **The pill drew over the island.** The island (`kuwai-islandbar`) rests on
  **Top**, so whenever the OSD was mapped, the pill's card and shadow drew over
  the island and its panels. A panel opened mid-take showed the pill on top of
  it while the pill slid down to its new seat.
- **The pill's seat was often stale.** kuwai's `voxtype-pill.json` was written
  with async FileView writes. When a panel opened, the island's height came in
  a burst (300 → 334 → 572 → 600 in 40 ms), and an older write could finish
  last. The file kept `under: 342` while the panel reached 600, so the pill sat
  inside the open panel (5 of 5 tries in the sandbox).
- **The ring was back on Overlay.** It sat over the island and its panels
  again, and over the pill or under it depending on which surface mapped first.

## The rule now

1. kuwai's island, its panels, toasts and other kuwai panels are always above
   every dictation visual.
2. The pill sits just under the island and is seated clear of it (`under`, now
   always the island's current edge).
3. kuwai's ring or edge glow draws round the window and cuts a gap where the
   pill sits, so the order between them doesn't matter.
4. Over a fullscreen window, the existing film rules apply: the visuals go to
   Overlay so the film can't hide them, and the island is lifted only by
   `overFilm`.

How kuwai does it:
- The hosted OSD and the ring are on **Top** while their output has no
  fullscreen window (`workspace.hasFullscreen`), and on **Overlay** when it does.
- `kuwai-islandbar` goes to **Overlay** while a dictation surface is mapped on
  its output. It stays on Top only over a film, or while the clipboard shelf
  (which grows out of the island) is up.

Because Hyprland stacks surfaces on the same level by the order they appear,
putting the visuals and the island on different levels means the result doesn't
depend on which surface maps first.

## Optional patch for voxtype-fork (OsdSurface.qml)

`2026-12-04-voxtype-osd-layer.patch` (it applies to `voxtype-fork-live`, which
is what is installed) adds `property int osdLayer: WlrLayer.Overlay` and binds
the surface's layer to it. Nothing changes when voxtype runs on its own.

kuwai sets `osdLayer` when the file declares it. Otherwise it sets the attached
`WlrLayershell.layer` from outside, which works today but breaks if
`OsdSurface` stops being a `PanelWindow`.

To verify, install it, then in kuwai run
`bin/kuwai-sandbox-session scenario dictation-stack`. It stages the installed
voxtype UI in a sandbox and checks the layers during a take, with a panel, a
peek and a notification. While a take runs, `hyprctl layers -j` should show
`voxtype-osd` on level 2 and `kuwai-islandbar` on level 3.

## Nothing else is needed from shuush

- `KitsuneHud.qml` already writes `voxtype-pill-seat.json` with
  `blockWrites`/`atomicWrites`. kuwai's `voxtype-pill.json` now does too.
- There is no separate shuush glow or backdrop to switch off. With the
  kitsune-hud package loaded, OsdSurface's frame glow, halo and orb backdrop
  are off (`customActive`, and `frame.glow`/`halo` are false in the style). The
  pill draws only its own contact shadow and the voice glow inside the card.
- The glow round the window belongs to kuwai (the ring, or the edge glow).
- If shuush ever adds a glow outside the pill, it should draw nothing while
  kuwai hosts it (`hostSeen`), so there is one owner per visual.
