"""What is running, as a person sees it: apps, development servers, containers, background services, the system.

A row is a whole thing, never a stray process: an app with everything it opened, a server with the runner that keeps
it, a container, a service. A server started in a terminal or by an agent is a row of its own, so it can be stopped
without them. Shares of CPU are measured between two readings; the first has none."""
import os
import re
import time

from . import containers, guard, names, ports, units, windows
from .table import ME, TICK, Table, held, ram, subtree, uptime

CHILDREN = 8
CLIMB = {"npm", "npx", "pnpm", "yarn", "make", "just", "task", "env", "uv", "poetry", "turbo", "nodemon", "watchexec", "air", "go",
         "cargo", "concurrently", "overmind", "foreman", "hivemind", "process-compose", "timeout", "setsid", "nohup", "sudo", "tsx"}
WELL_KNOWN = {22: "SSH server", 53: "Name lookup", 80: "Web server", 443: "Web server", 631: "Printing", 5353: "Local discovery",
              5355: "Local name lookup", 3306: "MySQL", 5432: "Postgres", 6379: "Redis"}


def cpu_count():
    try:
        return len(os.sched_getaffinity(0))
    except (AttributeError, OSError):
        return os.cpu_count() or 1


def job_shell(p):
    """A shell running a command or a script, not one a person types in."""
    return any(re.fullmatch(r"-[a-z]*c[a-z]*", a) or not a.startswith("-") for a in p.argv[1:2] + p.argv[2:3])


