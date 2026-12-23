"""Kuu's life in a sandbox desktop: started and stopped every way the owner can, and nothing left behind.

python tests/act/kuu_desktop_check.py [--id ks] [--shots DIR]
Uses the shell's own service (key, `kuwai kuu`, the pill's Cancel, the lock), never the live desktop.
The sandbox has no microphone; the speech path is tests/act/kuu_speech.py."""
import argparse
import json
import sys
import time
from pathlib import Path

from kuu_bench import ROOT, sandbox, sandbox_base_dir

PROBE = """import json,os,sys
rows=[]
for p in os.listdir('/proc'):
    if p.isdigit():
        try: line=open(f'/proc/{p}/cmdline').read().replace('\\0',' ')
        except OSError: continue
        if 'kuwai-kuu' in line and 'probe' not in line: rows.append(line[:120])
json.dump(rows,open('/run/k/kuu-probe.new','w'));os.replace('/run/k/kuu-probe.new','/run/k/kuu-probe')
"""


class Box:
    def __init__(self, sid):
        self.id, self.here = sid, sandbox_base_dir() / sid

    def start(self):
        patience = time.monotonic() + 400
        while True:
            got = sandbox("start", "--worktree", ROOT, "--id", self.id, "--monitors", "1920x1080@60:1", "--ttl", "10m")
            if got["ok"]:
                return
            if got["error"]["code"] != "too_many_sandboxes" or time.monotonic() > patience:
                raise SystemExit(got)
            time.sleep(2)

    def ipc(self, *args):
        return str(sandbox("ipc", self.id, *args).get("result", "")).strip()

    def status(self):
        got = sandbox("ipc", self.id, "kuu", "status")
        raw = next((v for v in got.values() if isinstance(v, str) and v.strip().startswith("{")), None)
        return json.loads(raw) if raw else got

    def until(self, what, test, wait=6):
        end = time.monotonic() + wait
        while time.monotonic() < end:
            if test():
                return True
            time.sleep(0.1)
        return False

    def processes(self):
        out = self.here / "kuu-probe"
        out.unlink(missing_ok=True)
        sandbox("launch", self.id, "--timeout", "0.1", "--", "python3", "-c", PROBE)
        self.until("probe", out.exists, 4)
        return json.loads(out.read_text()) if out.exists() else ["probe failed"]

    def shot(self, name, folder):
        if folder:
            got = sandbox("capture", self.id, "--output", "HEADLESS-1")
            path = got.get("png")
            if path:
                Path(folder, name + ".png").write_bytes(Path(path).read_bytes())


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--id", default="ks")
    ap.add_argument("--shots")
    args = ap.parse_args()
    if args.shots:
        Path(args.shots).mkdir(parents=True, exist_ok=True)
    box, bad = Box(args.id), []

    def check(name, ok, detail=""):
        print(("ok   " if ok else "FAIL ") + name, detail if not ok else "", flush=True)
        if not ok:
            bad.append(name)

    box.start()
    try:
        (box.here / "voxtype").mkdir(exist_ok=True)
        sandbox("launch", box.id, "--", "kitty")
        check("off until asked", not box.status().get("on") and not box.processes())
        t0 = time.monotonic()
        box.ipc("kuu", "say", "workspace three")
        check("answers a typed word", box.until("say", lambda: "Workspace 3" in box.status().get("says", "")), box.status())
        print(f"     first answer from a cold start {time.monotonic() - t0:.1f} s, including the sandbox's own calls")
        box.shot("did", args.shots)
        check("the probe sees it while it runs", len(box.processes()) >= 1)
        box.ipc("kuu", "say", "go to workspace")
        check("a question reaches the pill", box.until("ask", lambda: (box.here / "voxtype/do.json").exists() and json.loads((box.here / "voxtype/do.json").read_text())["result"] == "ask"))
        box.shot("ask", args.shots)
        box.ipc("kuu", "say", "two")
        check("its answer acts", box.until("two", lambda: "Workspace 2" in box.status().get("says", "")), box.status())
        box.ipc("kuu", "say", "purple monkey dishwasher")
        box.until("miss", lambda: "didn't get" in box.status().get("says", ""))
        box.shot("miss", args.shots)

        def ended(name, act, wait=4):
            box.ipc("kuu", "say", "what time is it")
            box.until("on", lambda: ":" in box.status().get("says", ""))
            begin = time.monotonic()
            act()
            off = box.until("off", lambda: not box.status().get("on"), wait)
            took = time.monotonic() - begin
            time.sleep(0.4)
            left = box.processes()
            check(f"{name} ends it", off and not left, [box.status(), left])
            print(f"     in {took:.1f} s")

        ended("“stop everything”", lambda: box.ipc("kuu", "say", "stop everything"))
        ended("the same key", lambda: sandbox("input", box.id, "key", "SUPER+F10"))
        ended("the pill's Cancel", lambda: (box.here / "voxtype/wake.cancel").write_text(str(time.time_ns() // 1000000)))
        ended("kuwai kuu off", lambda: box.ipc("kuu", "off"))
        ended("locking", lambda: box.ipc("lock", "lock"))
        check("nothing starts while locked", "Not while" in json.dumps(sandbox("ipc", box.id, "kuu", "say", "workspace four")))
        box.ipc("lock", "unlock")
        time.sleep(1)
        leases = json.loads(next(iter((box.here.rglob("act/leases.json"))), box.here / "none").read_text() or "{}") if list(box.here.rglob("act/leases.json")) else {}
        check("no permission outlives it", "kuu-session" not in json.dumps(leases), leases)
    finally:
        sandbox("stop", box.id)
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
