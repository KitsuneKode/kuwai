"""Read-only, same-user process references. Never log or persist command lines."""
import os
from pathlib import Path


def busy_paths(paths, proc=Path("/proc")):
    roots = {}
    for p in paths:
        orig = str(p)
        for cand in {os.path.realpath(p), os.path.abspath(p)}:
            roots.setdefault(cand, []).append(orig)
    if not roots:
        return set()
    busy = set()
    def check(value):
        if value.endswith(" (deleted)"):
            value = value[:-10]
        if value.startswith("/"):
            for root, originals in roots.items():
                if value == root or value.startswith(root + "/"):
                    busy.update(originals)

    try:
        processes = list(proc.iterdir())
    except OSError:
        return {str(p) for p in paths}
    for pid in processes:
        if not pid.name.isdigit() or pid.name == str(os.getpid()):
            continue
        try:
            if pid.stat().st_uid != os.getuid():
                continue
            for field in ("exe", "cwd"):
                try:
                    check(os.readlink(pid / field))
                except OSError:
                    pass
            args = (pid / "cmdline").read_bytes().split(b"\0")
            if not any(a.endswith((b"/kuwai-job", b"/kuwai-cleanup", b"/kuwai-sweep", b"/kuwai-storage")) for a in args[:3]):
                for arg in args:
                    check(os.fsdecode(arg).split("=", 1)[-1])
            with (pid / "maps").open(errors="replace") as mapping:
                for line in mapping:
                    offset = line.find("/")
                    if offset >= 0:
                        check(line[offset:].rstrip())
            for link in (pid / "fd").iterdir():
                try:
                    check(os.readlink(link))
                except OSError:
                    pass
        except OSError:
            continue
    return busy
