"""Every process as /proc has it now: number, parent, start time, owner, clock and command line.

A process is always the pair of its number and its start time: the kernel hands a number out again."""
import os
import re

TICK = os.sysconf("SC_CLK_TCK")
PAGE = os.sysconf("SC_PAGE_SIZE")
ME = os.getuid()


def read(path):
    with open(path) as f:
        return f.read()


def full_name(comm, cmd):
    """The kernel keeps 15 letters of a name; the command line has the rest."""
    if len(comm) == 15 and cmd.split():
        first = os.path.basename(cmd.split()[0])
        if comm.split() and first.startswith(comm.split()[0]):
            return first
    return comm


class Proc:
    __slots__ = ("pid", "ppid", "start", "comm", "ticks", "rss", "state", "uid", "argv", "name")

    @property
    def ident(self):
        return "%d:%d" % (self.pid, self.start)

    @property
    def cmd(self):
        return " ".join(self.argv)


def parse_stat(text):
    rest = text[text.rindex(")") + 2:].split()
    return {"comm": text[text.index("(") + 1:text.rindex(")")], "state": rest[0], "ppid": int(rest[1]),
            "ticks": int(rest[11]) + int(rest[12]), "start": int(rest[19]), "rss": int(rest[21]) * PAGE}


def argv_of(root, pid):
    try:
        with open("%s/%d/cmdline" % (root, pid), "rb") as f:
            return [a.decode(errors="replace") for a in f.read().split(b"\0") if a]
    except OSError:
        return []


def look(pid, root="/proc"):
    """One process as it is this moment, or None once it is gone (a zombie is gone: it has nothing left to stop)."""
    try:
        st = parse_stat(read("%s/%d/stat" % (root, pid)))
        uid = os.stat("%s/%d" % (root, pid)).st_uid
    except (OSError, ValueError, IndexError):
        return None
    if st["state"] in "ZX":
        return None
    p = Proc()
    p.pid, p.uid = pid, uid
    for k, v in st.items():
        setattr(p, k, v)
    p.argv = argv_of(root, pid)
    p.name = full_name(p.comm, p.cmd)
    return p


class Table:
    """All processes, read again on each scan; a command line is read twice at most, since a program can replace itself."""

    def __init__(self, root="/proc"):
        self.root = root
        self.procs = {}

    def scan(self):
        before, now = self.procs, {}
        try:
            entries = os.listdir(self.root)
        except OSError:
            entries = []
        for d in entries:
            if not d.isdigit():
                continue
            pid = int(d)
            try:
                st = parse_stat(read("%s/%s/stat" % (self.root, d)))
            except (OSError, ValueError, IndexError):
                continue
            if st["state"] in "ZX":
                continue
            old = before.get(pid)
            if old and old.start == st["start"] and old.comm == st["comm"]:
                old.ppid, old.ticks, old.rss, old.state = st["ppid"], st["ticks"], st["rss"], st["state"]
                now[pid] = old
                continue
            p = look(pid, self.root)
            if p:
                now[pid] = p
        self.procs = now
        return now

    def children(self):
        kids = {}
        for p in self.procs.values():
            kids.setdefault(p.ppid, []).append(p.pid)
        return kids


def subtree(root_pid, kids):
    out, todo, seen = [], [root_pid], set()
    while todo:
        pid = todo.pop()
        if pid in seen:
            continue
        seen.add(pid)
        out.append(pid)
        todo.extend(kids.get(pid, []))
    return out


def ancestors(pid=None, root="/proc"):
    """This process and everything above it: what must never be stopped from here."""
    out, pid = set(), pid or os.getpid()
    while pid > 1 and pid not in out:
        out.add(pid)
        try:
            pid = parse_stat(read("%s/%d/stat" % (root, pid)))["ppid"]
        except (OSError, ValueError, IndexError):
            break
    return out


def uptime(root="/proc"):
    try:
        return float(read(root + "/uptime").split()[0])
    except (OSError, ValueError, IndexError):
        return 0.0


def ram(root="/proc"):
    """How much memory the machine has, in bytes (0 when it can't be read)."""
    try:
        return int(read(root + "/meminfo").split("MemTotal:")[1].split()[0]) * 1024
    except (OSError, ValueError, IndexError):
        return 0


def held(root, pid, rss):
    """(bytes that can't be dropped, bytes swapped out). A shared page is split between those who share it. A process
    that won't show its map (another user's) counts its resident pages, and no swap."""
    try:
        f = {}
        for line in read("%s/%d/smaps_rollup" % (root, pid)).splitlines():
            k, _, rest = line.partition(":")
            if k in ("Pss", "Pss_Anon", "Pss_Shmem", "SwapPss"):
                f[k] = int(rest.split()[0]) * 1024
        if "Pss" in f:
            return (f["Pss_Anon"] + f.get("Pss_Shmem", 0) if "Pss_Anon" in f else f["Pss"]), f.get("SwapPss", 0)
    except (OSError, ValueError, IndexError):
        pass
    return rss, 0


def words_of(unit_part):
    """A systemd name as it was before it was escaped."""
    return re.sub(r"\\x([0-9a-fA-F]{2})", lambda m: chr(int(m.group(1), 16)), unit_part)
