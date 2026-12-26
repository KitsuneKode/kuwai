"""The rehearsal's rules: what makes a staged frame wrong, measured.

A frame is what tests/ui/rehearse.qml wrote down about one panel in one state
(every text with its box, size and colour; every click target; every scrolling
area) and, when there is one, its picture. `judge` returns the faults a person
would see on it. Two kinds:

  fail   wrong whoever looks: text cut off or on top of other text, text that
         can't be read, text something else is drawn over, a chosen item cut
         at the side of its list, a target too small
         to hit, a panel taller than the island can show, the program's
         insides shown as words.
         With increased contrast on (`strong`) text wants 7:1, large text 4.5:1.
  look   worth a person's eye on the contact sheet, never a verdict alone: a
         large empty band, a little too many type sizes, lopsided insets.

Nothing here knows a panel by name. A rule that needs an exception gets it from
what the frame says about itself (a scene of worst-case data may elide; a
scrolling area may hold more than it shows), not from a list of files.
"""
from __future__ import annotations

import re
from dataclasses import dataclass

MIN_TYPE = 10
MIN_TARGET = 24
READABLE = 4.5
READABLE_LARGE = 3.0
STRONG = 7.0
STRONG_LARGE = 4.5
FAINT = 3.0
INKLESS = 24
ISLAND = (1080, 600)
FADE_REACH = 18

INSIDES = re.compile(r"\bkuwai-[a-z]{3,}\b|\bexit(?:ed)?(?: with| code| status)? \d+\b|\(exit \d+\)|\bundefined\b|\bNaN\b|\[object |\bqs ipc\b")
GAVE_UP = re.compile(r"\b(?:didn'?t|couldn'?t|can'?t|failed|unable)\b", re.I)
MONO_FONT = re.compile(r"mono|courier|consol", re.I)
GLYPH_FONT = re.compile(r"symbols|nerd|icon|material|glyph", re.I)


@dataclass(frozen=True)
class Fault:
    scene: str
    rule: str
    level: str
    what: str
    box: tuple | None

    @property
    def key(self) -> str:
        """How the known list names it. Figures in the remark are written 0:
        "57 min ago" is "58 min ago" a moment later, and a fault is the same
        fault whatever the clock says."""
        return f"{self.scene} | {self.rule} | {re.sub(r'[0-9]+', '0', self.what)}"


def _inter(a, b):
    x, y = max(a[0], b[0]), max(a[1], b[1])
    return (x, y, max(0.0, min(a[0] + a[2], b[0] + b[2]) - x), max(0.0, min(a[1] + a[3], b[1] + b[3]) - y))


def _outside(box, frame, slack=1.5):
    """How far `box` runs out of `frame` on each side: (left, top, right, bottom)."""
    return (max(0.0, frame[0] - box[0] - slack), max(0.0, frame[1] - box[1] - slack),
            max(0.0, box[0] + box[2] - frame[0] - frame[2] - slack), max(0.0, box[1] + box[3] - frame[1] - frame[3] - slack))


def is_glyph(text) -> bool:
    """An icon set as text: an icon font, or nothing but private-use characters."""
    s = text.get("t", "")
    if GLYPH_FONT.search(text.get("family", "")):
        return True
    return bool(s) and all(0xE000 <= ord(c) <= 0xF8FF or ord(c) >= 0xF0000 or c.isspace() for c in s)


def rgba(colour: str):
    """Qt's "#rrggbb" / "#aarrggbb" as (r, g, b, a) in 0–1."""
    c = colour.lstrip("#")
    if len(c) == 8:
        a, c = int(c[:2], 16) / 255, c[2:]
    else:
        a = 1.0
    return (int(c[0:2], 16) / 255, int(c[2:4], 16) / 255, int(c[4:6], 16) / 255, a)


def _lum(rgb):
    def lin(v):
        return v / 12.92 if v <= 0.04045 else ((v + 0.055) / 1.055) ** 2.4
    return 0.2126 * lin(rgb[0]) + 0.7152 * lin(rgb[1]) + 0.0722 * lin(rgb[2])


def contrast(fg, bg) -> float:
    """WCAG contrast ratio of two opaque colours (r, g, b in 0–1)."""
    a, b = _lum(fg), _lum(bg)
    return (max(a, b) + 0.05) / (min(a, b) + 0.05)


