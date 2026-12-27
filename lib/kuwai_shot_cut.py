"""A screenshot in the screen's own pixels.

    kuwai-shot-cut region "X,Y WxH" FILE
    kuwai-shot-cut screen NAME FILE
    kuwai-shot-cut all FILE
    kuwai-shot-cut window ID FILE

grim draws a region onto a canvas of its own size, so on a screen at 4/3 it blurs the
picture and drops the last part of a pixel. This takes each screen whole and cuts it.
"""
from __future__ import annotations

import io
import json
import math
import os
import re
import subprocess
import sys
from dataclasses import dataclass

EPS = 1e-3
GEOMETRY = re.compile(r"(-?\d+(?:\.\d+)?),(-?\d+(?:\.\d+)?) (\d+(?:\.\d+)?)x(\d+(?:\.\d+)?)")
WINDOW_ID = re.compile(r"[0-9a-f]{1,32}")


class CutError(RuntimeError):
    pass


@dataclass(frozen=True)
class Screen:
    name: str
    x: float
    y: float
    w: float
    h: float
    pw: int
    ph: int

    @property
    def scale(self):
        return max(self.pw / self.w, self.ph / self.h)


@dataclass(frozen=True)
class Part:
    screen: Screen
    source: tuple
    dest: tuple


def screens_of(monitors):
    out = []
    for m in monitors if isinstance(monitors, list) else []:
        try:
            pw, ph, scale = int(m["width"]), int(m["height"]), float(m["scale"])
            if m.get("disabled") or m.get("mirrorOf", "none") not in ("none", "", None) or pw < 1 or ph < 1 or scale <= 0:
                continue
            if int(m.get("transform") or 0) % 2:
                pw, ph = ph, pw
            out.append(Screen(str(m["name"]), float(m["x"]), float(m["y"]), _size(pw, scale), _size(ph, scale), pw, ph))
        except (KeyError, TypeError, ValueError):
            continue
    return out


def _size(pixels, scale):
    logical = pixels / scale
    return float(round(logical)) if abs(logical - round(logical)) < 0.01 else logical


def _low(v):
    return round(v) if abs(v - round(v)) < EPS else math.floor(v)


def _high(v):
    return round(v) if abs(v - round(v)) < EPS else math.ceil(v)


def plan(screens, box):
    """The canvas size and what each screen gives to it. One screen is cut exactly;
    across screens the sharpest one decides and neighbours share their edges."""
    x, y, w, h = box
    touched = []
    for s in screens:
        left, top = max(x, s.x), max(y, s.y)
        right, bottom = min(x + w, s.x + s.w), min(y + h, s.y + s.h)
        if right - left > EPS and bottom - top > EPS:
            touched.append((s, left, top, right, bottom))
    if not touched:
        raise CutError("the region is on no screen")
    if len(touched) == 1:
        s, left, top, right, bottom = touched[0]
        kx, ky = s.pw / s.w, s.ph / s.h
        x0, y0 = max(0, _low((left - s.x) * kx)), max(0, _low((top - s.y) * ky))
        x1, y1 = min(s.pw, _high((right - s.x) * kx)), min(s.ph, _high((bottom - s.y) * ky))
        return (x1 - x0, y1 - y0), [Part(s, (x0, y0, x1, y1), (0, 0, x1 - x0, y1 - y0))]
    left, top = min(t[1] for t in touched), min(t[2] for t in touched)
    right, bottom = max(t[3] for t in touched), max(t[4] for t in touched)
    anchor = max((t[0] for t in touched), key=lambda s: s.scale)
    k = anchor.scale

    def axis(origin, span, start, end):
        first = (_low if start >= origin else round)((start - origin) * k)
        last = (_high if end <= origin + span else round)((end - origin) * k)

        def edge(v):
            if v == start:
                return 0
            if v == end:
                return last - first
            return round((v - origin) * k) - first

        return edge

    dx = axis(anchor.x, anchor.w, left, right)
    dy = axis(anchor.y, anchor.h, top, bottom)
    parts = []
    for s, a, b, c, d in touched:
        dest = (dx(a), dy(b), dx(c), dy(d))
        kx, ky = s.pw / s.w, s.ph / s.h
        source = ((a - s.x) * kx, (b - s.y) * ky, (c - s.x) * kx, (d - s.y) * ky)
        if s.scale > k - EPS:
            px, py = _low(source[0]), _low(source[1])
            px, py = min(px, s.pw - (dest[2] - dest[0])), min(py, s.ph - (dest[3] - dest[1]))
            source = (max(0, px), max(0, py), max(0, px) + dest[2] - dest[0], max(0, py) + dest[3] - dest[1])
        parts.append(Part(s, source, dest))
    return (dx(right), dy(bottom)), parts