class Sampler:
    def __init__(self, cgroup_root=None, proc_root="/proc", cpus=0, mem_every=5.0, detail=True, system_root=None,
                 describe=None, ask_windows=None, ask_containers=None, home=None, weigh=True):
        real = cgroup_root is None
        self.cg = cgroup_root or units.USER_CGROUP
        self.system = system_root or (units.SYSTEM_CGROUP if real else "")
        self.root = proc_root
        self.cpus = cpus or cpu_count()
        self.mem_every = mem_every
        self.detail = detail
        self.weigh = weigh
        self.describe = describe or (units.describe if real else lambda wanted, mine: {})
        self.ask_windows = ask_windows or (windows.ask if real else lambda: {})
        self.ask_containers = ask_containers or containers.ask
        self.table = Table(proc_root)
        self.watch = ports.Watch(proc_root)
        self.places = names.Places(home)
        self.last = {}
        self.ticks = {}
        self.mem = {}
        self.beat = None
        self.about = {}
        self.boxes = {}
        self.boxes_for = None
        self.cwds = {}
        self.agents = {}
        self.launcher = guard_launcher(proc_root)
        self.own = own_unit()

    def cwd(self, p):
        if p.ident not in self.cwds:
            try:
                self.cwds[p.ident] = os.path.realpath(os.readlink("%s/%d/cwd" % (self.root, p.pid)))
            except OSError:
                self.cwds[p.ident] = ""
        return self.cwds[p.ident]

    def agent(self, p):
        key = (p.ident, p.comm)
        if key not in self.agents:
            self.agents[key] = names.agent_of(p)
        return self.agents[key]

    def main_of(self, pids):
        """The process whose parent is outside the group, the oldest of them."""
        inside = set(pids)
        heads = [self.table.procs[p] for p in pids if p in self.table.procs
                 and (self.table.procs[p].ppid not in inside or self.table.procs[p].ppid == p)]
        return min(heads, key=lambda p: (p.start, p.pid)) if heads else None

    def unit_groups(self):
        procs = self.table.procs
        for unit, path in units.find(self.cg).items():
            if containers.HELPER.fullmatch(unit):
                continue
            box = containers.of_unit(unit)
            pids = units.pids(path)
            main = self.main_of(pids)
            if main is None:
                self.last.pop(unit, None)
                continue
            if self.detail and not box and main.uid not in (ME, None) and all(procs[p].uid != ME for p in pids if p in procs):
                continue
            launcher, app = names.unit_id(unit)
            service = unit.endswith(".service") and not names.UNIT.fullmatch(unit)
            comms = [procs[p].name for p in pids if p in procs]
            app = app or main.name
            kept = guard.unit_kept(unit, app, comms, unit == self.own) or "/session.slice/" in path
            yield {"key": unit, "kind": "container" if box else "unit", "unit": unit, "path": path, "id": app, "launcher": launcher,
                   "label": names.service_label(unit, main.name) if service and self.detail else names.label_of(app, main.name) or main.name,
                   "service": service, "main": main, "pids": pids, "protected": kept and not box, "box": box}

    def session_groups(self):
        """The compositor and what the session lives on as one group; each program they started as another."""
        procs, kids = self.table.procs, self.table.children()
        for d in units.session_scopes(self.cg):
            inside = {p for p in units.pids(d) if p in procs and procs[p].uid == ME}
            core = {p for p in inside if guard.named(procs[p].name) or guard.named(procs[p].comm)}
            scope = os.path.basename(d)
            if core:
                main = min((procs[p] for p in core), key=lambda p: (p.start, p.pid))
                yield {"key": "session:" + scope, "kind": "session", "unit": "", "id": main.name, "launcher": "", "service": False,
                       "label": names.label_of("", main.name) or "Session", "main": main, "pids": sorted(core), "protected": True, "box": None}
            seen = set()
            for pid in sorted(inside - core, key=lambda p: (procs[p].start, p)):
                head = pid
                while procs[head].ppid in inside and procs[head].ppid not in core:
                    head = procs[head].ppid
                if head in seen:
                    continue
                seen.add(head)
                p = procs[head]
                tree = [x for x in subtree(head, kids) if x in inside and x not in core]
                yield {"key": "tree:%s" % p.ident, "kind": "tree", "unit": "", "id": p.name, "launcher": "", "service": False,
                       "label": names.label_of("", p.name) or p.name, "main": p, "pids": sorted(tree),
                       "protected": head in self.launcher, "box": None}

    def system_groups(self):
        for unit, path in (units.find(self.system) if self.system else {}).items():
            box = containers.of_unit(unit)
            pids = units.pids(path)
            main = self.main_of(pids)
            if main is None:
                continue
            yield {"key": "system:" + unit, "kind": "container" if box else "system", "unit": unit, "path": path, "id": names.unit_id(unit)[1],
                   "launcher": "", "service": True, "label": names.service_label(unit, main.name), "main": main, "pids": pids,
                   "protected": False, "box": box}

    def job_root(self, p, inside):
        """The runner that started a server and keeps it: up through scripts and package managers, never into the shell a
        person types in, an agent, a terminal or a supervisor that looks after other things too."""
        procs, at = self.table.procs, p
        while True:
            up = procs.get(at.ppid)
            if up is None or up.pid not in inside or up.uid != ME or up.pid in self.launcher:
                return at
            base = names.bare(up.name)
            if self.agent(up) or guard.named(up.name) or names.supervisor_of(up) or base in names.TERMINALS or base in names.MULTIPLEXERS:
                return at
            if not (base in names.RUNTIMES or base in CLIMB or up.comm == at.comm or (base in names.SHELLS and job_shell(up))):
                return at
            at = up

    def chain(self, p, root):
        out, at = [], p
        while at is not None:
            if names.bare(at.name) not in names.SHELLS:
                out.append(at.cmd[:400])
            if at.pid == root.pid:
                break
            at = self.table.procs.get(at.ppid)
        return out

    def set_apart(self, root, group, inside):
        """Whether a person or an agent started this in the app's group, or left it behind there: it is under a shell, an
        agent or a terminal, or under nobody. What the app runs for itself never is."""
        procs, at = self.table.procs, group["main"]
        while at is not None:
            if at.pid == root.pid:
                return False
            at = procs.get(at.ppid)
        up = procs.get(root.ppid)
        if self.agent(root) or guard.named(root.name):
            return False
        return bool(up is None or up.pid not in inside or self.agent(up)
                    or names.bare(up.name) in names.SHELLS | names.MULTIPLEXERS | set(names.TERMINALS))

    def split(self, group, listening):
        """The servers inside a group, each as a group of its own; what is left of the group stays with it."""
        if group["protected"] or group["box"] or group["service"] or group["kind"] in ("session", "system"):
            return [group]
        procs, kids, inside, jobs = self.table.procs, None, set(group["pids"]), {}
        for pid in group["pids"]:
            mine = listening.get(pid)
            p = procs.get(pid)
            if not mine or p is None or p.uid != ME:
                continue
            root = self.job_root(p, inside)
            what = names.server_of(self.chain(p, root))
            base = names.bare(p.name)
            place = self.places.of(self.cwd(p))
            open_ports = [x for x in mine if x["port"] < ports.EPHEMERAL]
            own = base in names.RUNTIMES or (p.argv and os.path.realpath(p.argv[0]).startswith(self.places.home + os.sep))
            if not what and not (open_ports and (own and place["project"] or self.set_apart(root, group, inside))):
                continue
            jobs.setdefault(root.pid, {"root": root, "what": what, "server": p})
            if what and not jobs[root.pid]["what"]:
                jobs[root.pid].update(what=what, server=p)
        if not jobs:
            return [group]
        kids = self.table.children()
        out, taken = [], set()
        for pid, j in jobs.items():
            tree = [x for x in subtree(pid, kids) if x in inside and x not in taken and not guard.named(procs[x].name)]
            taken.update(tree)
            root = j["root"]
            out.append({"key": "job:" + root.ident, "kind": "job", "unit": "", "id": j["server"].name, "launcher": "", "service": False,
                        "label": j["what"] or names.program(j["server"]), "what": j["what"], "main": root, "server": j["server"],
                        "pids": sorted(tree), "protected": pid in self.launcher, "box": None, "from": self.started_by(root, group)})
        left = [p for p in group["pids"] if p not in taken]
        main = self.main_of(left)
        if main is not None:
            out.append(dict(group, pids=left, main=main if main.pid != group["main"].pid else group["main"], cut=True, holds=len(jobs)))
        return out

    def started_by(self, root, group):
        at, seen = self.table.procs.get(root.ppid), 0
        while at is not None and seen < 40:
            if self.agent(at):
                return self.agent(at)
            if names.bare(at.name) in names.TERMINALS:
                return names.TERMINALS[names.bare(at.name)]
            at, seen = self.table.procs.get(at.ppid), seen + 1
        for part in group["unit"].split("-")[1:-1]:
            found = names.process_agent(part)
            if found:
                return found["name"]
        return group["label"] if group["main"].pid != root.pid else ""

    def cpu_of(self, group, now, clocks):
        """Share of one logical CPU since the last reading, or None on the first."""
        key = group["key"]
        if group.get("path") and not group.get("cut"):
            try:
                usec = units.usage(group["path"])
            except (OSError, ValueError):
                usec = None
            if usec is not None:
                before = self.last.get(key)
                self.last[key] = (now, usec)
                return max(0.0, (usec - before[1]) / ((now - before[0]) * 1e4)) if before and now > before[0] else None
        self.last.pop(key, None)
        known = [clocks[p] for p in group["pids"] if clocks.get(p) is not None]
        return sum(known) if known else None

    def read_clocks(self, now):
        out, kept = {}, {}
        for p in self.table.procs.values():
            before = self.ticks.get(p.ident)
            kept[p.ident] = (now, p.ticks)
            out[p.pid] = max(0, p.ticks - before[1]) / TICK / (now - before[0]) * 100 if before and now > before[0] else None
        self.ticks = kept
        return out

    def read_memory(self, wanted, now):
        """{pid: (held, swap)}, read on the slow beat, and then only for a process whose resident size moved, or that
        hasn't been read for six beats."""
        if self.beat is not None and now - self.beat < self.mem_every:
            fresh = [p for p in wanted if p.ident not in self.mem]
        else:
            self.beat = now
            fresh = [p for p in wanted if p.ident not in self.mem or abs(p.rss - self.mem[p.ident][2]) > self.mem[p.ident][2] // 100
                     or now - self.mem[p.ident][3] >= self.mem_every * 6]
        for p in fresh:
            self.mem[p.ident] = (*held(self.root, p.pid, p.rss), p.rss, now)

    def boxes_of(self, wanted):
        engines = {e for e, _ in wanted}
        key = frozenset(wanted)
        if key != self.boxes_for:
            self.boxes = {}
            for engine in sorted(engines):
                self.boxes.update({(engine, cid): b for cid, b in self.ask_containers(engine).items()})
            self.boxes_for = key
        return self.boxes

    def sample(self, now=None):
        now = time.monotonic() if now is None else now
        procs = self.table.scan()
        clocks = self.read_clocks(now)
        groups = [*self.unit_groups(), *self.session_groups()]
        listening, orphans = {}, []
        if self.detail:
            groups += self.system_groups()
            for s in self.watch.read(procs, [p.pid for p in procs.values() if p.uid == ME]):
                for pid in s["pids"]:
                    listening.setdefault(pid, []).append(s)
                if not s["pids"]:
                    orphans.append(s)
            groups = [part for g in groups for part in self.split(g, listening)]
        readable = [procs[p] for g in groups if g["kind"] != "system" and not g["box"] for p in g["pids"] if p in procs]
        if self.weigh:
            self.read_memory(readable, now)
        for g in groups:
            g["cpu"] = self.cpu_of(g, now, clocks)
            whole = units.memory(g["path"]) if g["kind"] == "system" or g["box"] else None
            got = [self.mem.get(procs[p].ident, (procs[p].rss, 0)) for p in g["pids"] if p in procs]
            g["mem"], g["swap"] = whole or ((sum(m[0] for m in got), sum(m[1] for m in got)) if got else (None, 0))
        self.forget(groups)
        rows = fold(groups, self.agent, procs)
        if self.detail:
            self.finish(rows, listening, orphans, clocks)
        else:
            rows = [{k: v for k, v in r.items() if k not in ("main", "path", "box", "service", "cut")} | {"main": r["main"].name} for r in rows]
        rows.sort(key=lambda r: r["key"])
        return {"t": round(time.time(), 1), "cpus": self.cpus, "ram": ram(self.root), "units": rows}

    def forget(self, groups):
        live = {p.ident for p in self.table.procs.values()}
        for kept in (self.mem, self.cwds):
            for k in [k for k in kept if k not in live]:
                del kept[k]
        for k in [k for k in self.agents if k[0] not in live]:
            del self.agents[k]
        keys = {g["key"] for g in groups}
        for k in [k for k in self.last if k not in keys]:
            del self.last[k]

    def child(self, p, clocks):
        m = self.mem.get(p.ident)
        cpu = clocks.get(p.pid)
        return {"pid": p.pid, "start": p.start, "comm": names.program(p), "cpu": None if cpu is None else round(cpu, 1),
                "mem": m[0] if m else p.rss, "protected": guard.process_kept(p) or p.pid in self.launcher or p.uid != ME}

    def finish(self, rows, listening, orphans, clocks):
        procs, up = self.table.procs, uptime(self.root)
        views = self.ask_windows()
        boxes = self.boxes_of({r["box"] for r in rows if r["box"]})
        claimed = {x["port"] for r in rows if r["box"] for x in boxes.get(r["box"], {}).get("ports", [])}
        wanted = {(r["kind"], r["unit"]) for r in rows if r["service"] and r["kind"] in ("unit", "system")}
        for kind in ("unit", "system"):
            missing = sorted(u for k, u in wanted if k == kind and (k, u) not in self.about)
            if missing:
                told = self.describe(missing, mine=kind == "unit")
                self.about.update({(kind, u): told.get(u, {}) for u in missing})
        for u in [u for u in self.about if u not in wanted]:
            del self.about[u]
        for r in rows:
            main, box, server = r.pop("main"), r.pop("box"), r.pop("server", None)
            pids = [p for p in r.pop("pids") if p in procs]
            service = r.pop("service")
            r.pop("path", None), r.pop("cut", None)
            about = self.about.get((r["kind"], r["unit"]), {})
            entries = [s for p in pids for s in listening.get(p, []) if s["port"] not in claimed]
            what = r.pop("what", "")
            if box:
                known = boxes.get(box, {})
                r.update(label=known.get("name") or box[1][:12], id=known.get("image", ""), cid=box[1], engine=box[0])
                entries = known.get("ports", [])
            holder = server or next((procs[p] for p in pids if listening.get(p)), main)
            if service and r["kind"] == "unit" and entries and not r["protected"]:
                what = names.server_of([holder.cmd[:400], main.cmd[:400]])
                own = names.bare(holder.name) in names.RUNTIMES
                if not what and own and self.places.of(self.cwd(holder))["project"]:
                    what = names.program(holder)
                r["label"] = what or r["label"]
            place = self.places.of(self.cwd(holder)) if what or r["kind"] == "job" else {"project": "", "copy": "", "inside": ""}
            r["ports"] = ports.merge(entries)
            r["section"] = ("container" if box else "system" if r["protected"] or r["kind"] == "system" else
                            "server" if what or r["kind"] == "job" else "service" if service else "app")
            r["what"], r["about"] = what, about.get("about", "")
            r["project"] = boxes.get(box, {}).get("project", "") if box else place["project"]
            r["copy"], r["inside"] = place["copy"], "" if place["inside"] in (place["copy"], place["project"]) else place["inside"]
            r["from"], r["holds"] = r.get("from", ""), r.get("holds", 0)
            r["restarts"] = bool(about.get("restarts") or about.get("trigger"))
            r["uid"] = ME if box else main.uid
            seen = [views[p] for p in pids if p in views] if views is not None else None
            r["windows"] = None if seen is None else sum(w["count"] for w in seen)
            r["current"] = bool(seen) and any(w["current"] for w in seen)
            r["pid"], r["start"], r["main"] = main.pid, main.start, main.name
            r["age"] = max(0, int(up - main.start / TICK)) if up else 0
            r["guard"], r["why"] = guard.verdict(r)
            kids = [self.child(procs[p], clocks) for p in pids]
            kids.sort(key=lambda c: (-(c["cpu"] or 0), -(c["mem"] or 0), c["pid"]))
            r["children"] = kids[:CHILDREN]
            r["idents"] = {procs[p].ident for p in pids}
            r["members"] = [procs[p].ident for p in pids] if r["kind"] in ("job", "tree") else []
        attach(rows, orphans, claimed)


