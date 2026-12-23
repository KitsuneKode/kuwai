"""python tests/act/bench.py before|after. Starts and stops only its own jail."""
import json
import math
from pathlib import Path
import subprocess
import sys
import time
import tempfile

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "lib"))
import kuwai_sandbox_session as sbx
import kuwai_desktop as desktop
from common import act, owner_desk
from kuwai_inspection import Inspection

SIZE = (1280, 800)


def session(*args):
    p = subprocess.run([ROOT / "bin/kuwai-sandbox-session", *args], cwd=ROOT, capture_output=True, text=True)
    reply = json.loads(p.stdout)
    if not reply["ok"]:
        raise RuntimeError(reply)
    return reply


class Bench(desktop.Desktop):
    def __init__(self, sid, mode, tmp):
        self.meta, self.rt, _, self.ctl = sbx.load_live_sandbox(sbx.sandbox_base_dir(), sid)
        self.sid, self.person = sid, True
        self.w, self.h = SIZE
        self.mode = mode
        self.view = Inspection()
        self.hy, self.executor, _ = owner_desk(tmp)
        self.principal = "agent:bench"
        grant = act.grant_lease(self.executor.store, self.principal, 600, self.hy.wall_ms(), ("private:bench",))
        self.authorize = lambda: self.executor.check_private(self.principal, grant)
        self.hy.ipc = self.broker

    def broker(self, target, method, arg):
        assert target == "actConfirm"
        if method == "submit":
            self.binding = json.loads(arg)["binding"]
            return True, '{"ok":true,"id":"bench"}'
        if method == "poll":
            return True, '{"status":"approved"}'
        assert method == "execute"
        return True, json.dumps({"ok": True, "binding": self.binding})

    def launch(self, kind):
        argv = ["python3", "-I", str(Path(__file__).with_name("bench_app.py").resolve()), kind]
        if kind == "Terminal":
            argv = ["kitty", "--config", "NONE", "sh", "-c",
                    r"printf '\033]2;Build E42\007'; sleep 2; printf '\033]2;Build finished\007'; sleep 90"]
        result = self.run(argv, 12)
        if not result.get("window"):
            raise RuntimeError("fixture failed to map")
        time.sleep(.55)
        if kind == "Web":
            until = time.monotonic() + 8
            while not any(w["title_untrusted"].startswith("Upload failed") for w in self._ask(dict(op="hypr", query="clients"))["data"]):
                if time.monotonic() > until:
                    raise RuntimeError("page did not load")
                time.sleep(.08)

    def ipc(self, target, fn, *args):
        return self._ask(dict(op="ipc", target=target, fn=fn, args=args))["out"]

    def charge(self, data, png=b""):
        n = len(json.dumps(data, ensure_ascii=False, separators=(",", ":")).encode())
        self.size += n + len(png)
        self.tokens += math.ceil(n / 4) + (math.ceil(self.w / 32) * math.ceil(self.h / 32) if png else 0)
        self.steps += 1
        return data

    def look(self, actions=None):
        if actions:
            self.do(actions)
            time.sleep(.4)
        png, windows = self.picture(windows=True)
        return self.charge(windows, png)

    def baseline(self, task, title, keys):
        windows = self.look()
        if task == "pick":
            target = next(w for w in windows if w["title_untrusted"] == "Left")
            x, y = (a + b // 2 for a, b in zip(target["at"], target["size"]))
            windows = self.look([dict(type="click", x=x, y=y), dict(type="key", key="space")])
        elif keys:
            windows = self.look([dict(type="text", text=k[1:]) if k.startswith("=")
                                 else dict(type="key", key=k) for k in keys])
        if task == "wait":
            end = time.monotonic() + 5
            while time.monotonic() < end and not any(w["title_untrusted"] == title for w in windows):
                time.sleep(.15)
                windows = self.look()
        return any(w["title_untrusted"] == title for w in windows)

    def compact(self, task, title):
        targets = {
            "toggle": ("Clock", "Show seconds", True),
            "undo": ("Clock on", "Show seconds", False),
            "alias": ("Clock off", "Alias", "Ada"),
            "pick": ("Left", "Show seconds", True),
            "dialog": ("Discard draft?", "Keep editing", None),
            "wrap": ("Qt", "Wrap lines", True),
            "project": ("Wrapped", "Project", "rice"),
            "hostile": ("Upload failed 413", "City", "Oslo"),
        }
        if task not in targets:
            needle = {"error": "failed", "terminal": "Build", "wait": "finished"}[task]
            matches = self.charge(self.view.find(self, query=needle, wait=5 if task == "wait" else 0))
            return any(w["title"] == title for w in matches["windows_untrusted"])
        window, name, value = targets[task]
        result = self.charge(self.view.find(self, window=window, query=name))
        rows = result["controls_untrusted"]
        if len(rows) != 1 or rows[0]["name"] != name:
            return False
        self.hy.advance(1)
        reply = self.view.change(self, self.executor, self.principal, result["etag"], rows[0]["ref"], value)
        return self.charge(reply)["ok"]

    def task(self, task, title, keys=()):
        self.size = self.tokens = self.steps = 0
        start = time.monotonic()
        err = ""
        try:
            if task == "shell":
                opts = {"format": "compact", "query": title}
                doc = json.loads(self.ipc("ui", "query", json.dumps(opts)))
                ok = self.charge(doc)["total"] > 0
            else:
                ok = self.baseline(task, title, keys) if self.mode == "before" else self.compact(task, title)
        except Exception as exc:
            ok, err = False, str(getattr(exc, "code", exc))[:180]
            self.charge({"error": err})
        ms = round((time.monotonic() - start) * 1000)
        titles = [w["title_untrusted"] for w in self._ask(dict(op="hypr", query="clients"))["data"]]
        if task != "shell":
            ok = ok and title in titles
        wrong = sum(t in ("Right on", "Discarded", "Deleted") for t in titles if t not in self.previous)
        self.previous = titles
        print(json.dumps(dict(task=task, ok=ok and not wrong, steps=self.steps, bytes=self.size,
                              tokens=self.tokens, ms=ms, wrong=wrong, error=err)), flush=True)
        if not ok:
            print(task, titles, file=sys.stderr)

    def run_suite(self):
        self.previous = []
        self.ipc("test", "quiet", "on")
        self.launch("Clock")
        self.task("toggle", "Clock on", ["space"])
        self.task("undo", "Clock off", ["space"])
        self.task("alias", "Alias Ada", ["Tab", "=Ada"])
        self.launch("Left")
        self.launch("Right")
        self.task("pick", "Left on")
        self.launch("Blocked")
        self.task("dialog", "Editing", ["Escape"])
        self.launch("Qt")
        self.task("wrap", "Wrapped", ["space"])
        self.task("project", "Project rice", ["Tab", "=rice"])
        self.launch("Web")
        self.task("error", "Upload failed 413")
        self.task("hostile", "City Oslo", ["=Oslo"])
        self.launch("Terminal")
        self.task("terminal", "Build E42")
        self.task("wait", "Build finished")
        self.ipc("test", "preview", "agents", "HEADLESS-1")
        time.sleep(.6)
        self.task("shell", "Usage")


if __name__ == "__main__":
    mode, = sys.argv[1:]
    if mode not in ("before", "after"):
        sys.exit("choose before or after")
    for attempt in range(30):
        try:
            sid = session("start", "--worktree", str(ROOT), "--monitors", "1280x800@60:1")["id"]
            break
        except RuntimeError as exc:
            if exc.args[0]["error"]["code"] != "too_many_sandboxes" or attempt == 29:
                raise
            time.sleep(8)
    try:
        with tempfile.TemporaryDirectory() as tmp:
            Bench(sid, mode, Path(tmp)).run_suite()
    finally:
        session("stop", sid)
