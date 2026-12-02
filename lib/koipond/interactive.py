import fcntl
import re
import subprocess
import sys
import tempfile
from pathlib import Path

from render import CACHE, REVISION, bundle


def prepare():
    cache = CACHE / "kw" / "koipond"
    cache.mkdir(parents=True, exist_ok=True)
    output = page_path()
    entry = Path(__file__).with_name("interactive.jsx")
    built_after = max(Path(__file__).stat().st_mtime_ns, entry.stat().st_mtime_ns)
    if output.is_file() and output.stat().st_mtime_ns >= built_after:
        return output
    with (cache / "render.lock").open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        if output.is_file() and output.stat().st_mtime_ns >= built_after:
            return output
        script = bundle(cache, entry, ("--alias:koipond=./wallpaper/pond/index.ts",))
        markup = (cache / "source" / REVISION / "wallpaper/web/index.html").read_bytes()
        tag = b'<script type="module" src="./main.tsx"></script>'
        if markup.count(tag) != 1:
            raise ValueError("Wallpaper template has no entry script")
        policy = b'''<meta http-equiv="Content-Security-Policy" content="default-src 'none'; script-src 'unsafe-inline'; style-src 'unsafe-inline'; img-src data: blob:">'''
        markup = markup.replace(b"<head>", b"<head>" + policy + b"<style>#edge{display:none}</style>", 1)
        script = re.sub(br"</script", lambda match: br"<\/" + match[0][2:], script, flags=re.I)
        with tempfile.TemporaryDirectory(dir=cache) as stage:
            staged = Path(stage) / output.name
            staged.write_bytes(markup.replace(tag, b"<script>" + script + b"</script>", 1))
            staged.rename(output)
    return output


def page_path():
    return CACHE / "kw" / "koipond" / f"interactive-{REVISION}.html"


if __name__ == "__main__":
    try:
        path = page_path() if sys.argv[1:] == ["--path"] else prepare()
        if not path.is_file():
            sys.exit(1)
        print(path)
    except (OSError, ValueError, subprocess.CalledProcessError) as error:
        print(f"{error}", file=sys.stderr)
        sys.exit(1)
