"""Makes the launch film and its short clips from nothing: `python3 site/clips/launch.py`. Shots, camera, words and sound; `--draft` is quick and small."""
import argparse
import json
import subprocess
import sys
import time
from pathlib import Path

import stage
from day import SCALE, SHOTS, dress
from lens import FPS, render
from explain import GUIDES, entries
from reel import CLIPS, clip, heard, length, told
from score import score

SIZE = {"wide": (2560, 1440), "tall": (1440, 2560)}
SMALL = {"wide": (1920, 1080), "tall": (1080, 1920)}
SHAPE = {"wide": "16x9", "tall": "9x16"}
WEB_BYTES = {"film": {"wide": 7_600_000, "tall": 5_600_000}, "start": {"wide": 6_000_000}, "try": {"wide": 3_000_000}, "agents": {"wide": 3_200_000, "tall": 2_600_000}}
FILM = {"wide": (3840, 2160), "tall": (2160, 3840)}
POSTER, SLOW = {"start": 8.0, "try": 7.6, "agents": 11.6}, 24


def shoot(name, shape, view, folder, draft=False, slower=1):
    """One take of one shot: the picture as drawn, and a note of when each frame was drawn and each thing happened."""
    shot, (wide, tall) = SHOTS[name], FILM[shape]
    scale, part = SCALE[shot["close"]][shape], 3 if draft else 1
    began, note = time.monotonic(), folder / f"{name}-{shape}{'' if view == 'own' else '-' + view}.json"
    note.unlink(missing_ok=True)
    with stage.Stage(wide // part, tall // part, scale=scale / part, share_privacy=len(shot["views"]) > 1, bare=view == "own", hour=shot["hour"], day=shot["day"],
                     slow=1 if draft else round((shot.get("slow") or SLOW) * slower), apps=shot.get("apps", ())) as s:
        dress(s, shot["look"], shot.get("fox", "lively"))
        s.take = note.with_suffix(".mkv")
        shot["act"](s)
        report = s.cut()
    report.update(scale=scale / part, took=round(time.monotonic() - began))
    note.write_text(json.dumps(report))
    return report


def called(name, shape):
    """The film is the film, an explainer is a guide, and everything else is a clip."""
    return f"kuwai-{'film' if name == 'film' else ('guide-' if name in GUIDES else 'clip-') + name}-{SHAPE[shape]}"


def edit(name, shape, folder, size, only=None):
    """Every clip of one edit, one after the other, or only some again. Gives back all the files and how many frames each has."""
    parts, made = folder / f"{name}-{shape}-{size[1]}", []
    parts.mkdir(exist_ok=True)
    for n, entry in enumerate(entries(name, shape)):
        out = parts / f"{n:02}.mkv"
        if only is None or n in only:
            render(clip(entry, shape, folder, size), out, size)
        made.append((out, length(entry, shape, folder)))
    return made


def run(*command):
    subprocess.run(["ffmpeg", "-v", "error", "-y", *command], check=True)


BT709 = ("-colorspace", "bt709", "-color_primaries", "bt709", "-color_trc", "bt709", "-movflags", "+faststart", "-threads", "4")
YUV = "scale=out_color_matrix=bt709:out_range=tv,format=yuv420p"


def web(master, out, shape, long, budget):
    """A small one for a page: twice through the encoder, so the bytes go where the movement is."""
    rate, note = f"{int(budget * 8 / long / 1000) - 112}k", out.with_suffix(".pass")
    flat = ("-i", master, "-vf", f"scale={SMALL[shape][0]}:-2:flags=lanczos,format=yuv420p", *BT709, "-c:v", "libx264", "-preset", "slow", "-b:v", rate, "-passlogfile", note)
    run(*flat, "-pass", "1", "-an", "-f", "null", "-")
    run(*flat, "-pass", "2", "-c:a", "aac", "-b:a", "96k", out)
    for left in out.parent.glob(f"{note.name}*"):
        left.unlink()


def captions(cues, out):
    """The words and the sounds as a track a browser can show."""
    def stamp(at):
        return f"{int(at // 3600):02}:{int(at // 60 % 60):02}:{at % 60:06.3f}"
    follow = [start for start, _, _ in cues[1:]] + [cues[-1][1]]
    cues = [(start, min(end, after), text) for (start, end, text), after in zip(cues, follow)]
    out.write_text("WEBVTT\n\n" + "\n".join(f"{stamp(start)} --> {stamp(end)}\n{text}\n" for start, end, text in cues))


