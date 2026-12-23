# What's live: one layer to move through it

The island rotates its live things by itself. This layer is for moving through
them on purpose: see how many there are, read one properly, act on it, leave.

## Keys and pointer

| Do | What happens |
|---|---|
| `Super+H` | Opens on the thing that matters most. Again: the next one, round and round. `Shift`: back. |
| Let go after a hold | Opens the one you are on. A quick tap (under 300 ms) leaves the layer up instead. |
| `←` `→`, `Home` `End` | One over, or to an end. They stop there with a nudge; they never wrap. |
| `Enter`, or a click | Opens it. A recording has nothing to open, so it stops. |
| `Space` | Its one main action: pause, stop, copy. Ignored for 250 ms after opening and while a key repeats. An agent's request is allowed only by holding, and only when the whole command can be read. |
| `Esc` | Back to rest. So does doing nothing: 6 s, 12 s on something that needs you. |
| Scroll or swipe on the island | The same list, 1:1 under the finger. One wheel notch is one step. Letting go lands on the nearest, a flick goes one on, and a new touch takes over mid-slide. |

`Super+Ctrl+Enter` reaches the same layer when no card or toast is waiting.
`Super+H` was free, is in the shortcut list and can be remapped like the rest.

## Order

Needs you, then running, then ambient (`KINDS` in `liveThings.mjs`), oldest
first inside a kind. It is fixed when the layer opens. Something new joins at
the end. Something that ends under you says "Ended" for 600 ms, then the layer
goes to its neighbour; elsewhere in the row it just leaves. Capsules stop
taking turns while the layer or the pointer is on them.

One thing: no marks and no count, and the same key closes it. Nothing: the
island says "Nothing live" and no panel opens. While you share your screen,
titles, commands and file names are hidden and an agent can't be answered here.

## Motion

| Element | Role | Starts | Duration | Motion | Relationship |
|---|---|---|---|---|---|
| Island | Container | 0 ms | the panel spring | grows from the notch | the same as every panel |
| Cards | **Lead** | 0 ms | about 115 ms (`springModerate`) | slide by one width | keeps its speed when you press again |
| Mark highlight | Follows | 0 ms | with the lead | fades from one mark to the next | reads the lead's position |
| Panel height | Follows | 0 ms | the panel spring | only when the cards differ | an agent's request is taller |
| A stop at the end | Lead | 0 ms | about 115 ms | a nudge and back | arrows only |

What stays still, and why: the marks and their icons (they are the map), the
count (it changes in place), the key hints, the action button's place, and the
notch's clock. Nothing is staggered: a key can repeat faster than a stagger.
With Reduced motion the card crossfades in 140 ms and nothing slides.

## One rule for every capsule

| | At rest, in the notch, in a hover card, in the layer |
|---|---|
| Click | opens it |
| Right click | its main action, the layer's Space |
| Middle click | puts it aside until it changes |
| Scroll | this layer |
| Name and icon | `KINDS` |
| Clock | `m:ss`, and `h:mm:ss` from an hour |

Kept different on purpose: a click on the recording dot stops it (that is all
it does), a click on a minimized window's icon brings that window back, right
click while dictating cancels the take, and dragging a capsule sideways still
puts it aside.

Code: `Live.qml` (state and actions), `liveThings.mjs` (order, steps, release),
`LivePanel`, `LiveCard`, `LiveMarks`, `LiveWheel`, `LiveReach`. Scenes: `live/*`.
