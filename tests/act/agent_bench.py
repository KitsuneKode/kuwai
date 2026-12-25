"""python tests/act/agent_bench.py [--way single|steps] [--runs 20] [--json FILE]

What an agent pays for six fixed tasks on a private desktop, and whether they come out the same every time. No model
runs: a script makes the calls an agent would, through the real MCP server. The approvals are answered by the script.
It starts one offline desktop in a runtime folder of its own and stops it. Exit 1 when a run ends in the wrong state,
or when two runs of a task differ.

single  one change per call, as desktop_change has always taken it. Also runs against older versions
steps   several named steps in one call

Tokens: what Claude Code and Codex hand to the model, so the arguments, and of an answer the structured part when there
is one, else its text. Characters / 4, and o200k_base too where tiktoken has it. A picture counts one token for each 32 × 32 pixels.
"""
import argparse
import contextlib
import json
import math
import os
import re
import socket
import sys
import tempfile
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path[:0] = [str(ROOT / "lib"), str(Path(__file__).resolve().parent)]
import kuwai_desktop as desktop
import kuwai_mcp as mcp
from common import owner_desk
from private_desktop import private_base

AGENT = "agent:bench"
SIZE = (1280, 800)
WANT = {
    "sum": ["press 7", "press ×", "press 6", "press =", "sum 42"],
    "setting": ["Night light True"],
    "form": ["Name=Ada", "City=Oslo", "Email=ada@example.org", "news True", "press Save"],
    "file": ["press invoice-2026.txt"],
    "menu": ["menu Export as text"],
    "dialog": ["press Delete draft…", "press Delete"],
}
ANSWER = {"sum": "42", "setting": "on", "form": "Saved", "file": "Total 120 EUR", "menu": "Export as text done", "dialog": "No drafts"}


def o200k():
    try:
        import tiktoken
        return tiktoken.get_encoding("o200k_base").encode
    except Exception:
        return None


ENCODE = o200k()


def compact(doc):
    return json.dumps(doc, ensure_ascii=False, separators=(",", ":"))


class Counter:
    def __init__(self):
        self.calls = self.cards = self.sent = self.received = self.pictures = self.exact = 0

    def words(self, text, way):
        setattr(self, way, getattr(self, way) + len(text))
        self.exact += len(ENCODE(text, disallowed_special=())) if ENCODE else 0

    def doc(self):
        return dict(calls=self.calls, cards=self.cards, sent=self.sent, received=self.received,
                    tokens=math.ceil((self.sent + self.received) / 4) + self.pictures, o200k=self.exact + self.pictures if ENCODE else None)


class Agent:
    """The agent's end of the MCP connection, and the person who allows what it asks."""

    def __init__(self, env, tmp):
        self.hy, executor, _ = owner_desk(tmp)
        self.hy.wall0 = int(time.time() * 1000)
        self.hy.ipc = self.person
        self.server = mcp.Server(executor, self.hy, AGENT, desktop.AgentSession(env, AGENT))
        self.count = Counter()
        self.heard = []

    def person(self, target, method, arg):
        if method == "submit":
            self.binding = json.loads(arg)["binding"]
            self.count.cards += 1
            return True, '{"ok":true,"id":"bench"}'
        if method == "poll":
            return True, '{"status":"approved"}'
        return True, json.dumps({"ok": True, "binding": self.binding})

    def ask(self, method, params=None):
        return self.server.handle({"jsonrpc": "2.0", "id": 1, "method": method, "params": params or {}})["result"]

    def fresh(self):
        """A new permission before each run, not counted, so that no run pays for the ones before."""
        self.hy.advance(60)
        self.ask("tools/call", {"name": "desktop_start", "arguments": {"resume": self.sid}})
        self.count, self.heard = Counter(), []

    def call(self, name, **args):
        self.hy.advance(4)
        got = self.ask("tools/call", {"name": name, "arguments": args})
        doc = got.get("structuredContent")
        text = compact(doc) if doc is not None else "\n".join(c["text"] for c in got["content"] if c["type"] == "text")
        self.count.calls += 1
        self.count.words(name + compact(args), "sent")
        self.count.words(text, "received")
        if any(c["type"] == "image" for c in got["content"]):
            self.count.pictures += math.ceil(SIZE[0] / 32) * math.ceil(SIZE[1] / 32)
        self.heard.append(text)
        return doc if doc is not None else text


def read(said):
    """An answer as a document, also when it is lines of text, so that one script can use old and new versions."""
    if isinstance(said, dict):
        return said
    if said.startswith("{"):
        return json.loads(said)
    lines = re.findall(r'^(e[0-9]+) (\w+) "([^"]*)"(.*)$', said, re.M)
    return {"ok": True, "etag": re.search(r"\b[0-9a-f]{3}\.[0-9]+\b", said)[0],
            "controls_untrusted": [dict(ref=r, role=k, name=n, checked=more.split(" ")[-1] == "on") for r, k, n, more in lines]}


