"""What a copy leaves in clipboard history (`kuwai-clip store`, fed by kuwai-clipboard.service).

A copy a password manager marks as secret is never kept. wl-paste says so in
CLIPBOARD_STATE (`sensitive`; `clear` when the clipboard was cleared), and the
offer itself carries `x-kde-passwordManagerHint` (KeePassXC, Bitwarden, KDE
apps) or a password-manager type: either way the bytes are read only to be
thrown away, never written to disk or handed to cliphist.

Everything else is read in memory up to the largest single item allowed, and
the rest of an oversized copy is drained, so a 2 GB blob costs neither memory
nor disk. Text and images keep separate budgets, per item and in total, so a
few screenshots can never push every line of text out of history:

  text    1 MiB an item, 16 MiB in all
  images  32 MiB an item, 256 MiB in all

Sizes are kept in a ledger beside history (id, kind, bytes: never content).
After each store the oldest entries of a kind over its total are deleted from
cliphist; entries stored before the ledger existed count as nothing.
"""
from __future__ import annotations

import fcntl
import hashlib
import os
import re
import subprocess
import sys
import tempfile
import time

MIB = 1 << 20
BUDGETS = {
    "text": {"item": 1 * MIB, "total": 16 * MIB},
    "image": {"item": 32 * MIB, "total": 256 * MIB},
}
READ_CAP = max(b["item"] for b in BUDGETS.values())
SECRET_TYPE = re.compile(r"password-?manager", re.I)
SECRET_STATES = {"sensitive", "clear"}
ID = re.compile(r"^[0-9]{1,12}$")
IMAGE_MAGIC = (
    b"\x89PNG\r\n\x1a\n", b"\xff\xd8\xff", b"GIF87a", b"GIF89a", b"BM", b"II*\x00", b"MM\x00*",
)


def is_secret(types, state=""):
    """A copy a password manager marked, by wl-paste's state or the offer's types."""
    if (state or "").strip().lower() in SECRET_STATES:
        return True
    return any(SECRET_TYPE.search(t) for t in types or ())


def kind_of(head):
    if any(head.startswith(m) for m in IMAGE_MAGIC):
        return "image"
    if head[:4] == b"RIFF" and head[8:12] == b"WEBP":
        return "image"
    if len(head) >= 12 and head[4:12] in (b"ftypavif", b"ftypheic", b"ftypmif1"):
        return "image"
    return "text"


def read_capped(stream, cap=None, chunk=1 << 16):
    """Up to cap + 1 bytes kept (none for a negative cap); the rest read and dropped. Returns (data, total size)."""
    buf = bytearray()
    total = 0
    while True:
        block = stream.read(chunk)
        if not block:
            break
        total += len(block)
        if cap is None and total >= 16:
            cap = BUDGETS[kind_of(bytes(buf) + block[:16])]["item"]
        room = (READ_CAP if cap is None else cap) + 1 - len(buf)
        if room > 0:
            buf += block[:room]
    return buf, total


def drain(stream):
    return read_capped(stream, cap=-1)[1]


def fits(kind, size):
    return 0 < size <= BUDGETS[kind]["item"]


def read_ledger(path):
    out = {}
    try:
        with open(path, encoding="utf-8") as f:
            for line in f:
                parts = line.rstrip("\n").split("\t")
                if len(parts) == 3 and ID.match(parts[0]) and parts[1] in BUDGETS and parts[2].isdigit():
                    out[parts[0]] = (parts[1], int(parts[2]))
    except OSError:
        pass
    return out


def replace_text(path, text):
    fd, tmp = tempfile.mkstemp(dir=os.path.dirname(path) or ".")
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as f:
            f.write(text)
        os.replace(tmp, path)
    finally:
        if os.path.exists(tmp):
            os.unlink(tmp)


def write_ledger(path, live, ledger):
    replace_text(path, "".join(f"{i}\t{ledger[i][0]}\t{ledger[i][1]}\n" for i in reversed(live) if i in ledger))


def stamp(path, live, now):
    times = {}
    try:
        with open(path, encoding="ascii", errors="ignore") as f:
            for line in f:
                key, _, value = line.strip().partition("\t")
                if ID.fullmatch(key) and value.isdigit():
                    times[key] = value
    except FileNotFoundError:
        pass
    times[live[0]] = str(now)
    replace_text(path, "".join(f"{i}\t{times[i]}\n" for i in reversed(live[:1200]) if i in times))


def evict(live, ledger, budgets=None):
    """Ids to delete, newest kept first, so each kind stays within its total."""
    budgets = budgets or BUDGETS
    used = {k: 0 for k in budgets}
    out = []
    for i in live:
        if i not in ledger:
            continue
        kind, size = ledger[i]
        if used[kind] + size > budgets[kind]["total"]:
            out.append(i)
            continue
        used[kind] += size
    return out


def live_ids(listing):
    ids = []
    for line in listing.splitlines():
        i = line.split("\t", 1)[0]
        if ID.match(i):
            ids.append(i)
    return ids


