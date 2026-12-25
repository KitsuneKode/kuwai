"""The edit: every clip in order, where the camera goes and what the words say. Times are the take's own, or a thing that happened in it."""
from PIL import Image, ImageDraw, ImageFilter, ImageOps

from day import OWN
from lens import FPS, Sprite, Take, settle, type_of, words
from props import rounded

LATE = 99
CALM, WARM, OPEN, LOW = ["D3", "A3", "E4", "F#4"], ["B2", "F#3", "D4", "A4"], ["G2", "D3", "B3", "F#4"], ["E3", "B3", "D4", "G4"]

FOX = dict(take="fox", hears="Quiet music, and a small bell", start=0.25, end="asked+2.5", drift=0.03, sounds=[("peek", "look", 0.8, 0.5), ("dot", "asked+0.02", 1, 0.5)], chord=(CALM, 700, [(2.3, "A4")]))
ASK = dict(take="ask", hears="A button is held, then a click", start="asked+1.65", end="done+0.95", drift=0.01,
           sounds=[("open", "open", 0.9, 0.45), ("hold", "hold", 1, 0.55)], chord=(WARM, 950, [(0.5, "D5"), (3.9, "F#4")]))
THEME = dict(take="theme", hears="A click, and a warm chord", start="apply-1.15", end="apply+2.9", drift=0.008,
             sounds=[("press", "apply", 0.8, 0.55), ("bloom", "apply+0.15", 1, 0.5)], chord=(OPEN, 1300, [(1.9, "B4"), (2.5, "D5"), (3.4, "F#5")]))
CALL = dict(take="call", hears="Ringing, then a click", start="rings-0.35", end="answer+0.9", drift=0.01,
            sounds=[("ringing", "rings+0.1", 1, 0.5), ("ringing", "rings+1.35", 0.8, 0.5), ("press", "answer", 0.8, 0.6), ("pick", "answer+0.05", 1, 0.5)], chord=(LOW, 800, []))
GONE = dict(take="back", hears="A low tone", start="gone-0.7", end="gone+0.95", drift=0.004, sounds=[("lost", "gone", 1, 0.5)], chord=(["E2", "B2", "G3"], 420, []))
BACK = dict(take="back", hears="A click, then three rising notes", start="near-0.35", end="back+2.7", drift=0.004,
            sounds=[("press", "back", 0.8, 0.7), ("back", "back+0.7", 1, 0.5)], chord=(OPEN, 1100, [(2.0, "D5"), (2.7, "B4")]))
PHONE = dict(take="phone", hears="Something is carried, then dropped", start="grab-0.15", end="drop+0.45", drift=0.01,
             sounds=[("lift", "grab+0.1", 1, 0.3), ("carry", "grab+0.4", 1, 0.4), ("open", "notch-0.1", 0.6, 0.5), ("drop", "drop", 1, 0.45)],
             chord=(CALM, 1100, [(0.3, "F#4"), (1.6, "A4"), (2.8, "D5")]))
LANDED = dict(scene="arrival", hears="It lands on the phone", start=0, end=2.3, sounds=[("land", 0.05, 1, 0.6)])
SHARING = dict(take="sharing", hears="A soft sweep", start=0.35, end=4.95, drift=0.006, mix="wipe", wipe=[(2.2, 1.02), (3.2, dict(wide=0.551, tall=0.336))],
               sounds=[("open", "shared+0.02", 0.6, 0.5), ("wipe", 2.2, 1, 0.7)], chord=(["A2", "E3", "C#4", "G4"], 900, [(0.4, "C#5"), (3.2, "A4")]))
UNDO = dict(take="undo", hears="A click, and a winding back", start="press-1.15", end="press+2.75", drift=0.01,
            sounds=[("press", "press", 0.9, 0.55), ("rewind", "press+0.4", 1, 0.5), ("back", "press+2.0", 0.8, 0.5)], chord=(WARM, 900, [(0.4, "D4"), (3.3, "A4")]))
GAME = dict(take="game", hears="A click, and the music plays on", start="bar-1.1", end="record+1.6", drift=0.0,
            sounds=[("open", "bar", 0.8, 0.5), ("press", "record", 1, 0.55), ("frame", "record+0.1", 1, 0.55)], chord=(["A2", "E3", "A3", "C#4"], 1400, [(0.4, "E4"), (1.2, "A4"), (3.0, "C#5"), (3.7, "E5")]))
