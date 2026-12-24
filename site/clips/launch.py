"""Makes the launch film from nothing: `python3 site/clips/launch.py`. Shots, camera, words and sound; `--draft` is quick and small."""
import argparse
import json
import os
import subprocess
import sys
import time
from concurrent.futures import ProcessPoolExecutor, ThreadPoolExecutor
from pathlib import Path

import stage
from day import SCALE, SHOTS, dress
from lens import FPS, render
from reel import EDITS, clip, frames, heard
from score import score

SIZE = {"wide": (1920, 1080), "tall": (1080, 1920)}
WEB_BYTES = 7_600_000
FILM = {"wide": (3840, 2160), "tall": (2160, 3840)}
PICTURES = Path(os.environ.get("KUWAI_FILM_WALLS", "/var/tmp/kw-pics/final/wallpapers"))


def shoot(name, shape, view, folder, draft=False, slower=1):
    """One take of one shot: the picture as drawn, and a note of when each frame was drawn and each thing happened."""
    shot, (wide, tall) = SHOTS[name], FILM[shape]
    scale, part = SCALE[shot["close"]][shape], 3 if draft else 1
    began = time.monotonic()
    with stage.Stage(wide // part, tall // part, scale=scale / part, share_privacy=len(shot["views"]) > 1, bare=view == "own", hour=shot["hour"], day=shot["day"],
                     slow=1 if draft else round(shot["slow"] * slower)) as s:
        dress(s, shot["look"])
        s.take = folder / f"{name}-{shape}{'' if view == 'own' else '-' + view}.mkv"
        shot["act"](s)
        report = s.cut()
    report.update(scale=scale / part, took=round(time.monotonic() - began))
    s.take.with_suffix(".json").write_text(json.dumps(report))
    return report


def develop(job):
    """Runs in a process of its own: one clip, from its takes to a file."""
    number, shape, folder, size, out = job
    stage.WALLS = PICTURES
    os.nice(5)
    return number, render(clip(EDITS[shape][number], shape, folder, size), out, size)


def edit(shape, folder, size, only=None):
    """Every clip of one shape, several at a time, or only some again. Gives back all the files and how many frames each has."""
    parts = folder / f"{shape}-{size[1]}"
    parts.mkdir(exist_ok=True)
    jobs = [(n, shape, folder, size, parts / f"{n:02}.mkv") for n in range(len(EDITS[shape])) if only is None or n in only]
    with ProcessPoolExecutor(5) as crew:
        list(crew.map(develop, jobs))
    return [(parts / f"{n:02}.mkv", count) for n, count in enumerate(frames(shape, folder))]


def run(*command):
    subprocess.run(["ffmpeg", "-v", "error", "-y", *command], check=True)


BT709 = ("-vf", "scale=out_color_matrix=bt709:out_range=tv,format=yuv420p", "-colorspace", "bt709", "-color_primaries", "bt709", "-color_trc", "bt709",
         "-movflags", "+faststart")


def finish(shape, folder, clips, out):
    """Joins the clips with hard cuts, scores them, and writes the films people get."""
    starts = [sum(n for _, n in clips[:i]) / FPS for i in range(len(clips))]
    long = sum(n for _, n in clips) / FPS
    listed, sound = clips[0][0].with_name("list.txt"), clips[0][0].with_name("sound.wav")
    listed.write_text("".join(f"file '{path}'\n" for path, _ in clips))
    score(long, *heard(shape, folder, starts), sound)
    name = f"kuwai-launch-{'16x9' if shape == 'wide' else '9x16'}"
    joined = ("-f", "concat", "-safe", "0", "-i", listed)
    voice = ("-map", "0:v", "-map", "1:a", "-c:a", "aac", "-b:a", "256k")
    run(*joined, "-i", sound, *BT709, "-c:v", "libx264", "-preset", "slow", "-crf", "15", *voice, out / f"{name}.mp4")
    run("-i", out / f"{name}.mp4", "-c", "copy", "-an", "-movflags", "+faststart", out / f"{name}-silent.mp4")
    if shape == "wide":
        rate = f"{int(WEB_BYTES * 8 / long / 1000) - 140}k"
        for step, more in ((1, ("-an", "-f", "null", "-")), (2, ("-map", "0:v", "-map", "1:a", "-c:a", "aac", "-b:a", "128k", out / "kuwai-launch-web.mp4"))):
            run(*joined, "-i", sound, *BT709, "-c:v", "libx264", "-preset", "slow", "-b:v", rate, "-pass", str(step), "-passlogfile", listed.with_name("web"), *more)
    for film in sorted(out.glob("kuwai-launch-*.mp4")):
        if ("9x16" in film.name) == (shape == "tall"):
            run("-ss", str(starts[0] + 1.75), "-i", film, "-frames:v", "1", "-q:v", "2", film.with_name(film.stem + "-poster.jpg"))
    return dict(seconds=round(long, 2), cuts=[round(s, 2) for s in starts[1:]])


def sheet(film, out, across=6, wide=480):
    """One frame for every second."""
    long = float(subprocess.run(["ffprobe", "-v", "error", "-show_entries", "format=duration", "-of", "csv=p=0", film], capture_output=True, text=True, check=True).stdout)
    run("-i", film, "-vf", f"select='gte(t,prev_selected_t+1)+isnan(prev_selected_t)',scale={wide}:-2,tile={across}x{-(-int(long + 1) // across)}:padding=6",
        "-fps_mode", "passthrough", "-frames:v", "1", out)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("names", nargs="*", metavar="SHOT", help=", ".join(SHOTS))
    parser.add_argument("--shape", choices=FILM)
    parser.add_argument("--draft", action="store_true", help="small takes in real time, to try a story out")
    parser.add_argument("--shoot", action="store_true", help="only record")
    parser.add_argument("--edit", action="store_true", help="only cut what is already recorded")
    parser.add_argument("--clips", type=int, nargs="+", metavar="N", help="with --edit: render only these again, the first is 0")
    parser.add_argument("--slower", type=float, default=1, metavar="TIMES", help="give a busy machine more time for each frame")
    parser.add_argument("--out", type=Path, default=Path("/var/tmp/kw-next/film"))
    args = parser.parse_args()
    stage.WALLS = PICTURES
    folder = args.out / ("draft" if args.draft else "takes")
    folder.mkdir(parents=True, exist_ok=True)
    shapes = [args.shape] if args.shape else list(FILM)
    if not args.edit:
        jobs = [(n, shape, view) for n in args.names or SHOTS for shape in shapes if shape in SHOTS[n]["shapes"] for view in SHOTS[n]["views"]]
        with ThreadPoolExecutor(2) as crew:
            for (name, shape, view), got in zip(jobs, crew.map(lambda job: shoot(*job, folder, args.draft, args.slower), jobs)):
                print(name, shape, view, got["took"], "s;", got["drawn"], "frames;", got["marks"], flush=True)
    if not args.shoot:
        for shape in shapes:
            print(shape, json.dumps(finish(shape, folder, edit(shape, folder, SIZE[shape], args.clips), args.out)), flush=True)
        if "wide" in shapes:
            sheet(args.out / "kuwai-launch-16x9.mp4", args.out / "sheet.png")
    return 0


if __name__ == "__main__":
    sys.exit(main())