def finish(name, shape, folder, clips, out):
    """Joins the clips with hard cuts, scores them, and writes the files people get. A short clip melts into its own first frame, so it can go round."""
    starts = [sum(n for _, n in clips[:i]) / FPS for i in range(len(clips))]
    long = sum(n for _, n in clips) / FPS
    listed, sound = clips[0][0].with_name("list.txt"), clips[0][0].with_name("sound.wav")
    listed.write_text("".join(f"file '{path}'\n" for path, _ in clips))
    score(long, *heard(entries(name, shape), shape, folder, starts), sound)
    stem, whole = out / called(name, shape), name in WEB_BYTES
    joined = ("-f", "concat", "-safe", "0", "-i", listed, "-i", sound)
    melt = (f"[2:v]trim=end_frame=1,loop=loop=60:size=1,setpts=N/{FPS}/TB,format=yuva444p,fade=in:st=0:d=0.45:alpha=1,setpts=PTS+{long - 0.5:.4f}/TB[first];"
            f"[0:v][first]overlay=eof_action=pass:format=yuv444,{YUV}[v]")
    look = (*joined, "-vf", YUV, "-map", "0:v") if whole else (*joined, "-i", clips[0][0], "-filter_complex", melt, "-map", "[v]")
    run(*look, "-map", "1:a", "-t", f"{long:.4f}", *BT709, "-c:v", "libx264", "-preset", "slow", "-crf", "15" if whole else "17", "-c:a", "aac", "-b:a", "256k", f"{stem}.mp4")
    run("-i", f"{stem}.mp4", "-c", "copy", "-an", "-movflags", "+faststart", f"{stem}-silent.mp4")
    run("-ss", str(POSTER.get(name, 2.8)), "-i", f"{stem}.mp4", "-frames:v", "1", "-q:v", "2", f"{stem}-poster.jpg")
    captions(told(entries(name, shape), shape, folder, starts), Path(f"{stem}.vtt"))
    if whole:
        web(f"{stem}.mp4", Path(f"{stem}-web.mp4"), shape, long, WEB_BYTES[name][shape])
    return dict(name=name, shape=shape, seconds=round(long, 2), cuts=[round(s, 2) for s in starts[1:]])


def sheet(film, out, every=0.5, across=8, wide=400):
    """One frame for every half second."""
    long = float(subprocess.run(["ffprobe", "-v", "error", "-show_entries", "format=duration", "-of", "csv=p=0", film], capture_output=True, text=True, check=True).stdout)
    run("-i", film, "-vf", f"select='gte(t,prev_selected_t+{every})+isnan(prev_selected_t)',scale={wide}:-2,tile={across}x{-(-int(long / every + 1) // across)}:padding=6",
        "-fps_mode", "passthrough", "-frames:v", "1", out)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("names", nargs="*", metavar="SHOT", help=", ".join(SHOTS))
    parser.add_argument("--shape", choices=FILM)
    parser.add_argument("--draft", action="store_true", help="small takes in real time, to try a story out")
    parser.add_argument("--shoot", action="store_true", help="only record")
    parser.add_argument("--edit", action="store_true", help="only cut what is already recorded")
    parser.add_argument("--make", nargs="+", default=["film"], choices=["film", *CLIPS, *GUIDES], metavar="WHAT", help="the film, or short clips: " + ", ".join([*CLIPS, *GUIDES]))
    parser.add_argument("--parts", type=int, nargs="+", metavar="N", help="with --edit: render only these parts again, the first is 0")
    parser.add_argument("--slower", type=float, default=1, metavar="TIMES", help="give a busy machine more time for each frame")
    parser.add_argument("--out", type=Path, default=Path("/var/tmp/kw-next/film"))
    args = parser.parse_args()
    folder = args.out / ("draft" if args.draft else "takes")
    folder.mkdir(parents=True, exist_ok=True)
    shapes = [args.shape] if args.shape else list(FILM)
    if not args.edit:
        jobs = [(n, shape, view) for n in args.names or SHOTS for shape in shapes if shape in SHOTS[n]["shapes"] for view in SHOTS[n]["views"]]
        for name, shape, view in jobs:
            got = shoot(name, shape, view, folder, args.draft, args.slower)
            print(name, shape, view, got["took"], "s;", got["drawn"], "frames;", got["marks"], flush=True)
    if not args.shoot:
        for name in args.make:
            for shape in shapes if name not in GUIDES else [x for x in shapes if x in GUIDES[name]]:
                size = SIZE[shape] if not args.draft else tuple(n // 2 for n in SIZE[shape])
                print(json.dumps(finish(name, shape, folder, edit(name, shape, folder, size, args.parts), args.out)), flush=True)
                made = called(name, shape)
                sheet(args.out / f"{made}.mp4", args.out / f"{made}-sheet.jpg", across=8 if shape == "wide" else 12, wide=400 if shape == "wide" else 220)
    return 0


if __name__ == "__main__":
    sys.exit(main())