NIGHT = dict(take="night", hears="A lock closes", start="ring+0.3", end="ring+2.6", drift=0.02, sounds=[("lock", "ring", 1, 0.5)], chord=(["A#1", "F2", "D3", "A3"], 420, []))
END = dict(take="nine", hears="Nine quick notes", start="finish-0.05", end="wind+2.3", card=True,
           sounds=[("nine", "finish+0.7", 1, 0.5), ("mark", "rest+0.9", 0.9, 0.45)], chord=(CALM, 1200, [(6.6, "A4")]))


def shot(base, camera, *said, **more):
    return dict(base, camera=camera, words=said, **more)


WIDE = [
    shot(FOX, [(0, 322, 92, 330, 1.2)], ("Something needs you.", "asked+0.05", LATE)),
    shot(ASK, [(0, 384, 110, 500, 1.2), ("open-0.1", 384, 170, 640, 1.0), ("hold-0.45", 392, 158, 560, 0.95)], ("Answer from the notch.", "open+0.35", LATE)),
    shot(THEME, [(0, 850, 250, 640, 1.2), ("apply+0.05", 640, 0, 1280, 1.5)], ("One click. New colours.", "apply+0.55", LATE)),
    shot(CALL, [(0, 384, 190, 700, 1.2), ("rings+0.1", 398, 150, 540, 1.4)], ("Calls ring in the notch.", "rings+0.6", LATE)),
    shot(GONE, [(0, 640, 360, 1270, 1.2)], ("Restart.", "gone+0.05", LATE)),
    shot(BACK, [(0, 900, 210, 740, 1.2), ("back+0.15", 640, 0, 1280, 1.3)], ("Everything comes back.", "back+0.6", LATE)),
    shot(PHONE, [(0, 330, 400, 700, 1.2), ("grab+0.3", 520, 270, 800, 1.1), ("notch+0.1", 640, 190, 720, 1.1)], ("Drop it on your phone.", "grab+0.55", LATE)),
    LANDED,
    shot(SHARING, [(0, 640, 350, 1200, 1.2), (0.2, 640, 360, 1276, 2.4)], ("What you see.", 0.5, 2.35), ("What they see.", 2.75, LATE)),
    shot(UNDO, [(0, 640, 280, 1000, 1.2), ("press", 640, 265, 930, 2.0)], ("Bad update?", "press-0.95", "press+0.15"), ("Undo it.", "press+0.45", LATE)),
    shot(GAME, [(0, 640, 0, 1280, 1.2), ("bar-0.1", 640, 270, 940, 1.2), ("record+0.05", 640, 0, 1280, 1.4)], ("Record.", "bar+0.35", "record-0.05"), ("Keep playing.", "record+0.3", LATE)),
    shot(NIGHT, [(0, 640, 340, 1180, 1.2)]),
    shot(END, [(0, 322, 92, 330, 1.2), ("rest-0.4", 320, 180, 640, 2.2)]),
]


TALL = [
    shot(FOX, [(0, 182, 0, 250, 1.2)], ("Something", "asked+0.05", LATE), ("needs you.", "asked+0.15", LATE)),
    shot(ASK, [(0, 270, 0, 400, 1.2), ("open-0.1", 270, 0, 540, 1.0), ("hold-0.45", 276, 0, 480, 0.95)], ("Answer from", "open+0.35", LATE), ("the notch.", "open+0.45", LATE)),
    shot(THEME, [(0, 490, 0, 460, 1.2), ("apply+0.05", 360, 0, 720, 1.5)], ("One click.", "apply+0.45", LATE), ("New colours.", "apply+0.65", LATE)),
    shot(CALL, [(0, 270, 0, 540, 1.2), ("rings+0.1", 270, 0, 470, 1.4)], ("Calls ring", "rings+0.6", LATE), ("in the notch.", "rings+0.7", LATE)),
    shot(GONE, [(0, 360, 0, 716, 1.2)], ("Restart.", "gone+0.05", LATE)),
    shot(BACK, [(0, 420, 0, 590, 1.2), ("back+0.15", 360, 0, 720, 1.3)], ("Everything", "back+0.6", LATE), ("comes back.", "back+0.7", LATE)),
    shot(PHONE, [(0, 350, 0, 680, 1.2), ("notch+0.1", 350, 0, 640, 1.1)], ("Drop it on", "grab+0.55", LATE), ("your phone.", "grab+0.65", LATE)),
    LANDED,
    shot(SHARING, [(0, 360, 0, 700, 1.2), (0.2, 360, 0, 718, 2.4)], ("What you see.", 0.5, 2.35), ("What they see.", 2.75, LATE)),
    shot(UNDO, [(0, 360, 0, 720, 1.2), ("press", 360, 0, 680, 2.0)], ("Bad update?", "press-0.95", "press+0.15"), ("Undo it.", "press+0.45", LATE)),
    shot(GAME, [(0, 360, 0, 720, 1.2), ("bar-0.1", 360, 0, 620, 1.2), ("record+0.05", 360, 0, 720, 1.4)], ("Record.", "bar+0.35", "record-0.05"), ("Keep playing.", "record+0.3", LATE)),
    shot(NIGHT, [(0, 360, 0, 670, 1.2)]),
    shot(END, [(0, 182, 0, 250, 1.2), ("rest-0.4", 180, 0, 360, 2.2)]),
]


