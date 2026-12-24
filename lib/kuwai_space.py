import ctypes
import math
import os
import re
import shutil
import stat
import subprocess
import time
from pathlib import Path

TMP = Path("/tmp")
ROOT = Path("/")
QUOTACTL_FD = 443
GET_USER_QUOTA = 0x80000700
MANAGED = re.compile(r"kuwai-(?:pytest|ui|rehearsal)-[a-z0-9_]{8}")


def quota(path):
    if os.uname().machine not in ("x86_64", "aarch64", "riscv64"):
        return None
    fd = os.open(path, os.O_DIRECTORY | os.O_NOFOLLOW)
    try:
        data = (ctypes.c_uint64 * 9)()
        if ctypes.CDLL(None).syscall(QUOTACTL_FD, fd, GET_USER_QUOTA, os.getuid(), ctypes.byref(data)) == 0:
            return data[0] * 1024, data[2], data[3], data[5]
    finally:
        os.close(fd)
    return None


def usage(path):
    fs = os.statvfs(path)
    free = fs.f_bavail * fs.f_frsize
    used = (fs.f_blocks - fs.f_bfree) * fs.f_frsize
    limits = [("space", used + free, used), ("files", fs.f_files, fs.f_files - fs.f_favail)]
    q = quota(path)
    if q:
        block_limit = q[0] // fs.f_frsize * fs.f_frsize
        limits.extend([("personal space", block_limit, q[1]), ("personal files", q[2], q[3])])
    choices = [(min(100, used * 100 / total), kind, total, used) for kind, total, used in limits if total]
    pct, kind, total, used = max(choices)
    return dict(kind=kind, pct=math.ceil(pct), total=total, used=used, free=max(0, total - used))


def temporary():
    try:
        if TMP.stat().st_dev == ROOT.stat().st_dev:
            return None
        return usage(TMP)
    except (OSError, ValueError):
        return None


def size(n):
    if n < 1024 ** 2:
        return f"{n // 1024} KiB"
    if n < 1024 ** 3:
        return f"{n / 1024 ** 2:.0f} MiB"
    return f"{n / 1024 ** 3:.1f} GiB"


def sources(path, detailed):
    if path == TMP:
        folders = [TMP]
    else:
        folders = [Path("/var/cache/pacman/pkg"), Path("/var/tmp"), Path.home() / ".cache", Path("/var/log")]
    try:
        folders = [p for p in folders if p.is_dir() and not p.is_symlink() and p.stat().st_dev == path.stat().st_dev]
        if not folders:
            return ""
        cmd = ["nice", "-n", "15", "ionice", "-c", "3", "du", "-x", "-B1", "--null",
               "--max-depth=1" if path == TMP else "--summarize", "--", *folders]
        try:
            scan = subprocess.run(cmd, capture_output=True, timeout=8 if detailed else 1)
            out, partial = scan.stdout, scan.returncode != 0
        except subprocess.TimeoutExpired as exc:
            out, partial = exc.stdout or b"", True
    except OSError:
        return ""
    amounts = {}
    for row in out.split(b"\0")[:-1]:
        count, _, name = row.partition(b"\t")
        if not count.isdigit():
            continue
        entry = Path(os.fsdecode(name))
        if entry == TMP:
            continue
        if path == TMP:
            label = "kuwai test folders" if MANAGED.fullmatch(entry.name) else "other temporary folders"
        else:
            label = {"/var/cache/pacman/pkg": "package downloads", "/var/tmp": "persistent temporary files",
                     "/var/log": "logs"}.get(str(entry), "your app caches")
        amounts[label] = amounts.get(label, 0) + int(count)
    summary = ", ".join(f"{key} {size(n)}" for key, n in sorted(amounts.items(), key=lambda pair: -pair[1]) if n)
    return ("Partial scan · " if partial and summary else "") + summary


def checks(detailed=False):
    for name, path, label, threshold in (("temporary", TMP, "Temporary files", 90), ("disk-space", ROOT, "System disk", 92)):
        try:
            row = temporary() if path == TMP else usage(path)
        except (OSError, ValueError):
            yield name, "skipped", f"Could not measure {label.lower()}", ""
            continue
        if not row:
            continue
        pct, kind = row["pct"], row["kind"]
        left = f"{row['free']} files" if kind.endswith("files") else size(row["free"])
        warn = pct >= threshold
        detail = sources(path, detailed) if warn or detailed else ""
        state = "full" if not row["free"] else "almost full" if warn else "in use"
        kind = {"personal files": "your file allowance", "personal space": "your allowance",
                "files": "file count", "space": "space"}[kind]
        message = f"{label} · {kind} {state} ({pct}%, {left} left)"
        if detail:
            message += " · " + detail
        fix = "Review with kuwai doctor --space --clean" if path == TMP else "Review app caches in Cleanup → Caches"
        yield name, "warn" if warn else "ok", message, fix if warn else ""


def candidate(folder):
    import kuwai_leftovers as leftovers
    from kuwai_cleanup_safety import removal_guard
    if TMP.is_symlink() or folder.parent != TMP or not MANAGED.fullmatch(folder.name):
        return None
    try:
        info = folder.lstat()
        if (not stat.S_ISDIR(info.st_mode) or info.st_uid != os.getuid() or info.st_mode & 0o077
                or info.st_dev != TMP.stat().st_dev or time.time() - info.st_mtime < 86400):
            return None
        marker = folder / leftovers.OWNER
        claim = marker.lstat()
        if not stat.S_ISREG(claim.st_mode) or claim.st_uid != os.getuid() or claim.st_size > 128:
            return None
        pid, ticks, space = marker.read_text().split()
        if (not pid.isdecimal() or not ticks.isdecimal() or not int(pid) or not int(ticks) or space == "?" or space != leftovers.pid_space()
                or leftovers.owner_alive(folder) is not False or Path(f"/proc/{pid}").exists()):
            return None
        for line in Path("/proc/self/mountinfo").read_text().splitlines():
            if Path(line.split()[4]).is_relative_to(folder):
                return None
        if removal_guard(folder):
            return None
        return (info.st_dev, info.st_ino, info.st_ctime_ns, claim.st_ctime_ns)
    except (OSError, ValueError, IndexError):
        return None


def review():
    from kuwai_in_use import busy_paths
    if not os.geteuid() or not shutil.rmtree.avoids_symlink_attacks:
        print("Cannot safely remove temporary folders in this session.")
        return 1
    try:
        items = {p: key for p in TMP.iterdir() if (key := candidate(p))}
        for path in busy_paths(items):
            items.pop(Path(path), None)
        if not items:
            print("No abandoned kuwai test folders to remove.")
        for folder in items:
            print(f"Abandoned test folder · {folder}")
        for folder, key in items.items():
            if input(f"Permanently remove {folder.name}? Type yes: ").strip() != "yes":
                continue
            if not busy_paths([folder]) and candidate(folder) == key:
                shutil.rmtree(folder)
                print("Removed.")
            else:
                print("Changed or in use. Kept.")
    except (EOFError, OSError):
        print("Review stopped.")
        return 1
    print("For app caches, open Cleanup → Caches and confirm each item there.")
    return 0
