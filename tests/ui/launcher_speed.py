#!/usr/bin/env python3
"""How long the launcher takes to open and to answer a key, in a private X server.

  tests/ui/launcher_speed.py [--shell DIR] [--palette FILE] [--runs N]

Nothing reaches the session: its own X server, bus, home and process space.
"best" is the quickest of each word's repeats, averaged: the figure to compare
on a busy machine. "found" is how many rows each word found and "passes" how
many times one key ran the search: a quick run that finds nothing, or a search
that runs twice, shows there.
"""
import argparse
import os
import re
import shutil
import statistics
import subprocess
import tempfile
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]


def once(shell, palette, work, fixture="launcher-speed.qml", text=None, screen="1100x700", seconds=100, extra=None):
    stage = work / "shell"
    shutil.copytree(shell, stage)
    (stage / fixture).write_text(text or (HERE / fixture).read_text())
    passwd = work / "passwd"
    passwd.write_text(f"tester:x:{os.getuid()}:{os.getgid()}::/home/test:/bin/sh\n")
    args = ["bwrap", "--unshare-all", "--die-with-parent", "--new-session", "--clearenv",
            "--ro-bind", "/usr", "/usr", "--symlink", "usr/bin", "/bin", "--symlink", "usr/lib", "/lib",
            "--symlink", "usr/lib", "/lib64", "--dir", "/etc", "--ro-bind", "/etc/fonts", "/etc/fonts",
            "--ro-bind", str(passwd), "/etc/passwd", "--dir", "/etc/dbus-1", "--proc", "/proc", "--dev", "/dev",
            "--tmpfs", "/run", "--tmpfs", "/tmp", "--tmpfs", "/home", "--ro-bind", str(stage), "/app/shell", "--symlink", "../shell", "/app/qml/qs", "--chdir", "/app"]
    if palette:
        args += ["--ro-bind", str(palette), "/app/palette.json"]
    env = dict(PATH="/usr/bin:/bin", HOME="/home/test", LANG="C.UTF-8", XDG_RUNTIME_DIR="/run/test", QT_QPA_PLATFORM="xcb",
               __EGL_VENDOR_LIBRARY_FILENAMES="/usr/share/glvnd/egl_vendor.d/50_mesa.json", __GLX_VENDOR_LIBRARY_NAME="mesa",
               LIBGL_ALWAYS_SOFTWARE="true", DISPLAY=":99", KUWAI_ROOT="/app", QML_IMPORT_PATH="/app/qml", KUWAI_REDUCE_MOTION="1", **(extra or {}))
    for key, value in env.items():
        args += ["--setenv", key, value]
    args += ["sh", "-ec", "mkdir -m700 /home/test /run/test; mkdir -p /run/test/kuwai; mkdir -m1777 /tmp/.X11-unix; "
             "if [ -e /app/palette.json ]; then cp /app/palette.json /run/test/kuwai/palette.json; fi; "
             "Xvfb :99 -screen 0 " + screen + "x24 -nolisten tcp 2>/dev/null & sleep .4; "
             "exec dbus-run-session -- timeout " + str(seconds) + " qs -p /app/shell/" + fixture]
    run = subprocess.run(args, capture_output=True, text=True, timeout=seconds + 10)
    return run.stdout + run.stderr


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--shell", type=Path, default=ROOT / "shell")
    parser.add_argument("--palette", type=Path)
    parser.add_argument("--runs", type=int, default=3)
    args = parser.parse_args()
    seen = {}
    for _ in range(args.runs):
        with tempfile.TemporaryDirectory(prefix="kw-speed-") as work:
            log = once(args.shell.resolve(), args.palette, Path(work))
        found = re.findall(r"SPEED (\w+) n=\d+ median=(\d+) p90=(\d+) mean=([\d.]+) best=([\d.]+)", log)
        if not found:
            print(log[-4000:])
            return 1
        for name, *values in found:
            seen.setdefault(name, []).append([float(v) for v in values])
        for line in ("rows", "found", "passes"):
            print(re.search(rf"SPEED {line}.*", log).group(0))
    for name, values in seen.items():
        median, p90, mean = (statistics.median(v[i] for v in values) for i in range(3))
        best = min(v[3] for v in values)
        print(f"{name:<10} median {median:g} ms   p90 {p90:g} ms   mean {mean:g} ms   best {best:g} ms")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
