"""The edit: every clip in order, where the camera goes and what the words say. Times are the take's own, or a thing that happened in it."""
import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageOps

import stage
from lens import FPS, Sprite, Take, settle, words
from props import mark, rounded

WIDE = [
    dict(take="hook", start=0.30, end="done+0.6", drift=0.012,
         sounds=[("dot", "asked+0.02", 1, 0.42), ("open", "open", 0.9, 0.45), ("hold", "hold", 1, 0.55)], chord=(["D3", "A3", "E4", "F#4"], 800, [(2.0, "A4"), (3.9, "F#4")]),
         camera=[(0, 346, 84, 318, 1.2), ("open-0.15", 384, 130, 560, 1.0), ("hold-0.45", 474, 152, 300, 0.95)],
         words=[("Claude wants to run", 206, 104, 27, "asked+0.02", "open-0.55"), ("rm -rf dist", 206, 146, 40, "asked+0.3", "open-0.55", "Mono-Medium")]),
    dict(take="build", start="done+0.3", end="typed+0.7", drift=0.006,
         sounds=[("shut", "shut", 0.8, 0.5)], typed=True,
         chord=(["B2", "F#3", "D4", "A4"], 1000, [(0.9, "D5"), (2.3, "F#4"), (3.1, "A4")]),
         camera=[(0, 650, 330, 1130, 1.2), ("shut-0.1", 440, 346, 880, 1.7)],
         words=[("You never left", 72, 180, 66, "shut+0.28", 99), ("your note.", 72, 252, 66, "shut+0.43", 99)]),
    dict(take="three", start=0.25, end="again+1.15", drift=0.004,
         sounds=[("dot", "asked+0.02", 0.9, 0.3), ("jump", "jump", 1, 0.3), ("press", "answer", 0.7, 0.35), ("dot", "next+0.02", 0.8, 0.7), ("jump", "again", 1, 0.7)],
         chord=(["G2", "D3", "B3", "F#4"], 1100, [(0.3, "B4"), (2.4, "D5"), (4.4, "A4")]),
         camera=[(0, 640, 330, 1266, 1.2), ("jump+0.02", 338, 362, 676, 1.0), ("again+0.02", 980, 370, 600, 1.0)],
         words=[("Three agents.", 448, 146, 68, 0.35, "jump+0.15"), ("One needs you.", 448, 222, 68, "asked+0.12", "jump+0.15"),
                ("One key takes you there.", 40, 234, 40, "jump+0.35", "again+0.25")]),
    dict(take="deny", start=0.2, end="press+1.2", drift=0.01,
         sounds=[("no", "press", 1, 0.5)], chord=(["E3", "B3", "D4", "G4"], 800, [(0.4, "B4")]),
         camera=[(0, 384, 166, 590, 1.2), ("press-0.3", 408, 152, 470, 1.1)],
         words=[("You can", 166, 272, 42, 0.3, "press-0.05"), ("say no.", 166, 316, 42, 0.42, "press-0.05")]),
    dict(take="phone", start=0.36, end="trust+0.85", drift=0.012,
         sounds=[("lift", "grab+0.1", 1, 0.3), ("carry", "grab+0.4", 1, 0.4), ("open", "notch-0.1", 0.6, 0.5), ("drop", "drop", 1, 0.45), ("press", "trust", 0.8, 0.42)],
         chord=(["D3", "A3", "E4", "F#4"], 1100, [(0.2, "F#4"), (1.6, "A4"), (2.8, "D5")]),
         camera=[(0, 330, 420, 600, 1.2), ("grab+0.3", 560, 240, 720, 1.1), ("notch+0.1", 640, 150, 640, 1.1), ("drop+0.2", 602, 118, 470, 1.1)]),
    dict(scene="arrival", start=0, end=2.6, sounds=[("land", 0.05, 1, 0.65)]),
    dict(take="snap", start=0.55, end="land+1.05", drift=0.008,
         sounds=[("throw", "throw", 1, 0.6), ("frame", "edge+0.36", 1, 0.75), ("snap", "land", 1, 0.7)], chord=(["B2", "F#3", "D4", "A4"], 1100, [(0.3, "D5"), (2.6, "A4")]),
         camera=[(0, 520, 400, 960, 1.2), ("throw", 710, 370, 1140, 0.9), ("edge+0.2", 650, 360, 1264, 1.3)]),
    dict(take="computers", start=0.45, end="cut+2.0", drift=0.01,
         sounds=[("lost", "cut+0.05", 1, 0.5)], chord=(["E3", "B3", "D4", "G4"], 650, []),
         camera=[(0, 610, 390, 800, 1.2), ("cut-0.35", 640, 280, 950, 1.1)], words=[("The connection dropped.", 212, 188, 58, "cut+0.35", 99)]),
    dict(take="computers", start="home-0.3", end="home+2.5", drift=0.01,
         sounds=[("back", "home", 1, 0.5)], chord=(["G2", "D3", "B3", "F#4"], 1100, [(1.0, "D5"), (1.9, "B4")]),
         camera=[(0, 640, 270, 960, 1.2), ("home+0.2", 570, 320, 760, 1.6)], words=[("The work didn’t.", 212, 188, 58, "home+0.35", 99)]),
    dict(take="sharing", start=0.1, end=5.1, drift=0.006, mix="wipe", wipe=[(2.3, 1.02), (3.3, 0.551)],
         sounds=[("open", "shared+0.02", 0.6, 0.5), ("wipe", 2.3, 1, 0.7)], chord=(["A2", "E3", "C#4", "G4"], 900, [(0.4, "C#5"), (3.2, "A4")]),
         camera=[(0, 640, 350, 1190, 1.2), (0.2, 640, 360, 1276, 2.4)],
         words=[("What you see.", 60, 668, 64, 0.35, 99), ("What they see.", 730, 668, 64, 3.0, 99)]),
    dict(take="dusk", start="night-0.9", end="night+4.7", drift=-0.004,
         sounds=[("minute", "night+0.05", 1, 0.5), ("night", "night+0.9", 1, 0.6)], chord=(["D2", "A2", "D3", "F3", "C4"], 520, [(2.7, "A4"), (3.5, "F4"), (4.5, "D4")]),
         camera=[(0, 640, 170, 580, 1.4), ("night-1.4", 640, 150, 505, 2.8), ("night+0.25", 640, 340, 1200, 2.2)],
         words=[("The sun goes down.", 72, 172, 58, "night+2.0", 99), ("Your desktop follows.", 72, 242, 58, "night+2.65", 99)]),
    dict(take="lock", start="ring", end="ring+2.0", drift=0.02, sounds=[("lock", "ring", 1, 0.5)],
         chord=(["A#1", "F2", "D3", "A3"], 420, []), camera=[(0, 640, 320, 1140, 1.2)]),
    dict(take="morning", start=0.45, end="open+5.6", sounds=[("unlock", "open+0.1", 1, 0.5), ("mark", "open+1.2", 0.9, 0.45)], typed=True,
         chord=(["D3", "A3", "E4", "F#4"], 1200, [(5.0, "A4")]),
         camera=[(0, 640, 366, 990, 1.4), (0.1, 640, 372, 1050, 2.4), ("open+0.2", 640, 360, 1280, 2.6)], card=True),
]


