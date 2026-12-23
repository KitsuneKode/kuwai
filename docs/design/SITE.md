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

The first screen is a small kuwai the visitor drives. [SITE-2.md](SITE-2.md)
says why, what we studied, and how the clips and the film are made. It is
the one page with a script of its own, and it draws its own island instead of
the nav above.

1. **The desk.** Headline, one sentence, Install, and a pretend agent that
   wants to run a command. The island opens as Agents, Launcher,
   Notifications and Controls, with the shell's springs
   (`site/src/scripts/spring.ts`).
2. **The film**, or the older clip while there is no film.
3. **Agents, looks, shortcuts.** Each shows one difference and links to its page
   in the manual.
4. **Proof.** Each figure sits beside the command that prints it.
5. **When to pick something else, what it has run on, install, remove.**

### Budget

| What | Limit | On 23 December 2026 |
| --- | --- | --- |
| Script on the home page | 60 KB | 12 KB |
| Script on any other page | none in `_astro` | none |
| Everything the home page can load before you scroll | 1.5 MB | 647 KB |

`site/budget.mjs` checks this in CI after the build. The rule used to be "no
client script at all". It changed because the demo is the argument: you allow
the agent, and the page you are reading changes. The rule's purpose stays.
Without JavaScript the page is complete, and one island is the only thing that
may load any.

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

## Checks

```sh
cd site && bun install --frozen-lockfile && bun run build && bun budget.mjs
python -m pytest -q tests/test_manual.py       # the manual's commands and links
lua tests/hypr/test_manual_keys.lua            # the manual's shortcuts
```
