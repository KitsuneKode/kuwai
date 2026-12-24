"""The film's camera. It reads a take drawn larger than the film, moves on springs in the desktop's own coordinates, and lays words into the picture."""
import bisect
import json
import math
import subprocess

from PIL import Image, ImageDraw

from props import type_of

FPS, PAPER = 60, (246, 249, 248)
GRAIN = "format=yuv444p,noise=c0s=2:c0f=t"


def framed(whole, x, y, step, size):
    """`size` film pixels from the source, its corner at x, y, `step` source pixels at a time."""
    box = max(0, x), max(0, y), min(whole.width, x + size[0] * step), min(whole.height, y + size[1] * step)
    return whole.resize(size, Image.BICUBIC, box=box)


class Camera:
    """Critically damped springs towards each target in turn, so it leaves with intent and never stops dead. It has half a second to get going before the cut. A shot that starts at the top edge of the desktop stays there."""

    def __init__(self, world, shape, targets, start, end, drift=0.0):
        self.world, self.shape, self.start = world, shape, start
        ratio, step = shape[1] / shape[0], 1 / (FPS * 4)
        goals = [(at, *self.inside(x, y, wide, ratio), pace) for at, x, y, wide, pace in targets]
        place, speed, lagged, self.path = list(goals[0][1:4]), [0.0] * 3, list(goals[0][1:4]), []
        for n in range(-FPS * 2, int((end - start) * FPS * 4) + 8):
            now = start + n * step
            goal = [g for g in goals if g[0] <= now] or goals[:1]
            pull = 2 * math.pi / goal[-1][4]
            for i in range(3):
                lagged[i] += (goal[-1][i + 1] - lagged[i]) * (1 - math.exp(-step * pull * 2.2))
                speed[i] += (pull * pull * (lagged[i] - place[i]) - 2 * pull * speed[i]) * step
                place[i] += speed[i] * step
            if n >= 0 and n % 4 == 0:
                x, top, wide = place
                wide = math.exp(wide - drift * (now - start))
                x, top, wide = self.inside(x, top + wide * ratio / 2, wide, ratio)
                self.path.append((x, top, math.exp(wide)))

    def inside(self, x, y, wide, ratio):
        most = min(self.world[0], self.world[1] / ratio)
        wide = min(wide, most)
        tall = wide * ratio
        return min(max(x, wide / 2), self.world[0] - wide / 2), min(max(y - tall / 2, 0), self.world[1] - tall), math.log(wide)

    def view(self, n):
        x, top, wide = self.path[min(n, len(self.path) - 1)]
        return x - wide / 2, top, wide


class Take:
    """The frames of one take, each held until the next was drawn."""

    def __init__(self, path):
        self.path = path
        self.report = json.loads(path.with_suffix(".json").read_text())
        self.wide, self.tall = self.report["size"]
        self.scale, self.stamps = self.report["scale"], self.report["stamps"]
        self.world = self.wide / self.scale, self.tall / self.scale
        self.reader, self.at, self.frame, self.shown = None, -1, None, None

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
        if self.at >= want:
            return self.shown
        while self.at < want:
            view = memoryview(self.room)
            while view:
                got = self.reader.stdout.readinto(view)
                if not got:
                    raise RuntimeError(f"{self.path.name} ended at frame {self.at}")
                view = view[got:]
            self.at += 1
        self.shown = Image.frombytes("RGB", (self.wide, self.tall), self.room)
        return self.shown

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
    """A picture laid into the desktop's coordinates, or pinned to the film's own: its corner, its width and where it moves from."""

    def __init__(self, image, x, y, wide, start=-1e9, end=1e9, rise=0.0, over=0.55, pinned=None):
        self.unit, self.edge = wide / image.width, 4
        self.image = Image.new("RGBA", (image.width + 2 * self.edge, image.height + 2 * self.edge), (*PAPER, 0))
        self.image.paste(image.convert("RGBA"), (self.edge, self.edge))
        self.x, self.y, self.start, self.end, self.rise, self.over, self.pinned = x, y, start, end, rise, over, pinned
        self.last = None, None

    def lay(self, frame, view, now):
        if now < self.start or now >= self.end + 0.2:
            return
        inn, out = settle(now - self.start, self.over), 1 - min(1, max(0, (now - self.end) / 0.2))
        solid = (min(1, inn * (1.4 if self.pinned else 5)) if self.start > -1e8 else 1) * out
        self.put(frame, (0, 0, self.pinned) if self.pinned else view, self.x, self.y + self.rise * (1 - inn), solid)

    def put(self, frame, view, x, y, solid):
        zoom = frame.width / view[2]
        step, x0, y0 = 1 / (zoom * self.unit), (x - view[0]) * zoom, (y - view[1]) * zoom
        far = self.image.width - self.edge, self.image.height - self.edge
        a, b = max(0, math.floor(x0)), max(0, math.floor(y0))
        c, d = min(frame.width, math.ceil(x0 + (far[0] - self.edge) / step)), min(frame.height, math.ceil(y0 + (far[1] - self.edge) / step))
        if a >= c or b >= d or solid <= 0:
            return
        box = tuple(self.edge + (at - zero) * step for at, zero in ((a, x0), (b, y0), (c, x0), (d, y0)))
        box = max(0, box[0]), max(0, box[1]), min(self.image.width, box[2]), min(self.image.height, box[3])
        key = tuple(round(n, 2) for n in (a, b, c, d, *box))
        if self.last[0] != key:
            self.last = key, self.image.resize((c - a, d - b), Image.BICUBIC, box=box)
        got = self.last[1]
        cover = got.getchannel("A")
        frame.paste(got, (a, b), cover if solid >= 1 else cover.point([round(n * solid) for n in range(256)]))