def rows(doc):
    """By name. Of a label and a button with one name, the button."""
    return {r["name"]: r for r in sorted(doc["controls_untrusted"], key=lambda r: r["role"] in ("label", "text") and "action" not in r)[::-1]}


def refused(doc):
    return (doc.get("error") or {}).get("code")


class Single:
    """One look, one change, one card at a time. A paused permission is asked for again, as the guide says."""

    def __init__(self, agent):
        self.a = agent

    def look(self, window, **kw):
        doc = read(self.a.call("desktop_find", window=window, **kw))
        if refused(doc) == "lease_paused":
            self.a.call("desktop_start", resume=self.a.sid)
            doc = read(self.a.call("desktop_find", window=window, **kw))
        self.seen = doc
        self.asked = window
        return doc

    def change(self, seen, name, value=None):
        value = {} if value is None else {"value": value}
        for _ in range(3):
            doc = read(self.a.call("desktop_change", etag=self.seen["etag"], ref=rows(self.seen)[name]["ref"], **value))
            if refused(doc) not in ("lease_paused", "stale_target"):
                return doc
            self.look(self.asked)
        return doc

    def sum(self):
        seen = self.look("Calculator")
        for key in "7×6=":
            self.change(seen, key)
        return self.look("Calculator")["controls_untrusted"][0]["name"]

    def setting(self):
        self.change(self.look("Settings", query="Night light"), "Night light", True)
        return "on" if rows(self.look("Settings", query="Night light"))["Night light"]["checked"] else "off"

    def form(self):
        seen = self.look("New contact")
        for name, value in (("Name", "Ada"), ("City", "Oslo"), ("Email", "ada@example.org"), ("Send news", True), ("Save", None)):
            self.change(seen, name, value)
        return next(n for n in rows(self.look("New contact")) if n.startswith("Saved"))

    def file(self):
        self.change(self.look("Files", query="Search files"), "Search files", "invoice")
        self.change(self.look("Files", query="invoice-2026"), "invoice-2026.txt")
        return next(iter(rows(self.look("invoice-2026.txt"))))

    def menu(self):
        self.look("Editor")
        self.a.call("desktop_input", actions=[dict(type="click", x=20, y=14), dict(type="wait", ms=400)], look=True)
        self.a.call("desktop_input", actions=[dict(type="click", x=80, y=95), dict(type="wait", ms=400)], look=True)
        return next(n for n in rows(self.look("Editor")) if n.endswith("done"))

    def dialog(self):
        self.change(self.look("Drafts"), "Delete draft…")
        self.change(self.look("Delete this draft?"), "Delete")
        return next(iter(rows(self.look("Drafts"))))


def done(text):
    """The answer, when it says that everything was done."""
    if not text.startswith("done"):
        raise ValueError(text)
    return text


def quoted(text, role):
    return re.findall(rf'^e[0-9]+ {role} "([^"]*)"', text, re.M)


class Steps:
    """Every step that is known at once, by name, on one card. The answer already says what changed."""

    def __init__(self, agent):
        self.a = agent

    def change(self, window, *steps):
        return done(self.a.call("desktop_change", window=window, steps=[dict(name=s[0], value=s[1]) if len(s) > 1 else dict(name=s[0]) for s in steps]))

    def sum(self):
        return quoted(self.change("Calculator", *((k,) for k in "7×6=")), "text")[0]

    def setting(self):
        said = self.change("Settings", ("Night light", True))
        return re.search(r'"Night light" (on|off)', said)[1]

    def form(self):
        return quoted(self.change("New contact", ("Name", "Ada"), ("City", "Oslo"), ("Email", "ada@example.org"), ("Send news", True), ("Save",)), "text")[0]

    def file(self):
        self.change("Files", ("Search files", "invoice"))
        return quoted(self.change("Files", ("invoice-2026.txt",)), "text")[0]

    def menu(self):
        return quoted(self.change("Editor", ("Export as text",)), "text")[0]

    def dialog(self):
        self.change("Drafts", ("Delete draft…",))
        return quoted(self.change("Delete this draft?", ("Delete",)), "text")[0]


WAYS = {"single": Single, "steps": Steps}


def tell(rt, kind, line):
    with socket.socket(socket.AF_UNIX) as s:
        s.settimeout(8)
        s.connect(str(rt / f"bench-{kind}.sock"))
        s.sendall(line.encode())
        return json.loads(s.recv(65536))


def same(texts):
    """The answers with their tags renamed by order of appearance: a tag is new each time, what it stands for isn't."""
    seen = {}
    text = re.sub(r'"expires_ms":[0-9]+', "", "\n".join(texts))
    return re.sub(r"\b(?:[0-9a-f]{8}|[0-9a-f]{16}|[ew][0-9]+|[a-z0-9]{3}\.[0-9]+)\b", lambda m: seen.setdefault(m[0], f"#{len(seen)}"), text)


