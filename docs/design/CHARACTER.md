# The fox

A small ink-black fox that lives in the island's notch. The notch is its den: it looks
out when it has something to say and is gone otherwise. In Settings › Island it is "Fox
in the notch": off, quiet (the default) or lively.

![Rest](character/fox-rest-dark.svg) ![Look](character/fox-look-dark.svg)
![Needs you](character/fox-needs-dark.svg) ![Done](character/fox-done-dark.svg)
![Nine tails](character/fox-nine-dark.svg)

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

1. It carries news, or answers your pointer. Otherwise it stays away: no idle loop, no typing or volume tricks.
2. The everyday gesture is under 400 ms. It never holds up a panel, takes a click or covers text.
3. One finisher, about a second, only for a result that was checked, a few times a day at most.
4. The face stays put and the tail does the work. Every frame can be interrupted, and it leaves head first, flame last.
5. Silent. Ink that follows the appearance; colour only for a state.
6. Off screen it does not exist: no item, no timer, no frame.

## Three ideas

![A fox with a flame-tipped tail, ink with two eyes, a moon jelly](character/concepts.webp)

*Painted with Nano Banana 3. They were the brief, not the drawing: every path that ships
was drawn by hand.*

- **Fox.** The notch is its den. One bent tail with a flame at the tip carries the state,
  so eyes and tail say the same thing in two places. This is the one that ships.
- **Ink.** The notch itself grows two eyes and a drip. The cheapest and the clearest at
  24 px, but it never leaves the edge, so arriving and leaving are hardly a change.
- **Moon jelly.** The screen's edge as a waterline. It reads best on every ground, but it
  is a white body that has nothing to do with the notch above it.

Before these came a paper moth. Hanging upside down from the notch, it looked like a bat.

## What shows when

| Moment | Quiet | Lively |
|---|---|---|
| An agent needs you | orange eyes and flame, tail lifted, for 5 s, the same one at most every 10 min; it leaves as soon as nothing waits | same |
| An agent is done | closed green eyes and the tail curled round, for 1.4 s after 10 min of work, 10 min apart | after 1 min, 2 min apart |
| A command or update ended well | nine tails after 10 min, 45 min apart, 3 a day | after 5 min, 20 min apart, 5 a day |
| Your pointer reaches the notch | it says hello from the side away from the pointer, for as long as you stay | same |
| Failed, interrupted, out of quota | nothing | nothing |

The hello is one gesture with the notch. The face is out in about 70 ms and settled in 130,
and it hangs from the notch's own edge, so it rides along when the notch opens. It comes
out leaning toward the pointer and swings away from it as it lands: the whole figure turns
about the point where it meets the notch, the body first, the head a moment behind and the
tail last. The swing is 8.5°, then 4°, 1.8° and 0.8° (`SWING_DEG` 12, a half swing every
0.2 s), and it is at rest 1.2 s after it set out, when drawing stops. 9° did not read at the
fox's real size and 16° folded the tail into its chin. It is gone 150 ms after you leave, and it goes in when a panel opens.
It may hang over the top of a window, because your pointer is at the notch and not there,
and it never takes a click. It uses up none of the counts above.

While it rests it turns once to a pointer that comes near and flicks an ear, and a fast
pointer sets it swinging again. Asking and finished settle with a trace of the same swing. It stays away while the screen is shared (or that is unknown yet),
recorded, showing a film or locked, in do not disturb, while Kuu listens or speaks,
and while a panel, menu, card or dictated words have the island. A moment missed that
way is not used up. It leans out under the notch when no window is there, otherwise
beside it, inside the bar's own strip; with neither free it doesn't come. With
reduced motion or the power saver it is a still pose that fades.

## How it is made

- `shell/services/foxShape.mjs`: the drawing. A head that turns, one tail made of a bent
  spine and a thickness, a flame that sits in the tail's own coordinates, and nine tails
  that share that spine. Swap this file to change the character.
- `shell/services/fox.mjs`: springs, interruption, when it may come, where it sits.
- `FoxFigure.qml` draws any pose and can be used by itself (`figure`, `mood`, `unit`).
- `shell/services/Fox.qml` listens, `FoxDen.qml` finds the place, `FoxStage.qml` moves it.
- `docs/design/character/fox-<pose>-<dark|light>.svg` are the module's own output for
  the website; a test keeps them equal.
- `qs ipc -p shell call test fox <pose|turn|finish|off|why>` on a development channel.

What the drawing has to keep:

- The body is the notch's colour and laps one pixel over the notch's line, so neck and
  notch are one shape. It comes out with the head and reaches it on every frame of a swing. Around the rest runs the notch's own hairline, without which a
  black fox is lost over a black wallpaper.
- The light one is not a negative: a white fox with ink in its eyes and tail tip, and grey ears.
- In the light appearance a small flame has no white core; it would eat the colour.
- Changing from one state to another swings the tail up to 12 units past its place. The
  stage has that much room and the seat does not count it.
- The nine tails open in a wave from the middle outward, 22 ms apart, and close the other
  way round, so they never cross.

## Cost

Measured on 2026-12-24 in the sandbox session on the integrated GPU (2560 × 1440 at
2×, 60 Hz), on a very busy machine (load 74 to 79), so these are upper figures:

| | Frames | Shell CPU time |
|---|---|---|
| It arrives and settles | 27 to 32 | 0.25 s |
| It sits there | 0 | none |
| Rest to "needs you", or to "done" | about the same | 0.26 to 0.29 s |
| It leaves | 9 to 13 | 0.11 to 0.18 s |
| Nine tails, all of it | 73 | 0.9 s |
| Gone | 0 | none, nothing is loaded |

Frames are counted from the springs at 60 Hz. The time a single frame takes was not
measured this time. The fox costs more than the moth did (0.34 to 0.62 s for its finisher
at half this load) because it has more outline. Two things keep it down: held poses are
not drawn again, and a small figure uses five steps to a curve where a large one uses 18.