def words(line, x, y, size, start, end, weight="SemiBold", tight=-0.035, anchor="l", stagger=0.05, sharp=4, pinned=None):
    """A line of type, one sprite per word, so it arrives in the order you read it."""
    font = type_of(weight, round(size * sharp))
    track, made = size * sharp * tight, []
    whole = font.getlength(line) + track * (len(line) - 1)
    begin = x - {"l": 0, "m": whole / 2, "r": whole}[anchor] / sharp
    done = ""
    for n, word in enumerate(line.split(" ")):
        ahead = font.getlength(done) + track * len(done)
        pad = round(size * sharp * 0.12)
        long = round(font.getlength(word) + track * (len(word) - 1)) + 2 * pad
        room = Image.new("RGBA", (long, round(size * sharp * 1.35)), (*PAPER, 0))
        draw = ImageDraw.Draw(room)
        for i, letter in enumerate(word):
            at = font.getlength(word[:i + 1]) - font.getlength(letter) + track * i
            draw.text((pad + at, size * sharp), letter, font=font, fill=PAPER, anchor="ls")
        made.append(Sprite(room, begin + (ahead - pad) / sharp, y - size, long / sharp, start + n * stagger, end, rise=size * 0.32, pinned=pinned))
        done += word + " "
    return made


def shade(frame, clip, now):
    """The picture gets quieter under the words, and only while they are there."""
    deep = max((settle(now - start, 0.8) * (1 - min(1, max(0, (now - end) / 0.25))) for start, end in clip["shade"]), default=0)
    if deep <= 0:
        return
    top, most = clip["shadow"]
    first = round(frame.height * top)
    fall = [min(1, n / (frame.height - first)) for n in range(frame.height - first)]
    column = Image.new("L", (1, len(fall)))
    column.putdata([round(255 * most * deep * k * k * (3 - 2 * k)) for k in fall])
    frame.paste((0, 0, 0), (0, first, frame.width, frame.height), column.resize((frame.width, len(fall)), Image.NEAREST))


def render(clip, out, size):
    """One clip of the edit to a near-lossless file of its own."""
    wide, tall = size
    takes = clip["takes"]
    camera = Camera(clip["world"], size, clip["camera"], clip["start"], clip["end"], clip.get("drift", 0.0))
    writer = subprocess.Popen(["ffmpeg", "-v", "error", "-y", "-f", "rawvideo", "-pix_fmt", "rgb24", "-s", f"{wide}x{tall}", "-r", str(FPS), "-i", "-",
                               "-vf", GRAIN, "-c:v", "libx264", "-threads", "3", "-preset", "ultrafast", "-qp", "6", str(out)], stdin=subprocess.PIPE)
    count = round((clip["end"] - clip["start"]) * FPS)
    for n in range(count):
        now, view = clip["start"] + n / FPS, camera.view(n)
        frames = []
        for take in takes:
            step = view[2] * take.scale / wide
            frames.append(framed(take.picture(now), view[0] * take.scale, view[1] * take.scale, step, size))
        if "still" in clip:
            step = view[2] * clip["still"].width / clip["world"][0] / wide
            frames.append(framed(clip["still"], view[0] / view[2] * wide * step, view[1] / view[2] * wide * step, step, size))
        frame = clip["mix"](frames, view, now) if clip.get("mix") else frames[0]
        if clip.get("shade"):
            shade(frame, clip, now)
        for sprite in clip.get("sprites", ()):
            sprite.lay(frame, view, now)
        writer.stdin.write(frame.tobytes())
    writer.stdin.close()
    for take in takes:
        take.close()
    if writer.wait():
        raise RuntimeError(f"{out.name} did not render")
    return count