def ground(image, box, out=3):
    """The colour a text sits on: the commonest colour in a thin ring just
    outside its box (its own strokes are inside; a neighbour is rarely the
    majority). (r, g, b) in 0–1, or None when the box is off the picture."""
    w, h = image.size
    x0, y0 = int(box[0]) - out, int(box[1]) - out
    x1, y1 = int(box[0] + box[2]) + out, int(box[1] + box[3]) + out
    px = image.load()
    seen = {}
    for y in range(max(0, y0), min(h, y1 + 1)):
        for x in range(max(0, x0), min(w, x1 + 1)):
            if x0 + 2 < x < x1 - 2 and y0 + 2 < y < y1 - 2:
                continue
            p = px[x, y][:3]
            q = (p[0] >> 2, p[1] >> 2, p[2] >> 2)
            n, sr, sg, sb = seen.get(q, (0, 0, 0, 0))
            seen[q] = (n + 1, sr + p[0], sg + p[1], sb + p[2])
    if not seen:
        return None
    n, r, g, b = max(seen.values())
    return (r / n / 255, g / n / 255, b / n / 255)


def _shown(text):
    """The part of a text's drawn box that its clip lets through."""
    return _inter(text["box"], text["clip"]) if text.get("clip") else tuple(text["box"])


def _label(text) -> str:
    s = " ".join(text["t"].split())
    return '"' + (s[:40] + "…" if len(s) > 40 else s) + '"'


def _covered(thing, covers) -> bool:
    """Under a surface that floats over the panel (a menu that says
    `floats: true`): not on the frame as far as the rules go. That surface's
    own texts and targets are judged; what it hides is judged in the scenes
    where nothing floats."""
    mine = thing.get("layer", 0)
    for c in covers:
        if c["layer"] > mine:
            hit = _inter(thing["box"], c["box"])
            if hit[2] > 0.5 and hit[3] > 0.5:
                return True
    return False