TALL = [
    dict(take="hook", start=0.40, end="done+0.6", drift=0.012,
         sounds=[("dot", "asked+0.02", 1, 0.42), ("open", "open", 0.9, 0.45), ("hold", "hold", 1, 0.55)], chord=(["D3", "A3", "E4", "F#4"], 800, [(2.0, "A4"), (3.9, "F#4")]),
         camera=[(0, 236, 290, 326, 1.2), ("open-0.15", 270, 440, 500, 1.0), ("hold-0.45", 356, 260, 340, 0.95)],
         words=[("Claude wants", 92, 128, 42, "asked+0.02", "open-0.55"), ("to run", 92, 174, 42, "asked+0.14", "open-0.55"),
                ("rm -rf dist", 92, 236, 43, "asked+0.36", "open-0.55", "Mono-Medium")]),
    dict(take="build", start="done+0.3", end="typed+0.6", drift=0.006,
         sounds=[("shut", "shut", 0.8, 0.5)], typed=True,
         chord=(["B2", "F#3", "D4", "A4"], 1000, [(0.9, "D5"), (2.3, "F#4"), (3.1, "A4")]),
         camera=[(0, 360, 500, 690, 1.2), ("shut-0.1", 352, 560, 644, 1.7)],
         words=[("You never left", 60, 148, 80, "shut+0.28", 99), ("your note.", 60, 234, 80, "shut+0.43", 99)]),
    dict(take="three", start=0.55, end="again+1.0", drift=0.004,
         sounds=[("dot", "asked+0.02", 0.9, 0.3), ("jump", "jump", 1, 0.3), ("press", "answer", 0.7, 0.35), ("dot", "next+0.02", 0.8, 0.7), ("jump", "again", 1, 0.7)],
         chord=(["G2", "D3", "B3", "F#4"], 1100, [(0.3, "B4"), (2.4, "D5"), (4.4, "A4")]),
         camera=[(0, 360, 640, 712, 1.2), ("jump+0.02", 340, 510, 644, 1.0), ("again+0.02", 372, 800, 640, 0.9)],
         words=[("Three agents.", 44, 170, 86, 0.65, "jump+0.05"), ("One needs you.", 44, 266, 86, "asked+0.12", "jump+0.05"),
                ("One key", 44, 170, 74, "jump+0.3", "again+0.15"), ("takes you there.", 44, 254, 74, "jump+0.42", "again+0.15")]),
    dict(take="phone", start="grab-0.1", end="trust+0.75", drift=0.012,
         sounds=[("lift", "grab+0.1", 1, 0.3), ("carry", "grab+0.4", 1, 0.4), ("open", "notch-0.1", 0.6, 0.5), ("drop", "drop", 1, 0.45), ("press", "trust", 0.8, 0.42)],
         chord=(["D3", "A3", "E4", "F#4"], 1100, [(0.2, "F#4"), (1.6, "A4"), (2.8, "D5")]),
         camera=[(0, 260, 800, 560, 1.2), ("grab+0.3", 330, 560, 660, 1.1), ("notch+0.1", 350, 400, 600, 1.1), ("drop+0.2", 318, 358, 402, 1.1)]),
    dict(scene="arrival", start=0, end=2.4, sounds=[("land", 0.05, 1, 0.5)]),
    dict(take="dusk", start="night-0.6", end="night+4.1", drift=-0.004,
         sounds=[("minute", "night+0.05", 1, 0.5), ("night", "night+0.9", 1, 0.6)], chord=(["D2", "A2", "D3", "F3", "C4"], 520, [(2.7, "A4"), (3.5, "F4"), (4.5, "D4")]),
         camera=[(0, 268, 366, 412, 1.4), ("night-1.1", 262, 336, 366, 2.8), ("night+0.25", 360, 640, 700, 2.0)],
         words=[("The sun goes down.", 54, 204, 61, "night+1.7", 99), ("Your desktop follows.", 54, 280, 61, "night+2.2", 99)]),
    dict(take="lock", start="ring", end="ring+1.5", drift=0.02, sounds=[("lock", "ring", 1, 0.5)],
         chord=(["A#1", "F2", "D3", "A3"], 420, []), camera=[(0, 360, 600, 660, 1.2)]),
    dict(take="morning", start=0.45, end="open+4.7", sounds=[("unlock", "open+0.1", 1, 0.5), ("mark", "open+1.2", 0.9, 0.45)], typed=True,
         chord=(["D3", "A3", "E4", "F#4"], 1200, [(5.0, "A4")]),
         camera=[(0, 360, 700, 585, 1.4), (0.1, 360, 694, 625, 2.4), ("open+0.2", 360, 640, 720, 2.6)], card=True),
]