@contextlib.contextmanager
def desk():
    real = Path(os.environ["XDG_RUNTIME_DIR"])
    with tempfile.TemporaryDirectory(prefix="ab") as tmp, private_base(real) as base:
        rt = Path(tmp)
        for name in ("systemd", "bus"):
            (rt / name).symlink_to(real / name)
        os.environ["XDG_RUNTIME_DIR"] = str(rt)
        env = {"PATH": "/usr/bin:/bin", "HOME": str(Path.home()), "XDG_RUNTIME_DIR": str(rt), "KUWAI_DESK_BASE": str(base)}
        agent = Agent(env, rt)
        sid = agent.call("desktop_start")
        sid = sid["id"] if isinstance(sid, dict) else re.search(r'"id":"([^"]+)"', sid)[1]
        agent.sid = sid
        try:
            yield agent, desktop.Desktop(env, sid)
        finally:
            desktop.Desktop(env, sid).stop()


def main():
    p = argparse.ArgumentParser()
    p.add_argument("--way", choices=WAYS, default=list(WAYS)[-1])
    p.add_argument("--runs", type=int, default=20)
    p.add_argument("--task", choices=WANT, action="append")
    p.add_argument("--json")
    p.add_argument("--show", action="store_true", help="print what the agent hears in the first run")
    opt = p.parse_args()
    tasks = opt.task or list(WANT)
    out = {"way": opt.way, "runs": opt.runs, "tasks": {}}
    with desk() as (agent, owner):
        tools = [{k: t[k] for k in ("name", "description", "inputSchema")} for t in agent.ask("tools/list")["tools"]]
        guide = agent.ask("initialize")["instructions"]
        said = compact(tools) + guide
        out["tools"] = dict(count=len(tools), characters=len(said), tokens=math.ceil(len(said) / 4), o200k=len(ENCODE(said)) if ENCODE else None)
        source = Path(__file__).with_name("agent_bench_app.py").read_text()
        for kind in ("gtk", "qt"):
            with contextlib.suppress(desktop.DesktopError):
                owner.run(["python3", "-I", "-c", source, kind], .5)
        kinds = {"sum": "calculator", "form": "form", "file": "files", "menu": "editor", "dialog": "drafts", "setting": "settings"}
        end = time.monotonic() + 15
        while not all((owner.rt / f"bench-{k}.sock").exists() for k in ("gtk", "qt")):
            if time.monotonic() > end:
                raise SystemExit("the test windows didn't start")
            time.sleep(.05)
        way = WAYS[opt.way](agent)
        for task in tasks:
            kind = "qt" if task == "setting" else "gtk"
            results, right, seconds = [], 0, 0
            tell(owner.rt, "gtk" if kind == "qt" else "qt", "none")
            for n in range(opt.runs):
                tell(owner.rt, kind, kinds[task])
                agent.fresh()
                t0 = time.monotonic()
                try:
                    answer = getattr(way, task)()
                except Exception as exc:
                    answer = f"failed: {type(exc).__name__} {exc}"
                seconds += time.monotonic() - t0
                truth = tell(owner.rt, kind, "state")
                right += truth == WANT[task] and answer == ANSWER[task]
                results.append((json.dumps(truth, ensure_ascii=False), answer, same(agent.heard)))
                if (opt.show and not n) or (truth != WANT[task] or answer != ANSWER[task]) and n < 2:
                    print(f"--- {task} {n}: {answer} {truth}", *agent.heard, sep="\n", file=sys.stderr)
                if "hidden-canary" in "".join(agent.heard):
                    raise SystemExit("a password was read out")
            alike = max(results.count(r) for r in results)
            out["tasks"][task] = dict(agent.count.doc(), seconds=round(seconds / opt.runs, 2), right=right, same=alike)
    rows_ = out["tasks"].values()
    out["total"] = {k: round(sum(r[k] or 0 for r in rows_), 2) for k in ("calls", "cards", "sent", "received", "tokens", "o200k", "seconds")}
    out["ok"] = all(r["right"] == r["same"] == opt.runs for r in rows_)
    print(f"{'':9}" + "".join(f"{k:>10}" for k in ("calls", "cards", "sent", "received", "tokens", "o200k", "seconds", "right", "same")))
    for name, r in [*out["tasks"].items(), ("total", out["total"])]:
        print(f"{name:9}" + "".join(f"{r.get(k, '') if r.get(k) is not None else '-':>10}" for k in ("calls", "cards", "sent", "received", "tokens", "o200k", "seconds", "right", "same")))
    print("tools    ", out["tools"])
    if opt.json:
        Path(opt.json).write_text(json.dumps(out, indent=1))
    return 0 if out["ok"] else 1


if __name__ == "__main__":
    sys.exit(main())
