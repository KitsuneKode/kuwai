import json
import os
from pathlib import Path
import sys

from kuwai_shelf import save


def store(changes):
    folder = Path(os.getenv("XDG_STATE_HOME") or Path.home() / ".local/state") / "kuwai"
    folder.mkdir(mode=0o700, parents=True, exist_ok=True)
    if folder.is_symlink():
        return
    for name in ("launcher", "panels"):
        path = folder / (name + ".json")
        if name in changes and not path.is_symlink():
            save(path, changes[name])


if __name__ == "__main__":
    store(json.loads(sys.stdin.buffer.readline()))