def wipe(clip, wide):
    """Your own view on the left of the line, everybody else's on the right."""
    keys = clip["wipe"]

    def mix(frames, view, now):
        (t0, a), (t1, b) = keys
        k = min(1, max(0, (now - t0) / (t1 - t0)))
        world = (a + (b - a) * settle(k * 0.9, 0.62)) * clip["world"][0]
        at = (world - view[0]) / view[2] * wide
        spots = np.arange(wide) + 0.5
        yours = np.clip(at - spots + 0.5, 0, 1)[None, :, None].astype(np.float32)
        line = np.clip(2.5 - np.abs(spots - at), 0, 1)[None, :, None].astype(np.float32)
        both = frames[0] * yours + frames[1] * (1 - yours)
        return both + (np.float32(255) - both) * line
    return mix


def handset(tall=1560):
    """The phone in the film is drawn: a dark body, a lit screen, nobody's name on it."""
    wide = round(tall * 0.49)
    rim, body = round(tall * 0.013), Image.new("RGBA", (wide, tall), (0, 0, 0, 0))
    body.paste(Image.new("RGBA", (wide, tall), "#15191a"), (0, 0), rounded((wide, tall), round(tall * 0.077)))
    glass = wide - 2 * rim, tall - 2 * rim
    body.paste(Image.new("RGBA", glass, "#dfe6e3"), (rim, rim), rounded(glass, round(tall * 0.066)))
    return body, rim, glass


