"""Stopping one row: asked nicely, watched, forced only when a person says so, and told as it went.

A target is looked up again from what is running now, so a number the kernel has handed to something else is never
signalled: the process is pinned first, then its start time is read, then the signal goes to the pin."""
import errno
import os
import select
import signal
import subprocess
import time

from . import guard, names, ports, units
from .table import ME, look, subtree

STUCK, AFTER, LATER, PATIENCE = 4.0, 3.5, 0.7, 300.0


def send(pid, start, sig, root="/proc"):
    """"sent", "gone" (it ended, or the number is another process now) or "denied"."""
    try:
        pin = os.pidfd_open(pid)
    except ProcessLookupError:
        return "gone"
    except OSError as e:
        return "denied" if e.errno == errno.EPERM else "gone"
    try:
        now = look(pid, root)
        if now is None or now.start != start:
            return "gone"
        if now.uid != ME:
            return "denied"
        signal.pidfd_send_signal(pin, sig)
        if sig == signal.SIGTERM and now.state == "T":
            signal.pidfd_send_signal(pin, signal.SIGCONT)
        return "sent"
    except ProcessLookupError:
        return "gone"
    except PermissionError:
        return "denied"
    finally:
        os.close(pin)


def quiet(argv, run):
    try:
        return run(argv, stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    except OSError:
        return None


class Stop:
    """One stop of the row `key` (or of `process`, one "pid:start" inside it). `tell` gets each step as a dict."""

    def __init__(self, sampler, key, tell, process="", confirmed=False, forced=False, start=subprocess.Popen, orders=None):
        self.s, self.key, self.tell, self.process = sampler, key, tell, process
        self.confirmed, self.forced = confirmed, forced
        self.start = start
        self.orders = orders or (lambda wait: time.sleep(wait) or "")
        self.known = {}
        self.services, self.scopes, self.box = [], [], None

    def find(self):
        rows = self.s.sample()["units"]
        if self.process:
            return next((r for r in rows if r["key"] == self.key or self.process in r["idents"]), None)
        return next((r for r in rows if r["key"] == self.key or self.key in r["units"]), None)

    def refusal(self, row):
        """Why it must not go ahead, from what is running now; "" when it may."""
        if self.process:
            pid, _, start = self.process.partition(":")
            p = self.s.table.procs.get(int(pid))
            if p is None or str(p.start) != start:
                return "missing"
            if p.uid != ME:
                return "root" if p.uid == 0 else "user"
            if row["protected"] or guard.process_kept(p) or p.pid in self.s.launcher:
                return "session"
            asks = self.s.agent(p) or (p.pid == row["pid"] and row["guard"] == "ask")
            return "ask" if asks and not self.confirmed else ""
        if row["guard"] == "no":
            return row["why"]
        return "ask" if row["guard"] == "ask" and not self.confirmed else ""

    def aim(self, row):
        """What belongs to it. A unit is followed by its cgroup, anything else by its processes and what they start."""
        if self.process:
            self.lead = [self.process]
            self.follow([int(self.process.split(":")[0])])
            return
        self.lead = ["%d:%d" % (row["pid"], row["start"])]
        if row["kind"] == "container":
            self.box = (row["engine"], row["cid"])
        where = units.find(self.s.cg)
        for unit in row["units"]:
            if unit in where:
                (self.services if unit.endswith(".service") else self.scopes).append((unit, where[unit]))
        self.follow([int(m.split(":")[0]) for m in row["members"]])

    def follow(self, pids):
        kids = self.s.table.children()
        for top in pids:
            for pid in subtree(top, kids):
                self.keep(self.s.table.procs.get(pid))

    def keep(self, p):
        if p is not None and p.uid == ME and p.pid not in self.s.launcher and not guard.process_kept(p):
            self.known[p.ident] = p

    def left(self):
        """Its processes that are still there now, with any they started meanwhile."""
        self.s.table.scan()
        procs = self.s.table.procs
        for _, path in self.services + self.scopes:
            for pid in units.pids(path):
                self.keep(procs.get(pid))
        self.follow([p.pid for p in self.known.values() if p.pid in procs and procs[p.pid].start == p.start])
        return [p for p in self.known.values() if p.pid in procs and procs[p.pid].start == p.start]

    def others(self):
        """Processes of its units that belong to someone else: they are left alone, and that is said."""
        procs = self.s.table.procs
        return sum(1 for _, path in self.services + self.scopes for pid in units.pids(path) if pid in procs and procs[pid].uid != ME)

    def boxed(self):
        return bool(self.box) and any(units.pids(path) for unit, path in units.find(self.s.cg).items() if self.box[1] in unit and "conmon" not in unit)

    def alive(self):
        return len(self.left()) + self.boxed()

    def ask(self):
        """The one who keeps it is told: systemd its service, the engine its container. A process gets the signal itself,
        the one that leads the group first, so it can close the rest in its own order."""
        if self.box:
            quiet([self.box[0], "stop", "--time" if self.box[0] == "podman" else "-t", "60", self.box[1]], self.start)
        if self.services:
            quiet(["systemctl", "--user", "stop", "--no-block", "--", *[u for u, _ in self.services]], self.start)
        for ident in self.lead:
            if ident in self.known and not self.serviced(ident):
                self.signal(ident, signal.SIGTERM)

    def serviced(self, ident):
        pid = int(ident.split(":")[0])
        return any(pid in units.pids(path) for _, path in self.services)

    def signal(self, ident, sig):
        pid, start = (int(x) for x in ident.split(":"))
        return send(pid, start, sig, self.s.root)

    def rest(self):
        for p in self.left():
            if not self.serviced(p.ident) and p.ident not in self.lead:
                self.signal(p.ident, signal.SIGTERM)

    def force(self):
        self.forced = True
        if self.box:
            quiet([self.box[0], "kill", self.box[1]], self.start)
        if self.services:
            quiet(["systemctl", "--user", "stop", "--no-block", "--", *[u for u, _ in self.services]], self.start)
            quiet(["systemctl", "--user", "kill", "-s", "KILL", "--", *[u for u, _ in self.services]], self.start)
        for p in self.left():
            if not self.serviced(p.ident):
                self.signal(p.ident, signal.SIGKILL)

    def run(self):
        row = self.find()
        if row is None:
            self.tell({"s": "gone", "already": True})
            return "gone"
        why = self.refusal(row)
        if why == "missing":
            self.tell({"s": "gone", "already": True})
            return "gone"
        if why:
            self.tell({"s": "refused", "why": why, "reason": row["why"]})
            return "refused"
        self.aim(row)
        self.left()
        before = [] if self.process and self.process != row_ident(row) else row["ports"]
        prints = {(p.cmd, self.s.cwd(p)) for p in self.known.values() if p.ident in self.lead or p.argv and before}
        since = time.monotonic()
        self.tell({"s": "asking", "left": self.alive()})
        if self.forced:
            self.force()
        else:
            self.ask()
        state = self.wait(since)
        if state != "gone":
            return state
        kept = self.others()
        self.tell(dict({"s": "gone", "forced": self.forced}, **({"kept": kept} if kept else {})))
        return self.returned({p["port"] for p in before}, prints)

    def wait(self, since):
        asked_rest, stuck, told = self.forced, False, None
        hard = since if self.forced else None
        while True:
            left = self.alive()
            if not left:
                return "gone"
            now = time.monotonic()
            if not asked_rest and now - since >= LATER:
                asked_rest = True
                self.rest()
            if left != told:
                told = left
                self.tell({"s": "stuck" if stuck else "waiting", "left": left})
            if not stuck and now - (hard or since) >= STUCK:
                stuck = True
                self.tell({"s": "stuck", "left": left, "forced": self.forced})
            if now - since > PATIENCE:
                self.tell({"s": "left", "left": left})
                return "left"
            order = self.orders(0.1 if now - since < 2 else 0.25)
            if order == "quit":
                return "quit"
            if order == "force":
                stuck, asked_rest, hard = False, True, now
                self.force()
                self.tell({"s": "forcing", "left": left})

    def returned(self, held, prints):
        """Watch for a moment: something may be set to start it again."""
        until, old = time.monotonic() + AFTER, set(self.known)
        while time.monotonic() < until:
            if self.orders(0.3) == "quit":
                return "gone"
            procs = self.s.table.scan()
            new = next((procs[pid] for _, path in self.services for pid in units.pids(path) if pid in procs), None)
            by_unit = new is not None
            if new is None and held:
                fresh = [x for x in self.s.watch.read(procs, [p.pid for p in procs.values() if p.uid == ME]) if x["port"] in held]
                new = next((procs[pid] for x in fresh for pid in x["pids"] if pid in procs and procs[pid].ident not in old), None)
            if new is None:
                new = next((p for p in procs.values() if p.uid == ME and p.ident not in old and p.cmd and p.start > self.newest()
                            and (p.cmd, self.s.cwd(p)) in prints), None)
            if new is not None:
                self.tell(dict({"s": "back"}, **self.keeper(new, by_unit)))
                return "back"
        self.tell({"s": "end"})
        return "gone"

    def newest(self):
        return max((p.start for p in self.known.values()), default=0)

    def keeper(self, new, by_unit):
        """Who started it again: a supervisor above it, the service it is part of, else the program that holds it."""
        rows = self.s.sample()["units"]
        mine = next((r for r in rows if new.ident in r["idents"]), None)
        out = {"key": mine["key"] if mine else "", "pid": new.pid, "by": "", "byKey": ""}
        if by_unit:
            return dict(out, by="service")
        procs, at, seen = self.s.table.procs, self.s.table.procs.get(new.ppid), 0
        while at is not None and at.pid > 1 and seen < 40:
            known = names.supervisor_of(at) or names.restarter_of(at)
            if known or self.s.agent(at):
                row = next((r for r in rows if at.ident in r["idents"]), None)
                stops = known and row and row["guard"] != "no" and row["pid"] == at.pid
                return dict(out, by=known or self.s.agent(at), byKey=row["key"] if stops else "")
            at, seen = procs.get(at.ppid), seen + 1
        if mine and mine["kind"] == "unit" and mine["unit"].endswith(".service"):
            return dict(out, by="service", byKey=mine["key"] if mine["guard"] != "no" else "")
        up = procs.get(new.ppid)
        if up is not None and up.pid > 1 and not guard.named(up.name) and names.bare(up.name) not in names.SHELLS:
            out["by"] = names.known(up.name) or names.program(up)
        return out


def row_ident(row):
    return "%d:%d" % (row["pid"], row["start"])


def from_stdin(wait):
    """One order from the surface that asked, or "" when the time is up. It going away ends the watching, not the stop."""
    ready, _, _ = select.select([0], [], [], wait)
    if not ready:
        return ""
    line = os.read(0, 256)
    return "quit" if not line else "force" if b"force" in line else ""
