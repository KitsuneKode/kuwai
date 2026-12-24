"""The film's camera. It reads a take drawn larger than the film, moves on springs in the desktop's own coordinates, and lays words into the picture."""
import bisect
import json
import math
import subprocess

import numpy as np
from PIL import Image, ImageDraw
from scipy.sparse import csr_matrix

from props import type_of

FPS, STRIP = 60, 48
INK, PAPER = np.array([0.055, 0.118, 0.110], np.float32), np.array([0.965, 0.976, 0.972], np.float32)


def bend(x):
    """Catmull-Rom: sharp enough for type, no halo to speak of."""
    x = np.abs(x)
    return np.where(x < 1, 1.5 * x ** 3 - 2.5 * x ** 2 + 1, np.where(x < 2, -0.5 * x ** 3 + 2.5 * x ** 2 - 4 * x + 2, 0))


def taps(start, step, count, limit, edge=True):
    """Which source rows make each film row when the picture is read from `start`, `step` source pixels at a time."""
    wide = max(1.0, step)
    middle = start + (np.arange(count) + 0.5) * step - 0.5
    reach = math.ceil(2 * wide)
    first = np.floor(middle).astype(np.int64) - reach + 1
    index = first[:, None] + np.arange(2 * reach)
    weight = bend((index - middle[:, None]) / wide)
    weight /= weight.sum(1, keepdims=True)
    if edge:
        index = np.clip(index, 0, limit - 1)
    else:
        weight = np.where((index < 0) | (index >= limit), 0, weight)
        index = np.clip(index, 0, limit - 1)
    low, high = int(index.min()), int(index.max()) + 1
    rows = np.repeat(np.arange(count), 2 * reach)
    return csr_matrix((weight.ravel().astype(np.float32), (rows, (index - low).ravel())), shape=(count, high - low)), low, high


def sample(picture, x, y, step, size, edge=True):
    """`size` film pixels from the source, its corner at x, y."""
    wide, tall = size
    across, left, right = taps(x, step, wide, picture.shape[1], edge)
    deep, out = picture.shape[2], np.empty((tall, wide, picture.shape[2]), np.float32)
    for first in range(0, tall, STRIP):
        rows = min(STRIP, tall - first)
        down, top, bottom = taps(y + first * step, step, rows, picture.shape[0], edge)
        part = picture[top:bottom, left:right].astype(np.float32)
        lines = (down @ part.reshape(part.shape[0], -1)).reshape(rows, -1, deep)
        turned = lines.transpose(1, 0, 2).reshape(part.shape[1], -1)
        out[first:first + rows] = (across @ turned).reshape(wide, rows, deep).transpose(1, 0, 2)
    return out


def framed(picture, x, y, step, size):
    """The same look for a whole frame of a take, on PIL's own Catmull-Rom, which is many times faster."""
    tall, wide = picture.shape[:2]
    box = max(0, x), max(0, y), min(wide, x + size[0] * step), min(tall, y + size[1] * step)
    whole = Image.frombuffer("RGB", (wide, tall), picture, "raw", "RGB", 0, 1)
    return np.asarray(whole.resize(size, Image.BICUBIC, box=box), np.float32).copy()


class Camera:
    """Critically damped springs towards each target in turn, so it leaves with intent and never stops dead. It has half a second to get going before the cut."""

    def __init__(self, world, shape, targets, start, end, drift=0.0):
        self.world, self.shape, self.start = world, shape, start
        ratio, step = shape[1] / shape[0], 1 / (FPS * 4)
        goals = [(at, *self.inside(x, y, wide, ratio), pace) for at, x, y, wide, pace in targets]
        place, speed = np.array(goals[0][1:4]), np.zeros(3)
        lagged, self.path = place.copy(), []
        for n in range(-FPS * 2, int((end - start) * FPS * 4) + 8):
            now = start + n * step
            goal = [g for g in goals if g[0] <= now] or goals[:1]
            pull = 2 * math.pi / goal[-1][4]
            lagged += (np.array(goal[-1][1:4]) - lagged) * (1 - math.exp(-step * pull * 2.2))
            speed += (pull * pull * (lagged - place) - 2 * pull * speed) * step
            place = place + speed * step
            if n >= 0 and n % 4 == 0:
                x, y, wide = place
                wide = math.exp(wide - drift * (now - start))
                x, y, wide = self.inside(x, y, wide, ratio)
                self.path.append((x, y, math.exp(wide)))
        self.ratio = ratio

    def inside(self, x, y, wide, ratio):
        most = min(self.world[0], self.world[1] / ratio)
        wide = min(wide, most)
        tall = wide * ratio
        return (min(max(x, wide / 2), self.world[0] - wide / 2), min(max(y, tall / 2), self.world[1] - tall / 2), math.log(wide))

    def view(self, n):
        x, y, wide = self.path[min(n, len(self.path) - 1)]
        return x - wide / 2, y - wide * self.ratio / 2, wide


