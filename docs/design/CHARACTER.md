# The moth

A small paper moth that hangs by its feelers from the island's lip. It comes when
it has something to say and is gone otherwise. In Settings › Island it is "Moth in
the notch": off, quiet (the default) or lively.

![Rest](character/moth-rest-dark.svg) ![Peek](character/moth-peek-dark.svg)
![Needs you](character/moth-needs-dark.svg) ![Done](character/moth-done-dark.svg)

## What we learned

**Premium weapon skins** (Riot on [craft and fantasy](https://playvalorant.com/en-us/news/dev/the-craft-and-fantasy-of-valorant-weapon-skins),
[Elderflame](https://playvalorant.com/en-us/news/dev/breathing-life-into-elderflame/),
[Game Developer](https://www.gamedeveloper.com/art/guns-but-make-it-fashion-more-on-making-i-valorant-s-i-stylish-cosmetics) and
[ONE Esports](https://www.oneesports.gg/valorant/valorant-weapon-skins-design-process/)).
Effects should be striking "but never distracting". A skin keeps the beats and the
outline of the plain weapon, because the same reload with other beats feels slower.
A tester stopped using one weapon because its skin distracted them. Not every skin
gets a finisher. We found no primary source for their equip animations, so nothing
here rests on one.

**Desktop companions.** [Clippy](https://www.mentalfloss.com/article/504767/tragic-life-clippy-worlds-most-hated-virtual-assistant)
charmed once, then repeated itself, stared, and was hard to turn off.
[Shimeji](https://github.com/gil/shimeji-ee) is loved for its character and removed
when copies pile up or move windows. [Finch](https://slate.com/technology/2026/09/finch-app-self-care-wellness-review.html)
never punishes you for being away; "misses you" messages drove a reviewer off.
Notch pets ([Notchi](https://github.com/sk-ruban/notchi), [PikoChan](https://github.com/neur0map/PikoChan))
either report what an agent does or do nothing at all; only the first earns its place.

## The rules that follow

1. It carries news or stays away. No idle loop, no typing or volume tricks.
2. The everyday gesture is under 400 ms. It never holds up a panel, takes a click or covers text.
3. One finisher, about a second, only for a result that was checked, a few times a day at most.
4. The face stays put and the wings do the work. Every frame can be interrupted, and it leaves the way it came.
5. Silent. Ink that follows the appearance; colour only for a state.
6. Off screen it does not exist: no item, no timer, no frame.

## Three concepts

![Folded light, a paper lantern, a koi in a drop of the notch's ink](character/concepts.webp)

A moth of folded light, a one-eyed lantern that folds flat into the notch, and a koi
turning in a drop of the notch's own black. The lantern leaned towards clip art and
the koi's states blur together at real size. The moth reads as one outline at 16 px,
its wings are a large change of state, and it has a reason to hang there. The drawing
that ships is **Fold**, from the later concept boards, which has no string: the
feelers hold the lip.

## What shows when

| Moment | Quiet | Lively |
|---|---|---|
| An agent needs you | orange eyes for 5 s, the same one at most every 10 min; it leaves as soon as nothing waits | same |
| An agent is done | green eyes for 1.4 s after 10 min of work, 10 min apart | after 1 min, 2 min apart |
| A command or update ended well | the finisher after 10 min, 45 min apart, 3 a day | after 5 min, 20 min apart, 5 a day |
| First hover of the day | a peek, 1.5 s | same |
| Failed, interrupted, out of quota | nothing | nothing |

While it peeks it turns once to a pointer that comes near, and a fast pointer moves
its wings. It stays away while the screen is shared (or that is unknown yet),
recorded, showing a film or locked, in do not disturb, while Kuu listens or speaks,
and while a panel, menu, card or dictated words have the island. A moment missed that
way is not used up. It hangs under the notch when no window is there, otherwise
beside it, inside the bar's own strip; with neither free it doesn't come. With
reduced motion or the power saver it is a still pose that fades.

## How it is made

- `shell/components/mothShape.mjs`: the drawing, seven poses and the two measured
  motion boards. Swap this file to change the character.
- `shell/components/moth.mjs`: springs, interruption, when it may come, where it hangs.
- `MothFigure.qml` draws any pose and can be used by itself (`figure`, `mood`, `unit`).
- `shell/services/Moth.qml` listens, `MothPerch.qml` finds the place, `MothStage.qml` moves it.
- `docs/design/character/moth-<pose>-<dark|light>.svg` are the module's own output for
  the website; a test keeps them equal.
- `qs ipc -p shell call test moth <pose|turn|finish|off|why>` on a development channel.

Where it differs from the concept boards: a cut-short move settles on
`springModerate` (the boards name `springFast`, but their own +40 and +100 ms
pictures match the slower one); the feelers stretch to stay on the lip in the poses
where the boards draw them shorter; the finisher holds its last pose 0.4 s before leaving;
and in the notch a hairline of the notch's own colour runs around the wings, because
white wings vanish over a bright wallpaper without it.

## Cost

Measured on 2026-12-23 in the sandbox session on the integrated GPU (2560 × 1440 at
2×, 60 Hz), on a busy machine:

| | Frames | Shell CPU time |
|---|---|---|
| A peek arrives and settles | 16 | 0.06 to 0.14 s |
| It hangs there | 0 | none |
| It leaves | 6 | in the peek's |
| The finisher, all of it | 80 | 0.34 to 0.62 s |
| Gone | 0 | none, nothing is loaded |

A frame took under 1 ms to draw at the median and 1 ms at the 95th percentile. The
frames were counted before the outline was added; the higher CPU figures are with it,
at a load of 37.
