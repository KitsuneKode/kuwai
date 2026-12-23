"""python tests/act/bench.py before. Starts and stops only its own jail."""
import json
import math
from pathlib import Path
import subprocess
import sys
import time

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "lib"))
import kuwai_sandbox_session as sbx
import kuwai_desktop as desktop

SIZE = (1280, 800)


def session(*args):
    p = subprocess.run([ROOT / "bin/kuwai-sandbox-session", *args], cwd=ROOT, capture_output=True, text=True)
    reply = json.loads(p.stdout)
    if not reply["ok"]:
        raise RuntimeError(reply)
    return reply


class Bench(desktop.Desktop):
    def __init__(self, sid, mode):
        self.meta, self.rt, _, self.ctl = sbx.load_live_sandbox(sbx.sandbox_base_dir(), sid)
        self.sid, self.person = sid, True
        self.w, self.h = SIZE
        self.mode = mode

    def launch(self, kind):
        argv = ["python3", "-I", str(Path(__file__).with_name("bench_app.py").resolve()), kind]
        if kind == "Terminal":
            argv = ["kitty", "--config", "NONE", "sh", "-c",
                    r"printf '\033]2;Build E42\007'; sleep 2; printf '\033]2;Build finished\007'; sleep 90"]
        result = self.run(argv, 12)
        if not result.get("window"):
            raise RuntimeError("fixture failed to map")
        time.sleep(.55)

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
                ok = self.baseline(task, title, keys)
        except Exception as exc:
            ok, err = False, str(exc)[:180]
        ms = round((time.monotonic() - start) * 1000)
        titles = [w["title_untrusted"] for w in self._ask(dict(op="hypr", query="clients"))["data"]]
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
    if mode != "before":
        sys.exit("choose before")
    for attempt in range(30):
        try:
            sid = session("start", "--worktree", str(ROOT), "--monitors", "1280x800@60:1")["id"]
            break
        except RuntimeError as exc:
            if exc.args[0]["error"]["code"] != "too_many_sandboxes" or attempt == 29:
                raise
            time.sleep(8)
    try:
        Bench(sid, mode).run_suite()
    finally:
        session("stop", sid)