def arrival(shape, folder):
    """The other end of the drop: the same picture, on the phone."""
    world = (1280, 720) if shape == "wide" else (720, 1280)
    lake = Image.open(stage.WALLS / "01-still-pond-light.webp")
    body, rim, glass = handset()
    page = Image.open(folder / "arrived.png").convert("RGBA")
    page = ImageOps.fit(page, glass, Image.LANCZOS)
    page.putalpha(rounded(glass, round(1560 * 0.066)))
    if shape == "wide":
        x, y, wide = 858, 62, 292
        said = words("To your phone,", 92, 300, 72, 0.35, 99) + words("over your own", 92, 380, 72, 0.6, 99) + words("Wi-Fi.", 92, 460, 72, 0.75, 99)
        camera = [(-1, 664, 350, 1165, 1.2), (-0.4, 640, 360, 1250, 2.4)]
    else:
        x, y, wide = 174, 440, 372
        said = words("To your phone,", 60, 160, 86, 0.35, 99) + words("over your own", 60, 254, 86, 0.6, 99) + words("Wi-Fi.", 60, 348, 86, 0.75, 99)
        camera = [(-1, 360, 660, 640, 1.2), (-0.4, 360, 640, 706, 2.2)]
    unit = wide / body.width
    shade = Image.new("RGBA", (body.width + 480, body.height + 480), (0, 0, 0, 0))
    ImageDraw.Draw(shade).rounded_rectangle([240, 300, 240 + body.width, 300 + body.height], 120, fill=(10, 24, 22, 120))
    shade = shade.filter(ImageFilter.GaussianBlur(70))
    lands = Sprite(page, x + rim * unit, y + rim * unit, glass[0] * unit, 0.12, 99, rise=-420, over=0.62)
    return dict(world=world, takes=[], still=np.asarray(cover(lake, world, 3)), camera=camera, drift=0.006,
                sprites=[Sprite(shade, x - 240 * unit, y - 240 * unit, shade.width * unit), Sprite(body, x, y, wide), lands, *said])