def attach(rows, orphans, claimed):
    """Ports whose owner can't be seen: the system service that alone runs as that user, else a row for the port itself."""
    by_uid = {}
    for r in rows:
        if r["kind"] == "system":
            by_uid.setdefault(r["uid"], []).append(r)
    loose = {}
    for s in orphans:
        if s["port"] in claimed:
            continue
        alone = by_uid.get(s["uid"], [])
        if s["uid"] not in (0, ME) and len(alone) == 1:
            alone[0]["ports"] = ports.merge([*alone[0]["ports"], s])
        else:
            loose.setdefault((s["port"], s["uid"]), []).append(s)
    for (port, uid), found in sorted(loose.items()):
        why = "root" if uid == 0 else "hidden"
        rows.append({"key": "port:%d:%d" % (port, uid), "kind": "port", "unit": "", "id": "", "launcher": "",
                     "label": WELL_KNOWN.get(port, "Port %d" % port), "protected": False, "from": "", "holds": 0, "cpu": None, "mem": None, "swap": 0,
                     "procs": 0, "agents": 0, "units": [], "ports": ports.merge(found), "section": "system", "what": "", "about": "",
                     "project": "", "copy": "", "inside": "", "restarts": False, "uid": uid, "windows": 0, "current": False, "pid": 0,
                     "start": 0, "main": "", "age": 0, "guard": "no", "why": why, "children": [], "members": [],
                     "idents": set()})


