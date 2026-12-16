import json
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
SURFACES = json.loads((Path(__file__).with_name("surfaces.json")).read_text())


def surface_files(path):
    key = str(path)
    if not key.startswith("shell/"):
        key = "shell/" + key
    return [key, *SURFACES.get(key, [])]


def surface(path):
    return "\n".join((ROOT / f).read_text() for f in surface_files(path))