def wipe(clip):
    """Your own view before the line, everybody else's after it."""
    (t0, a), (t1, b) = clip["wipe"]
    way = 1 if clip["shape"] == "tall" else 0

    def mix(frames, view, now):
        yours, theirs = frames
        k = min(1, max(0, (now - t0) / (t1 - t0)))
        world = (a + (b[clip["shape"]] - a) * settle(k * 0.9, 0.62)) * clip["world"][way]
        at, wide, tall = round((world - view[way]) / view[2] * yours.width), *yours.size
        if at < yours.size[way]:
            rest = (0, max(0, at), wide, tall) if way else (max(0, at), 0, wide, tall)
            yours.paste(theirs.crop(rest), rest[:2])
            thick = max(2, wide // 640)
            yours.paste((255, 255, 255), (0, at - thick, wide, at + thick) if way else (at - thick, 0, at + thick, tall))
        return yours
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
    paper = Image.open(OWN / "paper-fold-light.webp")
    body, rim, glass = handset()
    page = Image.open(folder / "arrived.png").convert("RGBA")
    page = ImageOps.fit(page, glass, Image.LANCZOS)
    page.putalpha(rounded(glass, round(1560 * 0.066)))
    if shape == "wide":
        x, y, wide, camera = 494, 62, 292, [(-1, 640, 350, 1130, 1.2), (-0.4, 640, 360, 1230, 2.4)]
    else:
        x, y, wide, camera = 160, 230, 400, [(-1, 360, 660, 630, 1.2), (-0.4, 360, 640, 700, 2.2)]
    unit = wide / body.width
    dark = Image.new("RGBA", (body.width + 480, body.height + 480), (0, 0, 0, 0))
    ImageDraw.Draw(dark).rounded_rectangle([240, 300, 240 + body.width, 300 + body.height], 120, fill=(16, 14, 10, 150))
    dark = dark.filter(ImageFilter.GaussianBlur(70))
    lands = Sprite(page, x + rim * unit, y + rim * unit, glass[0] * unit, 0.12, LATE, rise=-420, over=0.62)
    return dict(world=world, takes=[], still=cover(paper, world, 3), camera=camera, drift=0.006,
                sprites=[Sprite(dark, x - 240 * unit, y - 240 * unit, dark.width * unit), Sprite(body, x, y, wide), lands])


def cover(picture, world, scale):
    wide, tall = world[0] * scale, world[1] * scale
    grow = max(wide / picture.width, tall / picture.height)
    big = picture.convert("RGB").resize((round(picture.width * grow), round(picture.height * grow)), Image.LANCZOS)
    left, top = (big.width - wide) // 2, (big.height - tall) // 2
    return big.crop((left, top, left + wide, top + tall))


PAGE = {"wide": dict(across=1280, at=[652], size=66, shadow=(0.38, 0.6)), "tall": dict(across=720, at=[880, 972], size=88, shadow=(0.36, 0.6))}


def say(shape, lines, when):
    """Every word of the film stands in the same place: low in the middle, clear of what the phone apps lay over a picture."""
    page, made = PAGE[shape], []
    for n, (line, start, end) in enumerate(lines):
        row = sum(when(begin) < when(end) and when(start) < when(stop) for _, begin, stop in lines[:n])
        size = min(page["size"], page["size"] * 0.9 * page["across"] / type_of("SemiBold", page["size"]).getlength(line))
        made += words(line, page["across"] / 2, page["at"][row], size, when(start), when(end), "SemiBold", anchor="m", pinned=page["across"])
    return made


def card(shape, at):
    """The end: the same quiet water, the name and two short lines."""
    across, name, free, home, big, small = (1280, 424, 572, 618, 144, 34) if shape == "wide" else (720, 640, 724, 780, 172, 42)
    return [*words("kuwai", across / 2, name, big, at, LATE, "SemiBold", -0.05, "m", pinned=across),
            *words("Free, for Arch Linux", across / 2, free, small, at + 0.35, LATE, "Medium", -0.015, "m", pinned=across),
            *words("kuwai.kitsunekode.in", across / 2, home, small, at + 0.5, LATE, "Medium", -0.015, "m", pinned=across)]


def clip(entry, shape, folder, size):
    """Turns one line of the edit into something the camera can render."""
    if entry.get("scene") == "arrival":
        return dict(arrival(shape, folder), start=entry["start"], end=entry["end"])
    take = Take(folder / f"{entry['take']}-{shape}.mkv")
    takes = [take] + ([Take(folder / f"{entry['take']}-{shape}-theirs.mkv")] if entry.get("mix") else [])
    when = take.when
    said, shade, shadow = say(shape, entry.get("words", ()), when), [(when(a), when(b)) for _, a, b in entry.get("words", ())], PAGE[shape]["shadow"]
    if entry.get("card"):
        at = when("rest+0.75")
        said, shade, shadow = said + card(shape, at), [(at - 0.3, LATE)], (0.12, 0.5)
    made = dict(world=take.world, takes=takes, start=when(entry["start"]), end=when(entry["end"]), drift=entry.get("drift", 0),
                camera=[(when(at) if at else -1, *rest) for at, *rest in entry["camera"]], sprites=said, shade=shade, shadow=shadow)
    if entry.get("mix"):
        made["mix"] = wipe(dict(entry, world=take.world, shape=shape))
    return made


def length(entry, shape, folder):
    """How many frames one clip has."""
    when = Take(folder / f"{entry['take']}-{shape}.mkv").when if "take" in entry else float
    return round((when(entry["end"]) - when(entry["start"])) * FPS)


def heard(entries, shape, folder, starts):
    """What the film sounds like, from the same edit and the same notes the takes brought back."""
    chords, events = [], []
    for entry, begins in zip(entries, starts):
        when = Take(folder / f"{entry['take']}-{shape}.mkv").when if "take" in entry else float
        offset = begins - when(entry["start"])
        if "chord" in entry:
            notes, bright, melody = entry["chord"]
            chords.append((begins, notes, bright, melody))
        events += [(offset + when(at), name, gain, place) for name, at, gain, place in entry.get("sounds", ())]
        if "typed" in entry:
            first, last, count = when("typing"), when("typed"), entry["typed"]
            events += [(offset + first + n * (last - first) / count, "key", 0.8, 0.4) for n in range(count)]
    return chords, [e for e in events if e[0] >= 0]


def told(entries, shape, folder, starts):
    """The film for somebody who can't hear it or can't see it well: when, what the words say, and what sounds."""
    cues = []
    for entry, begins in zip(entries, starts):
        when = Take(folder / f"{entry['take']}-{shape}.mkv").when if "take" in entry else float
        first, last = when(entry["start"]), when(entry["end"])
        parts = {}
        for line, start, end in entry.get("words", ()):
            parts.setdefault(round(when(end), 1), [when(start), min(when(end), last), []])[2].append(line)
        if entry.get("card"):
            parts = {LATE: [when("rest+0.75"), last, ["kuwai. Free, for Arch Linux. kuwai.kitsunekode.in"]]}
        said = list(parts.values()) or [[first, last, []]]
        for n, (start, end, lines) in enumerate(said):
            sound = f"[{entry['hears']}]" if n == 0 and "hears" in entry else ""
            start = first if n == 0 else start
            cues.append((begins + start - first, begins + end - first, "\n".join(x for x in (" ".join(lines), sound) if x)))
    return cues


def alone(base, start, end, wide, tall, **more):
    """One feature as a clip of its own: the same take, with more of its beginning and its end."""
    return {"wide": dict(base, start=start, end=end, camera=wide[0], words=wide[1:], **more), "tall": dict(base, start=start, end=end, camera=tall[0], words=tall[1:], **more)}


SLOW = dict(take="slow", drift=0.006, typed=4, sounds=[("open", "ask", 0.8, 0.5), ("press", "look", 0.8, 0.5), ("back", "look+1.3", 0.9, 0.5)], chord=(LOW, 900, [(4.2, "G4"), (5.4, "B4")]))
SECOND = dict(take="second", drift=0.004, sounds=[("bloom", "apply+0.1", 1, 0.5)], chord=(CALM, 1000, [(1.2, "D5"), (2.6, "A4")]))
CLIPS = {
    "answer": [alone(ASK, 0.1, "finished+2.6",
                     ([(0, 384, 110, 460, 1.2), ("open-0.1", 384, 170, 640, 1.0), ("hold-0.45", 392, 158, 560, 0.95), ("shut-0.1", 384, 130, 470, 1.4)],
                      ("It asks.", "asked+0.4", "open-0.1"), ("You hold to allow.", "open+0.5", "shut-0.1"), ("It tells you when it’s done.", "finished+0.2", "finished+2.2")),
                     ([(0, 270, 0, 400, 1.2), ("open-0.1", 270, 0, 540, 1.0), ("hold-0.45", 276, 0, 480, 0.95), ("shut-0.1", 270, 0, 420, 1.4)],
                      ("It asks.", "asked+0.4", "open-0.1"), ("You hold", "open+0.5", "shut-0.1"), ("to allow.", "open+0.6", "shut-0.1"), ("Done.", "finished+0.2", "finished+2.2")))],
    "colours": [alone(THEME, "pick-0.4", "apply+2.6",
                      ([(0, 850, 250, 640, 1.2), ("apply+0.05", 640, 0, 1280, 1.5)], ("One click. New colours.", "apply+0.55", LATE)),
                      ([(0, 490, 0, 460, 1.2), ("apply+0.05", 360, 0, 720, 1.5)], ("One click.", "apply+0.45", LATE), ("New colours.", "apply+0.65", LATE))),
                alone(SECOND, "apply-0.3", "apply+3.4", ([(0, 640, 0, 1280, 1.2)], ("Every window follows.", "apply+0.7", LATE)),
                      ([(0, 360, 0, 720, 1.2)], ("Every window", "apply+0.7", LATE), ("follows.", "apply+0.8", LATE)))],
    "call": [alone(CALL, 0.0, "answer+1.5",
                   ([(0, 384, 200, 740, 1.2), ("rings+0.1", 398, 150, 540, 1.4), ("answer+0.3", 384, 200, 740, 1.6)], ("Calls ring in the notch.", "rings+0.6", "answer+0.4")),
                   ([(0, 270, 0, 540, 1.2), ("rings+0.1", 270, 0, 470, 1.4), ("answer+0.3", 270, 0, 540, 1.6)], ("Calls ring", "rings+0.6", "answer+0.4"), ("in the notch.", "rings+0.7", "answer+0.4")))],
    "undo": [alone(UNDO, 0.05, "press+4.2",
                   ([(0, 640, 280, 1040, 1.2), ("press", 640, 265, 930, 2.0)], ("Bad update?", 0.35, "press-0.2"), ("Undo it.", "press+0.45", LATE)),
                   ([(0, 360, 0, 720, 1.2), ("press", 360, 0, 680, 2.0)], ("Bad update?", 0.35, "press-0.2"), ("Undo it.", "press+0.45", LATE)))],
    "phone": [alone(PHONE, 0.05, "trust+1.3",
                    ([(0, 330, 400, 700, 1.2), ("grab+0.3", 520, 270, 800, 1.1), ("notch+0.1", 640, 190, 720, 1.1), ("drop+0.3", 600, 160, 600, 1.2)], ("Drop it on your phone.", "grab+0.55", LATE)),
                    ([(0, 350, 0, 680, 1.2), ("notch+0.1", 350, 0, 640, 1.1)], ("Drop it on", "grab+0.55", LATE), ("your phone.", "grab+0.65", LATE))),
              {"wide": LANDED, "tall": LANDED}],
    "slow": [alone(SLOW, 0.05, "look+5.0",
                   ([(0, 640, 0, 1200, 1.2), ("ask", 640, 0, 1100, 1.3), ("look+0.2", 640, 0, 860, 1.4)], ("Ask why it’s slow.", "ask+0.3", "look+0.9"), ("It tells you.", "look+1.5", LATE)),
                   ([(0, 360, 0, 720, 1.2), ("ask", 360, 0, 660, 1.3)], ("Ask why", "ask+0.3", "look+0.9"), ("it’s slow.", "ask+0.4", "look+0.9"), ("It tells you.", "look+1.5", LATE)))],
}

SIGNED = {"answer": 1.9, "colours": 2.2, "call": 3.5, "undo": 2.2, "slow": 2.2}


def signed(entry, rest):
    """A short clip ends at rest with the address under it, for people who only see the clip."""
    name, _, after = entry["end"].partition("+")
    said = tuple((line, start, entry["end"] if end == LATE else end) for line, start, end in entry["words"])
    return dict(entry, end=f"{name}+{float(after) + rest:g}", words=(*said, ("kuwai.kitsunekode.in", entry["end"], LATE)))


def entries(name, shape):
    """The film, or one of the short clips."""
    if name == "film":
        return {"wide": WIDE, "tall": TALL}[shape]
    *first, last = [part[shape] for part in CLIPS[name]]
    return [*first, signed(last, SIGNED[name]) if name in SIGNED else last]