class Take:
    """The frames of one take, each held until the next was drawn."""

    def __init__(self, path):
        self.path = path
        self.report = json.loads(path.with_suffix(".json").read_text())
        self.wide, self.tall = self.report["size"]
        self.scale, self.stamps = self.report["scale"], self.report["stamps"]
        self.world = self.wide / self.scale, self.tall / self.scale
        self.reader, self.at, self.frame = None, -1, None

    def when(self, moment):
        """12.5, "asked" or "asked+0.4"."""
        if not isinstance(moment, str):
            return moment
        name, sign, more = moment.partition("+") if "+" in moment else moment.partition("-")
        return self.report["marks"][name] + (float(sign + more) if more else 0)

    def picture(self, now):
        want = max(0, bisect.bisect_right(self.stamps, now + 0.5 / FPS) - 1)
        if self.reader is None:
            self.reader = subprocess.Popen(["ffmpeg", "-v", "error", "-threads", "2", "-i", self.path, "-f", "rawvideo", "-pix_fmt", "rgb24", "-"],
                                           stdout=subprocess.PIPE, bufsize=0)
            self.room = bytearray(self.wide * self.tall * 3)
        while self.at < want:
            view = memoryview(self.room)
            while view:
                got = self.reader.stdout.readinto(view)
                if not got:
                    raise RuntimeError(f"{self.path.name} ended at frame {self.at}")
                view = view[got:]
            self.at += 1
        return np.frombuffer(self.room, np.uint8).reshape(self.tall, self.wide, 3)

    def close(self):
        if self.reader:
            self.reader.stdout.close()
            self.reader.wait()


def settle(t, over=0.55):
    """A spring that has just been let go: 0 at the start, 1 once at rest."""
    if t <= 0:
        return 0.0
    k = 2 * math.pi * t / over
    return 1 - (1 + k) * math.exp(-k)


class Sprite:
    """A picture laid into the desktop's coordinates: its corner, its width, how solid it is and where it moves from."""

    def __init__(self, image, x, y, wide, start=-1e9, end=1e9, rise=0.0, over=0.55, inked=False, line=None, pinned=None):
        room = np.asarray(image.convert("RGBA"), np.float32) / 255
        self.x, self.y, self.wide, self.start, self.end, self.rise, self.over = x, y, wide, start, end, rise, over
        self.inked, self.line, self.pinned = inked, line, pinned
        self.pixels = room[..., 3:] if inked else np.concatenate([room[..., :3] * room[..., 3:], room[..., 3:]], 2)
        self.unit = wide / image.width

    def lay(self, frame, view, now):
        if now < self.start or now >= self.end + 0.2:
            return
        view = (0, 0, self.pinned) if self.pinned else view
        inn = settle(now - self.start, self.over)
        out = 1 - min(1, max(0, (now - self.end) / 0.2))
        self.put(frame, view, self.x, self.y + self.rise * (1 - inn), min(1, inn * (1.4 if self.inked else 5)) * out if self.start > -1e8 else out)

    def ground(self, frame, view):
        """How bright the picture is where this word will stand."""
        left, top, wide = (0, 0, self.pinned) if self.pinned else view
        zoom = frame.shape[1] / wide
        a, b = max(0, int((self.x - left) * zoom)), max(0, int((self.y - top) * zoom))
        part = frame[b:b + max(1, int(self.pixels.shape[0] * self.unit * zoom)):8, a:a + max(1, int(self.wide * zoom)):8]
        return part.mean() / 255 if part.size else None

    def put(self, frame, view, x, y, alpha):
        left, top, wide = view
        tall_px, wide_px = frame.shape[:2]
        zoom = wide_px / wide
        x0, y0 = (x - left) * zoom, (y - top) * zoom
        x1, y1 = x0 + self.pixels.shape[1] * self.unit * zoom, y0 + self.pixels.shape[0] * self.unit * zoom
        a, b, c, d = max(0, math.floor(x0)), max(0, math.floor(y0)), min(wide_px, math.ceil(x1)), min(tall_px, math.ceil(y1))
        if a >= c or b >= d or alpha <= 0:
            return
        step = 1 / (zoom * self.unit)
        got = sample(self.pixels, (a - x0) * step, (b - y0) * step, step, (c - a, d - b), edge=False)
        under = frame[b:d, a:c]
        if self.inked:
            colour = (INK * self.line["ink"] + PAPER * (1 - self.line["ink"])) * 255
            cover = np.clip(got, 0, 1) * alpha
            under += (colour - under) * cover
        else:
            cover = np.clip(got[..., 3:], 0, 1) * alpha
            under *= 1 - cover
            under += np.clip(got[..., :3], 0, 1) * 255 * alpha