def judge(frame: dict, image=None, strong=False) -> list[Fault]:
    scene, scale = frame["id"], float(frame.get("scale", 1) or 1)
    panel = (0.0, 0.0, float(frame["w"]), float(frame["h"]))
    worst = frame.get("kind") == "worst"
    midway = bool(frame.get("midway"))
    moving = bool(frame.get("motion"))
    out: list[Fault] = []

    def add(rule, level, what, box=None):
        out.append(Fault(scene, rule, level, what, tuple(box) if box else None))

    wants = frame.get("wants") or [frame["w"], frame["h"]]
    if wants[1] > ISLAND[1] + 0.5 or wants[0] > ISLAND[0] + 0.5:
        add("too-big", "fail", f"wants {wants[0]:.0f} x {wants[1]:.0f}, the island gives at most {ISLAND[0]} x {ISLAND[1]}")

    covers = frame.get("covers", [])
    texts = [t for t in frame.get("texts", []) if t["box"][2] > 0.5 and t["box"][3] > 0.5 and t.get("op", 1) >= 0.05 and not _covered(t, covers)]
    seen = []
    for t in texts:
        box, glyph = t["box"], is_glyph(t)
        frame_of = t["clip"] or panel
        if t.get("scroll") and t.get("clip"):
            shown = _inter(box, t["clip"])
            if shown[2] <= 0.5 or shown[3] <= 0.5:
                continue
            left, _, right, _ = _outside(box, t["clip"])
            if (left or right) and not (image is not None and _faded_at_side(image, shown, t["clip"], right >= left, scale)):
                add("cut-off", "fail", f"{_label(t)} is cut at the side of its scrolling area by {max(left, right):.0f} px", shown)
        elif moving:
            over = _outside(box, frame_of) if t["clip"] and t.get("op", 1) >= 0.9 and not glyph else (0, 0, 0, 0)
            if max(over) > 1:
                add("cut-moving", "fail", f"{_label(t)} is at full strength and cut {max(over):.0f} px by the shape it sits in while it moves: content leaves before the shape closes and arrives once it fits", _inter(box, panel))
        elif not midway:
            over = _outside(box, frame_of)
            if any(over):
                side = ["left", "top", "right", "bottom"][max(range(4), key=lambda i: over[i])]
                add("cut-off", "fail", f"{_label(t)} runs {max(over):.0f} px past the {side} of {'its clip' if t['clip'] else 'the panel'}", _inter(box, panel))
        if t.get("cut") and not worst and not glyph:
            add("shortened", "fail", f"{_label(t)} is shortened with an ellipsis though its content is ordinary", _shown(t))
        if not t.get("cut") and not t.get("elides") and not t.get("wraps") and t["own"][2] > 0.5 and box[2] > t["own"][2] + 1.5:
            add("spills", "fail", f"{_label(t)} is {box[2] - t['own'][2]:.0f} px wider than the room it was given and neither wraps nor shortens", _shown(t))
        if not glyph and t["size"] < MIN_TYPE * scale - 0.01:
            add("small-type", "fail", f"{_label(t)} is set at {t['size']:g} px (the smallest is {MIN_TYPE * scale:g})", _shown(t))
        if glyph and t.get("drawn") and t["drawn"] != t.get("family"):
            add("missing-font", "fail", f"an icon asks for the font {t['family']} and was drawn in {t['drawn']}: it shows as stray letters or a box", _shown(t))
        if not glyph and not MONO_FONT.search(t.get("family", "")) and INSIDES.search(t["t"]):
            add("insides", "fail", f"{_label(t)} shows the program's insides (a helper's name, an exit status, an empty value)", _shown(t))
        if t.get("op", 1) >= 0.9:
            mine = _shown(t)
            for other, theirs in seen:
                hit = _inter(mine, theirs)
                if hit[2] > 2 and hit[3] > 2:
                    add("on-top", "fail", f"{_label(t)} is drawn over {_label(other)}", hit)
            seen.append((t, mine))
        if image is not None and not glyph and not midway and not _in_fade(t):
            bg = ground(image, _shown(t), 2 if "MarkTile>" in t.get("path", "") else 3)
            if bg is not None:
                r, g, b, a = rgba(t["color"])
                a *= t.get("op", 1)
                fg = (r * a + bg[0] * (1 - a), g * a + bg[1] * (1 - a), b * a + bg[2] * (1 - a))
                ratio = contrast(fg, bg)
                large = t["size"] >= 24 * scale or (t["size"] >= 18.66 * scale and t.get("weight", 400) >= 600)
                need = READABLE_LARGE if large else READABLE
                if ratio < FAINT:
                    add("unreadable", "fail", f"{_label(t)} has {ratio:.1f}:1 against what is under it", _shown(t))
                elif not strong and ratio < need and t.get("on", True):
                    add("faint", "look", f"{_label(t)} has {ratio:.1f}:1 against what is under it (text wants {need:g}:1)", _shown(t))
                elif strong and ratio < (STRONG_LARGE if large else STRONG) - 0.05 and t.get("on", True):
                    add("not-strong", "fail", f"{_label(t)} has {ratio:.1f}:1 with increased contrast (it wants {STRONG_LARGE if large else STRONG:g}:1)", _shown(t))
                elif ratio >= need and t["t"].strip() and _inkless(image, t, bg):
                    add("hidden", "fail", f"{_label(t)} is set to show, but none of it is on the picture: something is drawn over it", _shown(t))

    for g in frame.get("targets", []):
        if _covered(g, covers):
            continue
        box = _inter(g["box"], g["clip"]) if g.get("clip") else tuple(g["box"])
        if box[2] <= 0.5 or box[3] <= 0.5:
            continue
        if g.get("scroll") and box[2] * box[3] < g["box"][2] * g["box"][3] - 1:
            continue
        if g.get("edge") and box[1] <= 0.5 and box[2] >= MIN_TARGET - 0.5:
            continue
        if min(box[2], box[3]) < MIN_TARGET - 0.5:
            add("small-target", "fail", f"a click target is {box[2]:.0f} x {box[3]:.0f} px (the smallest is {MIN_TARGET})", box)

    for c in frame.get("chosen", []):
        if not (c.get("scroll") and c.get("clip")) or midway:
            continue
        sides = ["left", "top", "right", "bottom"]
        over = _outside(c["box"], c["clip"])
        if any(over):
            side = sides[max(range(4), key=lambda i: over[i])]
            add("chosen-cut", "fail", f"the chosen item runs {max(over):.0f} px past the {side} of its scrolling area: what is chosen is always shown whole", _inter(c["box"], c["clip"]))
            continue
        reach = FADE_REACH * scale
        b, k = c["box"], c["clip"]
        into = [k[0] + reach - b[0], k[1] + reach - b[1], b[0] + b[2] - (k[0] + k[2] - reach), b[1] + b[3] - (k[1] + k[3] - reach)]
        faded = [i for i, on in enumerate(c.get("fades") or []) if on and into[i] > 1.5]
        if faded:
            side = sides[max(faded, key=lambda i: into[i])]
            add("chosen-cut", "fail", f"the chosen item reaches {into[sides.index(side)]:.0f} px into the fade at the {side} of its list, where more lies: its edge and ring fade out and it reads as cut", _inter(c["box"], c["clip"]))

    shaders = frame.get("shaders", [])
    for sh in shaders:
        if sh.get("status") == "error":
            add("shader", "fail", f"a shader did not compile ({sh.get('path', '')}): {sh.get('log', '')[:120]}")
    if frame.get("needsShader") and not shaders:
        add("shader", "fail", "the scene's shader is not on the frame: nothing showed it")

    scrims = frame.get("scrims", [])
    for sc in scrims:
        if any(abs(a - b) > 0.5 for a, b in zip(sc, panel)):
            add("scrim", "fail", f"the dim behind a dialog covers {sc[0]:.0f},{sc[1]:.0f} {sc[2]:.0f} x {sc[3]:.0f}; the panel is {panel[2]:.0f} x {panel[3]:.0f}", _inter(sc, panel))
    if frame.get("dialog") and not scrims:
        add("scrim", "fail", "a dialog is open and nothing behind it is dimmed")

    words = [t for t in texts if not is_glyph(t)]
    said = sum(len(t["t"].split()) for t in words)
    if said < 3 and not frame.get("wordless") and not midway:
        add("says-nothing", "fail", "the panel has %s on it: an empty state says what is missing and what to do" % ("no words" if not said else f"{said} word{'s' if said > 1 else ''}"))
    if frame.get("waiting") and any(GAVE_UP.search(t["t"]) for t in words):
        add("waits-forever", "fail", "loading placeholders are still shown beside a message that the loading failed")

    sizes = sorted({t["size"] for t in texts if not is_glyph(t)})
    if len(sizes) > 6:
        add("many-sizes", "look", "type is set in %d sizes (%s px)" % (len(sizes), ", ".join(f"{s:g}" for s in sizes)))

    if image is not None and (image.size[0] < 3 or image.size[1] < 3):
        add("not-drawn", "fail", "the surface was never drawn: the frame is %dx%d px" % image.size)
    elif image is not None:
        out.extend(_cut_rows(frame, texts, image))
        out.extend(_look_at(frame, image))
    return out


