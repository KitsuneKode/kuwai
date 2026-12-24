"""Records the clips: `python3 site/clips/make.py [NAME…] [--shape wide|tall] [--out DIR]`. Needs ffmpeg and the sandbox."""
import argparse
import json
import subprocess
import sys
import time
from pathlib import Path

from film import develop
from scenes import SCENES
from stage import ROOT, Stage

SHAPES = {"wide": {"film": (1920, 936), "page": (1920, 1080), "size": 54, "line": 60},
          "tall": {"film": (1080, 1596), "page": (1080, 1920), "size": 66, "line": 24}}
FONT = ROOT / "site/public/fonts/Geist-SemiBold.woff2"
INK, PAPER = "0x0b0b0c", "white"
FADE = 0.16


def wrap(words, width):
    rows = [""]
    for word in words.split():
        if len(rows[-1]) + len(word) + 1 > width and rows[-1]:
            rows.append("")
        rows[-1] = f"{rows[-1]} {word}".strip()
    return "\n".join(rows)


def captioned(shape, take, work):
    look = SHAPES[shape]
    (_, film_h), (page_w, page_h) = look["film"], look["page"]
    chain = [f"pad={page_w}:{page_h}:0:0:{INK}"]
    marks = take["captions"] + [[take["end"], ""]]
    for i, ((start, words), (end, _)) in enumerate(zip(marks, marks[1:])):
        rows = wrap(words, look["line"]).split("\n")
        for n, row in enumerate(rows):
            text = work / f"caption-{i}-{n}.txt"
            text.write_text(row)
            top = film_h + (page_h - film_h - len(rows) * look["size"] * 1.2) / 2 + n * look["size"] * 1.2
            into = "1" if i == 0 else f"min(1,(t-{start})/{FADE})"
            chain.append(f"drawtext=fontfile={FONT}:textfile={text}:fontsize={look['size']}:fontcolor={PAPER}:"
                         f"x=(w-text_w)/2:y={top:.0f}:y_align=font:enable='between(t,{start if i else 0},{end})':alpha='{into}'")
    return ",".join(chain)


def smoothness(stamps):
    """Frame gaps while something moves. A gap over 100 ms is a rest, not a dropped frame."""
    gaps = sorted(b - a for a, b in zip(stamps, stamps[1:]) if b - a <= 0.1)
    if not gaps:
        return {}
    pick = lambda q: round(gaps[min(len(gaps) - 1, int(len(gaps) * q))] * 1000, 1)
    return {"moving_frames": len(gaps), "median_ms": pick(0.5), "p95_ms": pick(0.95), "worst_ms": pick(1),
            "late": sum(1 for g in gaps if g > 0.025)}


def slide(keys):
    """An ffmpeg expression for how much of the width is still your own view."""
    said = str(keys[-1][1])
    for (t0, a), (t1, b) in reversed(list(zip(keys, keys[1:]))):
        k = f"((t-{t0})/{round(t1 - t0, 3)})"
        said = f"if(lt(t,{t1}),{a}+({round(b - a, 3)})*{k}*{k}*(3-2*{k}),{said})"
    return f"if(lt(t,{keys[0][0]}),{keys[0][1]},{said})"


def wiped(yours, theirs, keys, film, seconds, out):
    """Two takes of one moment with a line between them: yours on its left, theirs on its right."""
    (w, h), at = film, slide(keys)
    graph = (f"color=black:s={w}x{h}:r=60:d={seconds},format=gray[dark];color=white:s={w}x{h}:r=60:d={seconds},format=gray[lit];"
             f"[dark][lit]overlay=x='-{w}+{w}*({at})':y=0:eval=frame,format=gbrp[mask];"
             f"[0:v]format=gbrp[you];[1:v]format=gbrp[them];[them][you][mask]maskedmerge,format=yuv444p[both];"
             f"color=white:s=4x{h}:r=60:d={seconds}[line];[both][line]overlay=x='{w}*({at})-2':y=0:eval=frame")
    subprocess.run(["ffmpeg", "-v", "error", "-y", "-i", yours, "-i", theirs, "-filter_complex", graph, "-t", str(seconds), "-r", "60",
                    "-c:v", "libx264", "-preset", "ultrafast", "-qp", "4", out], check=True)


def encode(source, chain, out, poster_at):
    subprocess.run(["ffmpeg", "-v", "error", "-y", "-i", source, "-vf",
                    f"{chain},scale=out_color_matrix=bt709:out_range=tv,format=yuv420p", "-c:v", "libx264", "-preset", "slow", "-crf", "20",
                    "-colorspace", "bt709", "-color_primaries", "bt709", "-color_trc", "bt709", "-movflags", "+faststart", "-an", out], check=True)
    subprocess.run(["ffmpeg", "-v", "error", "-y", "-ss", str(poster_at), "-i", out, "-frames:v", "1", "-c:v", "libwebp", "-quality", "82",
                    out.with_name(out.stem + "-poster.webp")], check=True)


def make(name, shape, out):
    scene, look = SCENES[name], SHAPES[shape]
    work = out / "work" / f"{name}-{shape}"
    work.mkdir(parents=True, exist_ok=True)
    for file, private in [("take.mkv", False)] + ([("theirs.mkv", True)] if scene["wipe"] else []):
        with Stage(*look["film"], scale=scene["scale"][shape], share_privacy=private) as stage:
            stage.take = work / f"raw-{file}"
            scene["act"](stage)
            took = stage.cut()
        develop(work / f"raw-{file}", took, work / file)
        take = took if file == "take.mkv" else dict(take, end=min(take["end"], took["end"]))
    if scene["wipe"]:
        wiped(work / "take.mkv", work / "theirs.mkv", scene["wipe"], look["film"], take["end"], work / "both.mkv")
    (work / "take.json").write_text(json.dumps(take))
    film = out / f"{name}-{'16x9' if shape == 'wide' else '9x16'}.mp4"
    encode(work / ("both.mkv" if scene["wipe"] else "take.mkv"), captioned(shape, take, work), film, min(scene["poster"], take["end"] - 0.1))
    return {"clip": str(film), "seconds": take["end"], "kb": film.stat().st_size // 1024, **smoothness(take["stamps"])}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("names", nargs="*", metavar="NAME", help=", ".join(SCENES))
    parser.add_argument("--shape", choices=SHAPES)
    parser.add_argument("--out", type=Path, default=Path("/var/tmp/kw-site/clips"))
    parser.add_argument("--list", action="store_true")
    args = parser.parse_args()
    if args.list:
        for name, scene in SCENES.items():
            print(f"{name:14} {'HELD: ' + scene['held'] if scene['held'] else scene['about']}")
        return 0
    if unknown := [n for n in args.names if n not in SCENES]:
        parser.error(f"no clip called {unknown[0]}: {', '.join(SCENES)}")
    for name in args.names or [n for n in SCENES if not SCENES[n]["held"]]:
        for shape in [args.shape] if args.shape else SHAPES:
            began = time.monotonic()
            print(json.dumps(dict(make(name, shape, args.out), took=round(time.monotonic() - began))), flush=True)
    return 0


if __name__ == "__main__":
    sys.exit(main())