def grim_scale(screen):
    return screen.scale * (1 + 1e-9)


def _grim(args):
    r = subprocess.run(["grim", "-t", "ppm", *args, "-"], stdin=subprocess.DEVNULL, capture_output=True, timeout=10)
    if r.returncode or not r.stdout:
        raise CutError("grim took no picture")
    from PIL import Image
    return Image.open(io.BytesIO(r.stdout)).convert("RGB")


def whole(screen):
    image = _grim(["-s", repr(grim_scale(screen)), "-o", screen.name])
    if image.width < screen.pw or image.height < screen.ph:
        raise CutError("the picture is smaller than the screen")
    return image.crop((0, 0, screen.pw, screen.ph)) if image.size != (screen.pw, screen.ph) else image


def cut(screens, box, take=whole):
    from PIL import Image
    size, parts = plan(screens, box)
    if len(parts) == 1:
        return take(parts[0].screen).crop(parts[0].source)
    canvas = Image.new("RGBA", size, (0, 0, 0, 0))
    for part in parts:
        picture, source, dest = take(part.screen), part.source, part.dest
        wide, high = dest[2] - dest[0], dest[3] - dest[1]
        if wide < 1 or high < 1:
            continue
        if source[2] - source[0] == wide and source[3] - source[1] == high:
            piece = picture.crop(source)
        else:
            piece = picture.resize((wide, high), Image.LANCZOS, box=source)
        canvas.paste(piece, (dest[0], dest[1]))
    return canvas


def extent(screens):
    if not screens:
        raise CutError("no screen")
    left, top = min(s.x for s in screens), min(s.y for s in screens)
    return left, top, max(s.x + s.w for s in screens) - left, max(s.y + s.h for s in screens) - top


def monitors():
    r = subprocess.run(["hyprctl", "-j", "monitors"], stdin=subprocess.DEVNULL, capture_output=True, text=True, timeout=5)
    try:
        return screens_of(json.loads(r.stdout))
    except ValueError as exc:
        raise CutError("no answer about the screens") from exc


def picture(kind, what):
    if kind == "window":
        if not WINDOW_ID.fullmatch(what):
            raise CutError("no such window")
        return _grim(["-T", what])
    found = monitors()
    if kind == "all":
        return cut(found, extent(found))
    if kind == "screen":
        one = next((s for s in found if s.name == what), None)
        if one is None:
            raise CutError("no such screen")
        return whole(one)
    m = GEOMETRY.fullmatch(what)
    if not m:
        raise CutError("not a region")
    return cut(found, tuple(float(v) for v in m.groups()))


def plain(kind, what, path):
    where = {"region": ["-g", what], "screen": ["-o", what], "all": [], "window": ["-T", what]}[kind]
    os.execvp("grim", ["grim", *where, path])


def main(argv):
    if len(argv) == 2 and argv[0] == "all":
        kind, what, path = "all", "", argv[1]
    elif len(argv) == 3 and argv[0] in ("region", "screen", "window"):
        kind, what, path = argv
    else:
        print(__doc__.strip(), file=sys.stderr)
        return 2
    try:
        picture(kind, what).save(path, format="PNG", compress_level=1)
        return 0
    except (CutError, ImportError, OSError, ValueError, subprocess.SubprocessError):
        plain(kind, what, path)
    return 1
