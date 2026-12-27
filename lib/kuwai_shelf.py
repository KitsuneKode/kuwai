import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import time


GRACE = 7 * 86400


def files(items, restore=True):
    kept = {}
    now = time.time()
    for item in items:
        path = item.get("path") if isinstance(item, dict) else item
        if not isinstance(path, str) or not path.startswith("/") or any(c in path for c in "\0\r\n"):
            continue
        if path in kept:
            continue
        since = item.get("missing_since") if isinstance(item, dict) else None
        if (restore or since is None) and os.path.exists(path):
            kept[path] = path
            continue
        if not isinstance(since, (float, int)) or not 0 <= since <= now:
            since = now
        if now - since < GRACE:
            kept[path] = {"path": path, "missing_since": since}
    return list(kept.values())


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


def read_state(path):
    candidates = [path]
    if path.name == "drop-shelf.json":
        candidates.append(path.with_name("shelf.json"))
    for src_path in candidates:
        try:
            with os.fdopen(os.open(src_path, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK)) as src:
                original = json.load(src)
            return original if isinstance(original, list) else []
        except FileNotFoundError:
            continue
        except ValueError:
            return []
    return []


def load(path, status=False):
    original = read_state(path)
    kept = files(original)
    if kept != original or (path.exists() and path.stat().st_mode & 0o077):
        save(path, kept)
    active = [item for item in kept if isinstance(item, str)][-200:]
    if status:
        return {"paths": active, "missing": any(isinstance(item, dict) for item in kept)}
    return active


def update(path, payload):
    items = payload.get("paths") if isinstance(payload, dict) else payload
    reset = payload.get("clear") if isinstance(payload, dict) else payload == []
    if not isinstance(items, list):
        raise ValueError
    previous = [] if reset else read_state(path)
    current = files(items)[-200:]
    active = {item for item in current if isinstance(item, str)}
    retained = [item for item in previous if isinstance(item, dict) and isinstance(item.get("path"), str)
                and item.get("missing_since") is not None and item["path"] not in active]
    kept = files(retained + current, restore=False)
    save(path, kept)
    return any(isinstance(item, dict) for item in kept)


def share(*paths):
    if not paths:
        return 2
    for path in paths:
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
        for path in paths:
            subprocess.run(["kdeconnect-cli", "-d", devices[0], "--share", path],
                           capture_output=True, timeout=15, check=True)
    except FileNotFoundError:
        return 5
    except (OSError, subprocess.SubprocessError):
        return 6
    return 0


if __name__ == "__main__":
    action, *targets = sys.argv[1:]
    if action == "phone":
        import asyncio
        from kuwai_phone import main
        sys.exit(asyncio.run(main()))
    if action == "share":
        sys.exit(share(*targets))
    target = targets[0]
    if action in ("load", "status"):
        print(json.dumps(load(Path(target), action == "status")))
    elif action == "save":
        print(json.dumps(update(Path(target), json.load(sys.stdin))))
