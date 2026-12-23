"""Joins the wide clips into the intro film, with a closing card: `python3 site/clips/intro.py [--clips DIR] [--out FILE]`."""
import argparse
import subprocess
import sys
from pathlib import Path

from make import FONT, INK, ROOT

SHOTS = [("ask", 0, None), ("one-shape", 0, None), ("dark-to-light", 0, 9.6), ("lock", 0, None)]
CARD = 2.6
MARK = ROOT / "site/public/assets/brand/kuwai-mark.svg"


def seconds(path):
    got = subprocess.run(["ffprobe", "-v", "error", "-show_entries", "format=duration", "-of", "csv=p=0", path], capture_output=True, text=True, check=True)
    return float(got.stdout)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--clips", type=Path, default=Path("/var/tmp/kw-site/clips"))
    parser.add_argument("--out", type=Path, default=Path("/var/tmp/kw-site/intro.mp4"))
    args = parser.parse_args()
    mark = args.clips / "work/mark.png"
    subprocess.run(["magick", "-background", "none", "-density", "600", MARK, "-resize", "220x220", mark], check=True)
    sources, graph, names = [], [], ""
    for i, (name, start, end) in enumerate(SHOTS):
        clip = args.clips / f"{name}-16x9.mp4"
        sources += ["-i", clip]
        graph.append(f"[{i}:v]trim={start}:{end or seconds(clip)},setpts=PTS-STARTPTS[s{i}]")
        names += f"[s{i}]"
    n = len(SHOTS)
    words = [("kuwai", 96, 600), ("A Linux desktop for people who work with coding agents", 44, 740)]
    text = ",".join(f"drawtext=fontfile={FONT}:text='{w}':fontsize={size}:fontcolor=white:x=(w-text_w)/2:y={y}" for w, size, y in words)
    graph.append(f"color={INK}:s=1920x1080:r=60:d={CARD}[ground];[ground][{n}:v]overlay=(W-w)/2:330,{text},fade=in:st=0:d=0.3,format=yuv420p[card]")
    graph.append(f"{names}[card]concat=n={n + 1}:v=1:a=0[film]")
    subprocess.run(["ffmpeg", "-v", "error", "-y", *sources, "-i", mark, "-filter_complex", ";".join(graph), "-map", "[film]", "-r", "60",
                    "-c:v", "libx264", "-preset", "slow", "-crf", "21", "-pix_fmt", "yuv420p", "-colorspace", "bt709", "-color_primaries", "bt709",
                    "-color_trc", "bt709", "-movflags", "+faststart", args.out], check=True)
    subprocess.run(["ffmpeg", "-v", "error", "-y", "-ss", "4.4", "-i", args.out, "-frames:v", "1", "-c:v", "libwebp", "-quality", "82",
                    args.out.with_name(args.out.stem + "-poster.webp")], check=True)
    print(f"{args.out}  {seconds(args.out):.1f} s  {args.out.stat().st_size // 1024} KB")
    return 0


if __name__ == "__main__":
    sys.exit(main())
