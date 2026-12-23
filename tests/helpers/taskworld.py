"""A made-up machine for lib/tasks: cgroups, processes, sockets and projects in a folder of the test's own."""
import os
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "lib"))
from tasks.rows import Sampler  # noqa: E402

PAGE = os.sysconf("SC_PAGE_SIZE")
TICK = os.sysconf("SC_CLK_TCK")


class World:
    def __init__(self, base):
        self.base, self.cg, self.proc, self.home = base, base / "cg", base / "proc", base / "home"
        self.system = base / "system"
        (self.cg / "app.slice").mkdir(parents=True)
        for d in (self.proc, self.home, self.system):
            d.mkdir()
        (self.proc / "uptime").write_text("1000 0\n")
        self.sockets = {"tcp": [], "tcp6": []}

    def unit(self, name, pids, usec=0, slice="app.slice", top=None):
        d = (top or self.cg) / slice / name
        d.mkdir(parents=True, exist_ok=True)
        (d / "cpu.stat").write_text("usage_usec %d\nuser_usec 0\nsystem_usec 0\n" % usec)
        (d / "cgroup.procs").write_text("".join("%d\n" % p for p in pids))
        return d

    def process(self, pid, comm, ppid=1, start=100, cmd=None, cwd=None, pss=None, anon=None, shmem=0, swap=0, rss=0, ticks=0):
        d = self.proc / str(pid)
        (d / "fd").mkdir(parents=True, exist_ok=True)
        argv = cmd if isinstance(cmd, list) else (cmd or comm).split(" ")
        (d / "cmdline").write_bytes(b"\0".join(a.encode() for a in argv) + b"\0")
        fields = ["S", str(ppid)] + ["0"] * 20
        fields[11], fields[19], fields[21] = str(ticks), str(start), str(rss)
        (d / "stat").write_text("%d (%s) %s\n" % (pid, comm[:15], " ".join(fields)))
        if cwd and not (d / "cwd").is_symlink():
            (d / "cwd").symlink_to(cwd)
        if pss is not None:
            text = "Rss: 1 kB\nPss:   %d kB\n" % pss
            if anon is not None:
                text += "Pss_Anon: %d kB\nPss_File: %d kB\nPss_Shmem: %d kB\nSwapPss: %d kB\n" % (anon, pss - anon - shmem, shmem, swap)
            (d / "smaps_rollup").write_text(text)
        return pid

    def listen(self, port, pids=(), host="0100007F", uid=None, family="tcp"):
        inode = 5000 + sum(len(v) for v in self.sockets.values())
        self.sockets[family].append("  0: %s:%04X 00000000:0000 0A 0:0 0:0 0 %d 0 %d 1" % (host, port, os.getuid() if uid is None else uid, inode))
        (self.proc / "net").mkdir(exist_ok=True)
        for name, lines in self.sockets.items():
            (self.proc / "net" / name).write_text("head\n" + "\n".join(lines) + "\n")
        for pid in pids:
            (self.proc / str(pid) / "fd" / str(inode)).symlink_to("socket:[%d]" % inode)

    def session(self, pids, name="session-4.scope"):
        d = self.cg.parent / name
        d.mkdir(exist_ok=True)
        (d / "cgroup.procs").write_text("".join("%d\n" % p for p in pids))

    def project(self, name, *inside):
        d = self.home / name
        (d / ".git").mkdir(parents=True, exist_ok=True)
        for x in inside:
            d = d / x
        d.mkdir(parents=True, exist_ok=True)
        return d

    def worktree(self, project, folder, branch=""):
        kept = self.home / project / ".git" / "worktrees" / folder
        kept.mkdir(parents=True)
        (kept / "HEAD").write_text("ref: refs/heads/%s\n" % branch if branch else "0123456789\n")
        d = self.home / "trees" / folder
        d.mkdir(parents=True)
        (d / ".git").write_text("gitdir: %s\n" % kept)
        return d

    def sampler(self, **more):
        s = Sampler(str(self.cg), str(self.proc), 8, more.pop("mem_every", 5.0), system_root=str(self.system), home=str(self.home), **more)
        s.own = "none"
        return s

    def rows(self, **more):
        return {r["key"]: r for r in self.sampler(**more).sample(now=0.0)["units"]}