def cover(picture, world, scale):
    wide, tall = world[0] * scale, world[1] * scale
    grow = max(wide / picture.width, tall / picture.height)
    big = picture.convert("RGB").resize((round(picture.width * grow), round(picture.height * grow)), Image.LANCZOS)
    left, top = (big.width - wide) // 2, (big.height - tall) // 2
    return big.crop((left, top, left + wide, top + tall))


def card(shape, at):
    """The end: the desktop itself, the mark and four short lines."""
    if shape == "wide":
        x, top = 96, 250
        return [Sprite(mark(420, "dark"), x - 6, top - 96, 92, at, 99, rise=18), *words("kuwai", x, top + 88, 104, at + 0.12, 99, "SemiBold", -0.05),
                *words("Never lose your place.", x, top + 156, 44, at + 0.3, 99), *words("Free, for Arch Linux", x, top + 236, 30, at + 0.7, 99, "Medium", -0.02),
                *words("kuwai.kitsunekode.in", x, top + 278, 30, at + 0.85, 99, "Medium", -0.02)]
    x, top = 64, 250
    return [Sprite(mark(420, "dark"), x - 6, top - 110, 112, at, 99, rise=18), *words("kuwai", x, top + 118, 136, at + 0.12, 99, "SemiBold", -0.05),
            *words("Never lose your place.", x, top + 200, 57, at + 0.3, 99), *words("Free, for Arch Linux", x, top + 292, 36, at + 0.7, 99, "Medium", -0.02),
            *words("kuwai.kitsunekode.in", x, top + 340, 36, at + 0.85, 99, "Medium", -0.02)]


def clip(entry, shape, folder, size):
    """Turns one line of the edit into something the camera can render."""
    if entry.get("scene") == "arrival":
        return dict(arrival(shape, folder), start=entry["start"], end=entry["end"])
    take = Take(folder / f"{entry['take']}-{shape}.mkv")
    takes = [take] + ([Take(folder / f"{entry['take']}-{shape}-theirs.mkv")] if entry.get("mix") else [])
    when = take.when
    said = [sprite for line, x, y, tall, start, end, *more in entry.get("words", ()) for sprite in words(line, x, y, tall, when(start), when(end), *more)]
    if entry.get("card"):
        said += card(shape, when("open+1.15"))
    made = dict(world=take.world, takes=takes, start=when(entry["start"]), end=when(entry["end"]), drift=entry.get("drift", 0),
                camera=[(when(at) if at else -1, *rest) for at, *rest in entry["camera"]], sprites=said)
    if entry.get("mix"):
        made["mix"] = wipe(dict(entry, world=take.world), size[0])
    return made


def frames(shape, folder):
    """How long each clip is."""
    counts = []
    for entry in EDITS[shape]:
        when = Take(folder / f"{entry['take']}-{shape}.mkv").when if "take" in entry else float
        counts.append(round((when(entry["end"]) - when(entry["start"])) * FPS))
    return counts


def heard(shape, folder, starts):
    """What the film sounds like, from the same edit and the same notes the takes brought back."""
    chords, events = [], []
    for entry, begins in zip(EDITS[shape], starts):
        when = Take(folder / f"{entry['take']}-{shape}.mkv").when if "take" in entry else float
        offset = begins - when(entry["start"])
        if "chord" in entry:
            notes, bright, melody = entry["chord"]
            chords.append((begins, notes, bright, melody))
        events += [(offset + when(at), name, gain, place) for name, at, gain, place in entry.get("sounds", ())]
        if "typed" in entry:
            first, each, count = (when("typing"), (when("typed") - when("typing")) / 21, 21) if entry["take"] == "build" else (0.32, 0.1, 6)
            events += [(offset + first + n * each, "key", 0.8, 0.4) for n in range(count)]
    return chords, [e for e in events if e[0] >= 0]


EDITS = {"wide": WIDE, "tall": TALL}
