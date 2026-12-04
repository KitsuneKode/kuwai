# The site

`site/` is kuwai's public page: Astro, static, no client framework. It is
built from the same system as the shell (`docs/DESIGN.md`,
`shell/config/Theme.qml`). Where the two differ, the shell wins and this file
says why.

## Tokens

`site/src/styles/tokens.css` is the only place a colour, size, duration or
font is written. `base.css` holds the resets and the reduced-motion and
still-mode rules. `global.css` holds the page, and its first lines are the
Hallmark stamp and the waivers on record.

- **Ground.** `#050507` (`--color-paper`), stepping up through `#111114`,
  `#1c1c1f` and `#2a2d36`: the glass ladder, read as flat paper. One SVG
  grain layer (`--grain`) is fixed over the page at 7 %.
- **Tint.** The hero and the cards carry a faint glow of the koi pond's teal,
  read off the hero's wallpaper (`--color-pond`, at most 34 %). On the hero,
  the grain is masked to the glow, so it is strongest where the glow is
  brightest. It is the wallpaper's light, not a colour with a meaning:
  buttons, ink and states stay as below.
- **Ink.** `#f5f5f7` and `#b7b7bd`, with muted `#8e8e93`. Buttons are white
  ink pills; there is no blue call to action. Colour means a state, as it does
  in the shell: orange for needs you, red for an error or recording, green
  for done. The focus ring is the system blue `#0a84ff`.
- **Type.** Geist 400, 500 and 600, plus Geist Mono, self-hosted. Heads are
  set at 600 with negative tracking. The hero is `clamp(3.25rem, 8.75vw,
  7.5rem)`: 112 px at 1280 wide, capped at 120.
- **Springs.** The shell's springs (mass 1), sampled into CSS `linear()`
  curves by integrating each one until it settles:

  | Token | k | c | Settles | Overshoot |
  |---|---|---|---|---|
  | `--spring-surface-in` | 300 | 27.7 | 510 ms | 1.5 % |
  | `--spring-surface-out` | 560 | 47.3 | 400 ms | none |
  | `--spring-slow` | 1069 | 57.5 | 280 ms | 0.2 % |
  | `--spring-fast` | 13300 | 231 | 100 ms | none |

## The nav is the island

`nav.isl` is drawn to `IslandBar.qml`'s geometry: rest 132 × 34, radius 14;
open radius 30; inverted ears that grow from 9 to 14. A single element is
sized to the open panel (420 × 292). The rest and open shapes are two
`clip-path: inset()` states, so the morph never animates width or height. A
rim layer sits one pixel outside the shape. The ears move by transform in
`cqw` units.

- **Opening.** It opens on `:hover`, `:focus-within` or `[data-open]`, with
  `surfaceIn`, and the panel content follows 120 ms later with `springSlow`.
- **Closing.** It closes with `surfaceOut`. Escape and an outside click close
  it at once (`data-closing`). Escape also returns focus to the notch, which
  stays shut until focus leaves or it is pressed again (`data-dismissed`).
- **The panel.** Home, the version, six links, the still toggle and Install.
- **Without JS.** The panel still opens on hover and on keyboard focus.

At rest the notch shows only the mark and the word kuwai. It never shows a
clock or agent rings, because live data on a web page would be invented.

## Home

1. **Hero.** An exploded stack of three real captures: the desktop, then
   Notification Centre, then the island glance on top. The figure is set in
   `perspective` with `translateZ` layers. Where `animation-timeline: view()`
   exists, the stack closes as the hero scrolls out. Elsewhere it stays open.
   The headline, one sentence, Install and Watch the island all fit in
   1280 × 800. Watch the island is a `popover` that needs no JS, and its clip
   loads only when opened.
2. **Proof.** Three figures, each footnoted to the command that measured it
   on 4 December 2026: 691 scenes, 17 themes, and 277 MB of shell memory.
   CPU is left out because music was playing during the measurement. No
   quotes and no logos, because there are none to show.
3. **Surfaces.** Seven sticky cards, each offset by 14 px, with one line of
   copy each. Clips swap in from `data-clip` only while a card is 40 % in
   view. They stop when it leaves, when the tab is hidden, and in still mode.
4. **Install.** The two signed-release steps, the fingerprint, and what kuwai
   needs. Every package and helper is listed in two `<details>`.
5. **Security.** Three facts. The tables moved to `/extending/#security`.
6. **Footer.** Credits, three link columns, the feeds, and the giant
   wordmark.

Implementation detail that used to be on the home page moved to `/island/`
(panels, capsules, the full capability list) and `/extending/` (root steps
and data locations). No route or feed was removed.

## Dictation card

The dictation card shows the island while dictating, built in HTML: the red
recording dot, five level bars, "Writing into Kitty", and the words arriving
one by one. Under it is the meeting panel capture. The Fabric Kit Ripple orb
was considered and not used, for three reasons:

- The orb is not how kuwai's dictation looks. A borrowed effect would
  describe another product.
- The transcript costs no canvas and no script beyond the shared observer.
- In still mode the transcript reads as finished text.

Nothing was ported from Fabric Kit, so `NOTICE.md` is unchanged.

## Still mode

The Still button in the island panel and in the footer sets
`html[data-still]`, stored as `kuwai-still` in `localStorage` inside
try/catch. A head script applies it before first paint. Still mode and
`prefers-reduced-motion` share one rule: no animations, transitions cut to
0.01 ms, and clips held on their stills. The buttons stay hidden without JS,
where they could not work.

## Textures

There are two textured breaks and one grain:

- `--tex-island-night` behind the proof band.
- `--tex-moon-haze` behind the footer.
- The fixed grain over the whole page.

Each gradient is masked so it fades into the ground.

## Departures from the brief

- **Island rest height.** The notch is drawn at its real 34 px, with a 46 px
  hit area, instead of scaled up.
- **Headline size.** It is 112 px at 1280 wide, so that the headline, the
  sentence and both actions fit in 800 px of height. It caps at 120.
- **Theme count.** The site says 17 themes, the current count in `themes/`.
  The old site said 13.

## Checks

```sh
cd site && bun install --frozen-lockfile && bun run build    # CI also fails on any emitted client JS
node <hallmark>/scripts/sloplint.mjs src --genre atmospheric --render --kept \
  --url http://127.0.0.1:4391/ --url http://127.0.0.1:4391/island/ --url http://127.0.0.1:4391/changelog/
```

These were the results on 4 December 2026:

- **sloplint.** 0 FAIL and 0 REFLEX, with 6 waived on record. All 36 links
  were kept.
- **Lighthouse, mobile.** Performance 96–99 and accessibility 100 on every
  page.
- **Lighthouse, desktop (home page).** 100 for both.
- **Weight.** The home page is 455 KB before any clip loads.
