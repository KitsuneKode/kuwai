"""Runs inside a sandbox: an agent, through kuwai's own MCP server, keeps using its private desktop while that sandbox's screen locks.

`python3 agent_desktop_probe.py WORKTREE OUT`. The scenario outside locks the screen between the two halves
by creating OUT/locked, and ends it with OUT/end. Everything seen is written to OUT as JSON and PNG.
"""
import base64
import json
import os
import subprocess
import sys
import time
from pathlib import Path

TICKER = "i=0; while :; do i=$((i+1)); printf '\\rtick %s ' $i; sleep 0.2; done"
REACH = ("test ! -e /run/k/hypr/{sig} && test ! -e /run/k/kuwai && test ! -e /run/k/quickshell "
         "&& ! loginctl unlock-sessions && test ! -e /dev/input && echo apart > /tmp/reach; exec sleep 1")


class Agent:
    def __init__(self, worktree):
        self.p = subprocess.Popen([str(worktree / "bin/kuwai"), "mcp", "--agent", "claude"], stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True)
        self.n = 0

    def tool(self, name, **args):
        self.n += 1
        self.p.stdin.write(json.dumps({"jsonrpc": "2.0", "id": self.n, "method": "tools/call", "params": {"name": name, "arguments": args}}) + "\n")
        self.p.stdin.flush()
        return json.loads(self.p.stdout.readline())["result"]


def wait_for(path, seconds):
    end = time.monotonic() + seconds
    while not path.exists():
        if time.monotonic() > end:
            raise SystemExit(f"nobody made {path.name}")
        time.sleep(0.05)


def main():
    worktree, out = Path(sys.argv[1]), Path(sys.argv[2])
    out.mkdir(exist_ok=True)
    seen = {"steps": []}
    agent = Agent(worktree)

    def step(what, picture=None, **args):
        r = agent.tool(**args)
        said = json.loads(r["content"][0]["text"])
        ok = not r["isError"] and not said.get("exit")
        seen["steps"].append({"step": what, "ok": ok, "said": said})
        shot = next((c["data"] for c in r["content"] if c["type"] == "image"), None)
        if picture and shot:
            (out / picture).write_bytes(base64.b64decode(shot))
        return ok, shot

    def flush(name):
        tmp = out / "tmp.json"
        tmp.write_text(json.dumps(seen))
        os.replace(tmp, out / name)

    step("start", name="desktop_start")
    step("open a terminal", name="desktop_run", command=["kitty", "sh", "-c", TICKER])
    step("open another", name="desktop_run", command=["kitty", "sh"])
    step("type", "before-lock.png", name="desktop_input", look=True, actions=[
        {"type": "text", "text": "echo typed before the lock"}, {"type": "key", "key": "Return"}, {"type": "wait", "ms": 400}])
    flush("before.json")
    wait_for(out / "locked", 60)
    _, a = step("look while locked", name="desktop_look")
    time.sleep(1)
    _, b = step("look a second later", name="desktop_look")
    seen["still_drawing"] = bool(a and b and a != b)
    step("type while locked", "while-locked.png", name="desktop_input", look=True, actions=[
        {"type": "text", "text": "echo typed while locked | tee /tmp/proof"}, {"type": "key", "key": "Return"}, {"type": "wait", "ms": 400}])
    seen["input_arrived"], _ = step("the file it typed is there", name="desktop_run", wait_s=1, command=["grep", "-q", "^typed while locked$", "/tmp/proof"])
    step("try to reach the locked screen", name="desktop_run", wait_s=2, command=["sh", "-c", REACH.format(sig=os.environ["HYPRLAND_INSTANCE_SIGNATURE"])])
    seen["cannot_reach_the_screen"], _ = step("it could not", name="desktop_run", wait_s=1, command=["grep", "-q", "apart", "/tmp/reach"])
    flush("during.json")
    wait_for(out / "end", 60)
    step("stop", name="desktop_stop")
    flush("end.json")


if __name__ == "__main__":
    main()