def words(line, x, y, size, start, end, weight="SemiBold", tight=-0.035, anchor="l", stagger=0.05, sharp=4, pinned=None):
    """A line of type, one sprite per word, so it arrives in the order you read it."""
    font = type_of(weight, round(size * sharp))
    track, made, shared = size * sharp * tight, [], {}
    whole = font.getlength(line) + track * (len(line) - 1)
    begin = x - {"l": 0, "m": whole / 2, "r": whole}[anchor] / sharp
    done = ""
    for n, word in enumerate(line.split(" ")):
        ahead = font.getlength(done) + track * len(done)
        pad = round(size * sharp * 0.12)
        long = round(font.getlength(word) + track * (len(word) - 1)) + 2 * pad
        room = Image.new("RGBA", (long, round(size * sharp * 1.35)), (255, 255, 255, 0))
        draw = ImageDraw.Draw(room)
        for i, letter in enumerate(word):
            at = font.getlength(word[:i + 1]) - font.getlength(letter) + track * i
            draw.text((pad + at, size * sharp), letter, font=font, fill="white", anchor="ls")
        made.append(Sprite(room, begin + (ahead - pad) / sharp, y - size, long / sharp, start + n * stagger, end, rise=size * 0.32, inked=True, line=shared, pinned=pinned))
        done += word + " "
    return made


def shade(frame, clip, now):
    """The picture gets quieter under the words, and only while they are there."""
    deep = max((settle(now - start, 0.8) * (1 - min(1, max(0, (now - end) / 0.25))) for start, end in clip["shade"]), default=0)
    if deep > 0:
        tall, (top, most) = frame.shape[0], clip["shadow"]
        fall = np.clip((np.arange(tall) / tall - top) / (1 - top), 0, 1)
        frame *= (1 - most * deep * (fall * fall * (3 - 2 * fall)) ** 0.7).astype(np.float32)[:, None, None]


def choose_ink(sprites, frame, view):
    """Dark type on a bright lake, light type at night. A whole line turns together."""
    lines = {}
    for sprite in sprites:
        if sprite.inked and (seen := sprite.ground(frame, view)) is not None:
            lines.setdefault(id(sprite.line), (sprite.line, []))[1].append(seen)
    for line, seen in lines.values():
        want = 1.0 if not any(s.pinned for s in sprites) and sum(seen) / len(seen) > 0.34 else 0.0
        line["ink"] = line["ink"] + (want - line["ink"]) * 0.3 if "ink" in line else want
    for sprite in sprites:
        if sprite.inked:
            sprite.line.setdefault("ink", 1.0)


def render(clip, out, size):
    """One clip of the edit to a near-lossless file of its own."""
    wide, tall = size
    takes = clip["takes"]
    camera = Camera(clip["world"], size, clip["camera"], clip["start"], clip["end"], clip.get("drift", 0.0))
    writer = subprocess.Popen(["ffmpeg", "-v", "error", "-y", "-f", "rawvideo", "-pix_fmt", "rgb24", "-s", f"{wide}x{tall}", "-r", str(FPS), "-i", "-",
                               "-c:v", "libx264", "-threads", "2", "-preset", "ultrafast", "-qp", "6", "-pix_fmt", "yuv444p", str(out)], stdin=subprocess.PIPE)
    count = round((clip["end"] - clip["start"]) * FPS)
    grain = (np.random.default_rng(7).random((tall, wide, 1), np.float32) - 0.5)
    for n in range(count):
        now, view = clip["start"] + n / FPS, camera.view(n)
        frames = []
        for take in takes:
            step = view[2] * take.scale / wide
            frames.append(framed(take.picture(now), view[0] * take.scale, view[1] * take.scale, step, size))
        if "still" in clip:
            step = view[2] * clip["still"].shape[1] / clip["world"][0] / wide
            frames.append(framed(clip["still"], view[0] / view[2] * wide * step, view[1] / view[2] * wide * step, step, size))
        frame = clip["mix"](frames, view, now) if clip.get("mix") else frames[0]
        if clip.get("shade"):
            shade(frame, clip, now)
        choose_ink(clip.get("sprites", ()), frame, view)
        for sprite in clip.get("sprites", ()):
            sprite.lay(frame, view, now)
        writer.stdin.write(np.clip(frame + grain + 0.5, 0, 255).astype(np.uint8).tobytes())
    writer.stdin.close()
    for take in takes:
        take.close()
    if writer.wait():
        raise RuntimeError(f"{out.name} did not render")
    return count
