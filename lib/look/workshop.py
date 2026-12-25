"""The video items of Wallpaper Engine that Steam has downloaded, wherever its libraries are.

    workshop.py [FOLDER]    one record per item, NUL-separated: id, video or other, file, title

FOLDER is a Steam folder, a Steam library on another disk, the Workshop folder or one item.
Without it, every Steam folder in its usual places is read, and every library those know.
"""
import json
import os
import re
import sys
from pathlib import Path

APP = "431960"
CONTENT = Path("steamapps/workshop/content") / APP
VIDEOS = {".mp4", ".webm", ".mkv", ".mov", ".avi", ".wmv", ".m4v"}
STEAMS = (".local/share/Steam", ".steam/steam", ".steam/root", ".var/app/com.valvesoftware.Steam/.local/share/Steam",
          ".var/app/com.valvesoftware.Steam/data/Steam", "snap/steam/common/.local/share/Steam")
NO_STEAM = "Steam wasn't found on this computer. If it is on another disk, name its folder: kuwai wall import FOLDER"
NO_ITEMS = ("Steam is here, but it has no Wallpaper Engine items yet. Subscribe to a video wallpaper in the "
            "Steam Workshop, let Steam download it, then try again.")
NOT_HERE = ("There are no Wallpaper Engine items in that folder. Name your Steam folder, a Steam library on "
            "another disk, or the Workshop folder that ends in " + APP + ".")


def libraries(steam):
    found = [steam]
    for listing in ("steamapps/libraryfolders.vdf", "config/libraryfolders.vdf"):
        try:
            text = (steam / listing).read_text(errors="replace")
        except OSError:
            continue
        found += [Path(re.sub(r"\\(.)", r"\1", path)) for path in re.findall(r'"path"\s+"((?:[^"\\]|\\.)*)"', text)]
    return found


def distinct(folders):
    seen = {}
    for folder in folders:
        try:
            if folder.is_dir():
                seen.setdefault(folder.resolve(), folder)
        except OSError:
            continue
    return list(seen)


def workshops(folder):
    if folder.name == APP:
        return [folder]
    inside = [folder / APP, folder / "content" / APP, folder / "workshop/content" / APP]
    return distinct(inside + [library / CONTENT for library in libraries(folder)])


def item(folder):
    try:
        about = json.loads((folder / "project.json").read_text(encoding="utf-8-sig", errors="replace"))
    except (OSError, ValueError):
        return None
    if not isinstance(about, dict):
        return None
    title = " ".join(re.sub(r"[\x00-\x1f\x7f-\x9f]", " ", str(about.get("title") or "")).split())
    name = str(about.get("file") or "")
    if "\0" in name:
        return None
    path = (folder / name).resolve()
    kind = str(about.get("type") or "").lower()
    video = (kind in ("", "video") and path.suffix.lower() in VIDEOS and path.is_relative_to(folder.resolve()) and path.is_file())
    return folder.name, "video" if video else "other", str(path) if video else "", title


def items(folders):
    out = []
    for workshop in folders:
        for folder in sorted(workshop.iterdir(), key=lambda p: (len(p.name), p.name)):
            found = item(folder) if folder.is_dir() else None
            if found:
                out.append(found)
    return out


def find(given, home):
    if given:
        folder = Path(given).expanduser()
        single = item(folder) if folder.is_dir() else None
        found = [single] if single else items(workshops(folder)) if folder.is_dir() else []
        return found, "" if found else NOT_HERE
    steams = distinct([home / place for place in STEAMS])
    found = items(distinct([w for steam in steams for w in workshops(steam)]))
    return found, "" if found else NO_ITEMS if steams else NO_STEAM


def main(argv):
    try:
        found, problem = find(argv[0] if argv else "", Path.home())
    except OSError:
        found, problem = [], "That folder can't be read."
    if problem:
        print(problem, file=sys.stderr)
        return 1
    sys.stdout.buffer.write(b"".join(os.fsencode(field) + b"\0" for record in found for field in record))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