def fold(groups, agent, procs):
    """A group whose main process another group started is part of that one: a terminal's shells, an editor's agents.
    Never part of the session's own group, and a server or a container is always itself. `agents` counts the coding
    agents working inside a row."""
    by_key = {g["key"]: g for g in groups}
    owner = {}
    for g in groups:
        for pid in g["pids"]:
            owner.setdefault(pid, g["key"])

    def host(key):
        path = [key]
        while True:
            g = by_key[path[-1]]
            up = owner.get(g["main"].ppid) if g["main"].ppid > 1 else None
            if (g["kind"] in ("session", "job", "container", "system") or up is None or up in path
                    or by_key[up]["kind"] in ("session", "job", "container", "system")):
                return path[-1]
            path.append(up)

    rows = {}
    for g in groups:
        h = host(g["key"])
        r = rows.get(h)
        if r is None:
            r = rows[h] = dict(by_key[h], cpu=None, mem=None, swap=0, procs=0, agents=0, pids=[], units=[])
        r["procs"] += len(g["pids"])
        r["pids"] = r["pids"] + g["pids"]
        r["swap"] += g["swap"]
        if g["kind"] == "unit":
            r["units"].append(g["unit"])
        for k in ("cpu", "mem"):
            if g[k] is not None:
                r[k] = (r[k] or 0) + g[k]
    for r in rows.values():
        r["cpu"] = None if r["cpu"] is None else round(r["cpu"], 1)
        inside = set(r["pids"])
        for pid in r["pids"]:
            p = procs.get(pid)
            if p and agent(p) and not agent_above(p, inside, agent, procs):
                r["agents"] += 1
    return list(rows.values())


def agent_above(p, inside, agent, procs):
    seen = 0
    while p.ppid in inside and p.ppid in procs and seen < 40:
        p, seen = procs[p.ppid], seen + 1
        if agent(p):
            return True
    return False


def by_app(frame, limit=7):
    """Memory by app for the Overview: the same groups, one per name, the most held in memory first."""
    apps = {}
    for r in frame["units"]:
        name = r["label"] or r["main"]
        a = apps.setdefault(name, {"app": name, "bytes": 0, "swap": 0, "count": 0})
        a["bytes"] += r["mem"] or 0
        a["swap"] += r["swap"] or 0
        a["count"] += r["procs"]
    top = sorted(apps.values(), key=lambda a: (-a["bytes"], a["app"]))[:limit]
    return [{"app": a["app"], "mb": round(a["bytes"] / 1048576), "swapMb": round(a["swap"] / 1048576), "count": a["count"]} for a in top]


def guard_launcher(root):
    from .table import ancestors
    return ancestors(root="/proc") if root == "/proc" else set()


def own_unit():
    try:
        with open("/proc/self/cgroup") as f:
            return f.read().strip().rsplit("/", 1)[-1]
    except OSError:
        return ""
