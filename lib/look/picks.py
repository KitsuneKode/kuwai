import os
import re
import sys
from pathlib import Path


LIVE = {
    "live-src": ("rain-window-bokeh", "glass-droplets", "milky-way-alma", "milky-way-timelapse"),
    "kuwai-picks/live/backiee": (
        "cabin-glow-in-a-misty-forest", "golden-light-through-dramatic-blue-clouds",
        "moonlit-waves-beneath-a-turquoise-sky", "neon-drift-through-purple-smoke"),
    "kuwai-picks/live/lively": (
        "cosmic-blue-galaxy-swirl", "lo-fi-mood", "ocean-and-moonlight",
        "peaceful-blue-ocean-and-sky", "silent-garden-night"),
    "kuwai-picks/live/moewalls": (
        "abstract-black-liquid-texture", "abstract-dark-blue-waves", "ethereal-moonrise-over-grim-peaks",
        "giant-black-hole-gargantua", "monochrome-midnight-horizon-stars", "moonlit-ocean",
        "rainy-day-zhangjiajie-mountains"),
    "kuwai-picks/live/wallsflow": (
        "aurora-forest-night", "campfire-under-the-northern-lights", "misty-lakeside-pavilion",
        "winter-night-gothic-castle"),
}
OPTIMIZED = {
    "cabin-glow-in-a-misty-forest": "cabin-glow-misty-forest",
    "moonlit-waves-beneath-a-turquoise-sky": "moonlit-waves",
    "ocean-and-moonlight": "moonlit-waves",
    "cosmic-blue-galaxy-swirl": "blue-galaxy-swirl",
    "abstract-black-liquid-texture": "black-liquid",
    "abstract-dark-blue-waves": "dark-blue-waves",
    "ethereal-moonrise-over-grim-peaks": "moonrise-grim-peaks",
    "monochrome-midnight-horizon-stars": "monochrome-midnight-horizon",
    "campfire-under-the-northern-lights": "campfire-northern-lights",
    "winter-night-gothic-castle": "winter-gothic-castle",
}


def local_file(path):
    return path.is_file() and os.path.realpath(path) == str(path) and os.access(path, os.R_OK)


def live_picks(existing):
    seen = set()
    for path in existing:
        stem = re.sub(r"^\d+-", "", Path(path).stem.lower())
        seen.add(OPTIMIZED.get(stem, stem))
    for folder, names in LIVE.items():
        for name in names:
            key = OPTIMIZED.get(name, name)
            path = Path.home() / "Downloads" / folder / (name + ".mp4")
            if key not in seen and local_file(path):
                seen.add(key)
                yield path


def still_picks(existing, themes, home):
    home = Path(home)
    root = home / "Downloads/kuwai-picks/still"
    manifest = root / "MANIFEST.tsv"
    if not local_file(manifest):
        return []
    try:
        with manifest.open("rb") as stream:
            rows = stream.read(65536).decode("utf-8").splitlines()
    except (OSError, UnicodeError):
        return []
    picks = {}
    for row in rows:
        fields = row.split("\t")
        if len(fields) < 2 or not re.fullmatch(r"[a-z]+(?:-[a-z]+)*", fields[0]):
            continue
        match = re.fullmatch(r"wallhaven-([a-z0-9]{6})\.(?:jpg|png)", fields[1])
        if match and local_file(path := root / fields[0] / fields[1]):
            picks[match[1]] = path
    for item in existing:
        picks.pop(Path(item).stem.split("-")[-1], None)
    if not picks:
        return []
    for folder, pattern in ((Path(themes), "*/wallpapers/*"), (home / "Pictures/wallpapers", "*/*")):
        for path in sorted(folder.glob(pattern), key=lambda found: found.parts):
            key = path.stem.split("-")[-1]
            if key in picks and path.suffix.lower() in (".jpg", ".jpeg", ".png", ".webp") and path.is_file() and not path.is_symlink():
                picks[key] = path
    return [{"name": path.stem, "path": os.path.realpath(path)} for path in picks.values()]


if __name__ == "__main__":
    for pick in live_picks(sys.argv[1:]):
        sys.stdout.buffer.write(os.fsencode(pick) + b"\0")