def run(cmd, data=None, timeout=10):
    try:
        return subprocess.run(cmd, input=data, capture_output=True, timeout=timeout)
    except (OSError, subprocess.TimeoutExpired):
        return None


def offered_types():
    r = run(["wl-paste", "--list-types"], timeout=1)
    if r is None or r.returncode != 0:
        return []
    return r.stdout.decode("utf-8", "replace").splitlines()


def delete_entries(ids):
    if not ids:
        return set()
    result = run(["cliphist", "delete"], data="".join(f"{i}\t\n" for i in ids).encode())
    if len(ids) == 1:
        return set(ids) if result and result.returncode == 0 else set()
    listing = run(["cliphist", "list"])
    if listing is None or listing.returncode:
        return set()
    remaining = set(live_ids(listing.stdout.decode("utf-8", "replace"))).intersection(ids)
    deleted = set(ids) - remaining
    for i in remaining:
        result = run(["cliphist", "delete"], data=f"{i}\t\n".encode())
        if result and result.returncode == 0:
            deleted.add(i)
    return deleted


def store(stream, cache, ledger_path, env=None):
    """One copy in. Returns what happened, for the log and the tests."""
    env = os.environ if env is None else env
    types = [] if is_secret((), env.get("CLIPBOARD_STATE", "")) else offered_types()
    if not types or is_secret(types):
        drain(stream)
        return "secret"
    data, size = read_capped(stream)
    if size == 0:
        return "empty"
    if size <= 4096 and not data.strip():
        return "blank"
    kind = kind_of(data[:16])
    if not fits(kind, size):
        return "too-big"
    os.makedirs(cache, mode=0o700, exist_ok=True)
    folder = os.path.dirname(ledger_path) or "."
    os.makedirs(folder, mode=0o700, exist_ok=True)
    lock = os.open(folder, os.O_RDONLY | os.O_DIRECTORY | os.O_CLOEXEC)
    try:
        fcntl.flock(lock, fcntl.LOCK_EX)
        return commit(data, kind, size, cache, ledger_path, folder)
    finally:
        os.close(lock)


def commit(data, kind, size, cache, ledger_path, folder):
    last = os.path.join(cache, "last.sha256")
    digest = hashlib.sha256(data).hexdigest()
    try:
        with open(last, encoding="utf-8") as f:
            if f.read().strip() == digest:
                return "same"
    except OSError:
        pass
    now = time.time_ns() // 1_000_000
    r = run(["cliphist", "store"], data=data)
    if r is None or r.returncode != 0:
        return "failed"
    listing = run(["cliphist", "list"])
    if listing is None or listing.returncode != 0:
        return "stored"
    live = live_ids(listing.stdout.decode("utf-8", "replace"))
    ledger = read_ledger(ledger_path)
    if live:
        ledger[live[0]] = (kind, size)
    gone = delete_entries(evict(live, ledger))
    if gone:
        thumbs = os.path.join(cache, "thumbs")
        for name in os.listdir(thumbs) if not os.path.islink(thumbs) and os.path.isdir(thumbs) else ():
            if name.split(".", 1)[0] in gone:
                try:
                    os.unlink(os.path.join(thumbs, name))
                except OSError:
                    pass
    kept = [i for i in live if i not in gone]
    write_ledger(ledger_path, kept, ledger)
    if kept and kept[0] == live[0]:
        stamp(os.path.join(folder, "times.tsv"), kept, now)
        replace_text(last, digest + "\n")
    return "stored" + (f" evicted {len(gone)}" if gone else "")


def sweep(cache):
    stamp = os.path.join(cache, ".swept")
    now = time.time()
    try:
        try:
            if 0 <= now - os.lstat(stamp).st_mtime < 3600:
                return
        except FileNotFoundError:
            os.mkdir(stamp, 0o700)
        for folder, days in (("thumbs", 7), ("open", 1), ("edit", 1)):
            try:
                directory = os.open(os.path.join(cache, folder), os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW)
            except OSError:
                continue
            try:
                with os.scandir(directory) as files:
                    for entry in files:
                        if entry.is_file(follow_symlinks=False) and now - entry.stat(follow_symlinks=False).st_mtime > days * 86400:
                            os.unlink(entry.name, dir_fd=directory)
            finally:
                os.close(directory)
        os.utime(stamp, follow_symlinks=False)
    except OSError:
        pass


def main(argv=None):
    argv = sys.argv[1:] if argv is None else argv
    if len(argv) == 3 and argv[0] == "store":
        what = store(sys.stdin.buffer, argv[1], argv[2])
        sweep(argv[1])
        if what not in ("stored", "same", "blank", "empty"):
            print(f"kuwai-clip store: {what}", file=sys.stderr)
        return 0
    print("usage: kuwai_clipstore.py store CACHE LEDGER < data", file=sys.stderr)
    return 2


if __name__ == "__main__":
    sys.exit(main())
