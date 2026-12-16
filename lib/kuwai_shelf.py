import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile


def files(items):
    if not isinstance(items, list):
        return []
    return list(dict.fromkeys(p for p in items if isinstance(p, str) and p.startswith("/")
                              and not any(c in p for c in "\0\r\n") and os.path.exists(p)))[-20:]


def save(path, items):
    path.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
    with tempfile.NamedTemporaryFile(dir=path.parent, delete=False) as out:
        try:
            out.write(json.dumps(items).encode())
            out.flush()
            os.fsync(out.fileno())
            os.replace(out.name, path)
        finally:
            Path(out.name).unlink(missing_ok=True)


def load(path):
    try:
        with os.fdopen(os.open(path, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK)) as src:
            original = json.load(src)
    except (FileNotFoundError, ValueError):
        return []
    kept = files(original)
    if kept != original or path.stat().st_mode & 0o077:
        save(path, kept)
    return kept


def share(path):
    if not os.path.isabs(path) or not os.path.isfile(path) or not os.access(path, os.R_OK):
        return 2
    try:
        result = subprocess.run(["kdeconnect-cli", "-a", "--id-only"], capture_output=True,
                                text=True, timeout=6, check=True)
        devices = result.stdout.strip().splitlines()
        if not devices:
            return 3
        if len(devices) != 1:
            return 4
        subprocess.run(["kdeconnect-cli", "-d", devices[0], "--share", path],
                       capture_output=True, timeout=15, check=True)
    except FileNotFoundError:
        return 5
    except (OSError, subprocess.SubprocessError):
        return 6
    return 0


if __name__ == "__main__":
    action, target = sys.argv[1:]
    if action == "share":
        sys.exit(share(target))
    if action == "load":
        print(json.dumps(load(Path(target))))
    elif action == "save":
        save(Path(target), files(json.load(sys.stdin)))