def _faded_at_side(image, shown, clip, right: bool, scale: float) -> bool:
    """A shelf that scrolls sideways fades its cards out where more lies that way
    (components/ScrollFade, horizontal): a card cut at that side is nearly gone
    where it meets the edge. Read off the picture, as cut-row reads a list's foot."""
    w, h = image.size
    px = image.load()
    ground = tuple(v / 255 for v in px[w // 2, 2][:3])
    band = max(2, int(8 * scale))
    edge = clip[0] + clip[2] if right else clip[0]
    x0 = int(max(shown[0], edge - band)) if right else int(max(shown[0], edge))
    x1 = int(min(shown[0] + shown[2], edge)) if right else int(min(shown[0] + shown[2], edge + band))
    y0, y1 = max(0, int(shown[1])), min(h, int(shown[1] + shown[3]))
    strongest = 1.0
    for y in range(y0, y1):
        for x in range(max(0, x0), min(w, x1)):
            strongest = max(strongest, contrast(tuple(v / 255 for v in px[x, y][:3]), ground))
    return strongest < FAINT


def _in_fade(text) -> bool:
    """In a scrolling list's edge band, where ScrollFade thins what is drawn
    on purpose (more lies that way): neither its contrast nor its ink can be
    read off the picture there."""
    clip = text.get("clip")
    if not (text.get("scroll") and clip):
        return False
    x, y, bw, bh = _shown(text)
    reach = 40 * float(text.get("scale", 1) or 1)
    more = text.get("more")
    if more:
        return bool((more[0] and x < more[2] + reach) or (more[1] and x + bw > more[2] + more[3] - reach))
    return y < clip[1] + reach or y + bh > clip[1] + clip[3] - reach


def _inkless(image, text, bg) -> bool:
    """A text that should read (its colour stands off its ground) but leaves
    no stroke inside its box: something opaque covers it. The black mask that
    UpdatesPanel showed over its whole list passed every other rule (white
    against the black it read as 21:1). Only a text wholly on the picture and
    not near a scrolling edge (where ScrollFade may thin it) is judged."""
    w, h = image.size
    x, y, bw, bh = _shown(text)
    if bw < 4 or bh < 4 or x < 0 or y < 0 or x + bw > w or y + bh > h:
        return False
    if _in_fade(text):
        return False
    px = image.load()
    ground = tuple(round(v * 255) for v in bg)
    for yy in range(int(y) + 1, int(y + bh) - 1):
        for xx in range(int(x) + 1, int(x + bw) - 1):
            p = px[xx, yy]
            if abs(p[0] - ground[0]) + abs(p[1] - ground[1]) + abs(p[2] - ground[2]) >= INKLESS:
                return False
    return True


def _past_corner(x, y, w, h, r=28) -> bool:
    """Outside the panel's rounded corner, where the wallpaper shows."""
    dx, dy = max(r - x, x - (w - 1 - r), 0), max(r - y, y - (h - 1 - r), 0)
    return dx * dx + dy * dy > r * r


def _cut_rows(frame, texts, image) -> list[Fault]:
    """A scrolling list that ends on a line of text cut through its middle,
    still at full strength: it reads as broken. A list with more below fades
    into its panel (components/ScrollFade), so the cut line is nearly gone
    where it meets the edge. One fault per list edge."""
    w, h = image.size
    px = image.load()
    base = px[w // 2, 2][:3]
    ground = tuple(v / 255 for v in base)
    seen, out = set(), []
    for t in texts:
        clip = t.get("clip")
        if not (t.get("scroll") and clip) or is_glyph(t):
            continue
        box = list(t["box"])
        at_foot = box[1] + box[3] > clip[1] + clip[3]
        lines = max(1, int(t.get("lines", 1) or 1))
        if lines > 1:
            lh = box[3] / lines
            edge_y = clip[1] + clip[3] if at_foot else clip[1]
            k = min(lines - 1, max(0, int((edge_y - box[1]) // lh)))
            box = [box[0], box[1] + k * lh, box[2], lh]
        top, foot = max(box[1], clip[1]), min(box[1] + box[3], clip[1] + clip[3])
        shown = foot - top
        if shown < 3 or shown > box[3] * 0.8:
            continue
        edge = (round(clip[0]), round(clip[1] + (clip[3] if at_foot else 0)))
        if edge in seen:
            continue
        x0, x1 = max(0, int(max(box[0], clip[0]))), min(w, int(min(box[0] + box[2], clip[0] + clip[2])))
        y0, y1 = max(0, int(top)), min(h, int(foot))
        strongest = 1.0
        for y in range(y0, y1):
            for x in range(x0, x1):
                if _past_corner(x, y, w, h):
                    continue
                strongest = max(strongest, contrast(tuple(v / 255 for v in px[x, y][:3]), ground))
        if strongest >= FAINT:
            seen.add(edge)
            out.append(Fault(frame["id"], "cut-row", "fail",
                             f"{_label(t)} is cut through at the {'foot' if at_foot else 'top'} of its list at full strength: a list with more that way fades into the panel",
                             (x0, y0, x1 - x0, y1 - y0)))
    return out


def _look_at(frame, image) -> list[Fault]:
    """What only the picture shows: a large band of nothing, lopsided insets."""
    scene, w, h = frame["id"], image.size[0], image.size[1]
    px = image.load()
    base = px[w // 2, 2][:3]

    def bare(p):
        return abs(p[0] - base[0]) + abs(p[1] - base[1]) + abs(p[2] - base[2]) < 12

    rows = [all(bare(px[x, y]) for x in range(12, w - 12, 3)) for y in range(h)]
    out, best, start = [], (0, 0), None
    for y, empty in enumerate(rows + [False]):
        if empty and start is None:
            start = y
        elif not empty and start is not None:
            if y - start > best[0]:
                best = (y - start, start)
            start = None
    drawn = [y for y, empty in enumerate(rows) if not empty]
    if drawn and best[0] >= 96 and best[0] > 0.3 * h and drawn[0] < best[1] < drawn[-1]:
        out.append(Fault(scene, "empty-band", "look", f"{best[0]} px of nothing between what is drawn above and below", (12, best[1], w - 24, best[0])))
    elif drawn and best[0] >= 96 and best[0] > 0.3 * h:
        out.append(Fault(scene, "empty-band", "look", f"{best[0]} px of nothing at the {'top' if best[1] < drawn[0] else 'foot'} of the panel", (12, best[1], w - 24, best[0])))
    cols = [x for x in range(w) if not all(bare(px[x, y]) for y in range(12, h - 12, 3))]
    if cols:
        left, right = cols[0], w - 1 - cols[-1]
        if abs(left - right) > 6 and min(left, right) < 48:
            out.append(Fault(scene, "lopsided", "look", f"content starts {left} px from the left edge and ends {right} px from the right", None))
    return out
