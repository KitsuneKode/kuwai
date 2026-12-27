import json
import os
from pathlib import Path
import sys
import tempfile


def save(keys):
    if not isinstance(keys, list) or not all(isinstance(k, str) and 0 < len(k) <= 1024 for k in keys):
        raise ValueError
    directory = Path(os.environ.get("XDG_STATE_HOME") or Path.home() / ".local/state") / "kuwai"
    directory.mkdir(parents=True, exist_ok=True, mode=0o700)
    fd, tmp = tempfile.mkstemp(dir=directory, prefix=".finished-")
    try:
        with os.fdopen(fd, "w") as f:
            os.fchmod(f.fileno(), 0o600)
            json.dump(keys[-512:], f, separators=(",", ":"))
            f.flush()
            os.fsync(f.fileno())
        os.replace(tmp, directory / "finished.json")
    finally:
        Path(tmp).unlink(missing_ok=True)


if __name__ == "__main__":
    save(json.load(sys.stdin))
