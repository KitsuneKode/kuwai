"""python tests/act/agent_jobs.py [--repo CHECKOUT] [--job NAME] [--json FILE] [--show]

The jobs a coding agent has on a private desktop, done through the real MCP server: a dev server and its page, a web
form, apps in three toolkits, input, the clipboard, a failing command, the agent's own shell, a killed agent, a sign-in
and a film. No model runs and no card is shown: a script makes the calls and answers. Everything happens on desktops
of its own, in a runtime folder of its own, which it stops.

--repo measures an older checkout. Where that has no tool for a job, the script does what its agent had to do, with
pictures, coordinates and the Tab key, and says "by hand". Calls, cards and tokens are counted as in agent_bench.py.
"""
import argparse
import contextlib
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import time
from pathlib import Path

HERE = Path(__file__).resolve().parent
PROJECT = HERE / "jobs_project"
REPO = Path(sys.argv[sys.argv.index("--repo") + 1]).resolve() if "--repo" in sys.argv else HERE.parents[1]
sys.path[:0] = [str(REPO / "lib"), str(REPO / "tests/act")]
import agent_bench as bench  # noqa: E402
import kuwai_desktop as desktop  # noqa: E402
import kuwai_mcp as mcp  # noqa: E402
from private_desktop import private_base, processes  # noqa: E402

RUNTIME = Path(os.environ["XDG_RUNTIME_DIR"])
PAGE = "http://127.0.0.1:5173"
CHROME = next((c for c in ("google-chrome-stable", "chromium") if Path("/usr/bin", c).exists()), None)
ELECTRON = next((p.name for p in sorted(Path("/usr/bin").glob("electron[0-9]*"), reverse=True)), None)
BROWSER = [CHROME, "--no-first-run", "--no-default-browser-check", "--password-store=basic"]
TOOLS = {t["name"] for t in mcp.TOOLS}
CHILD = """
import os, sys, time
sys.path[:0] = [sys.argv[1] + "/lib", sys.argv[1] + "/tests/act"]
import agent_bench, kuwai_desktop
from pathlib import Path
env = eval(sys.argv[2])
os.environ["XDG_RUNTIME_DIR"] = env["XDG_RUNTIME_DIR"]
agent_bench.AGENT, kuwai_desktop.GRACE_S = "agent:killed", 4
agent = agent_bench.Agent(env, Path(sys.argv[3]))
agent.call("desktop_start")
agent.call("desktop_run", command=["sh", "-c", 'exec -a "$1" sleep 300', "sh", sys.argv[4]], wait_s=0.3)
print("up", flush=True)
time.sleep(60)
"""


class Cant(Exception):
    pass


def need(true, why):
    if not true:
        raise Cant(why)


class Jobs:
    def __init__(self, agent, owner):
        self.a = agent
        self.owner = owner

    def call(self, name, **args):
        got = self.a.call(name, **args)
        return got if isinstance(got, str) else json.dumps(got, ensure_ascii=False)

    def run(self, *command, wait_s=8):
        return self.call("desktop_run", command=list(command), wait_s=wait_s)

    def act(self, *actions, look=False):
        return self.call("desktop_input", actions=list(actions), look=look)

    def by_name(self, window, *steps):
        said = self.call("desktop_change", window=window, steps=[dict(zip(("name", "value"), s)) for s in steps])
        need(said.startswith("done"), said)
        return said

    def title(self, starts, seconds=4):
        end = time.monotonic() + seconds
        while time.monotonic() < end:
            if starts in (said := self.call("desktop_find")):
                return said
            time.sleep(.2)
        raise Cant(f"never saw {starts}: {said}")

    def tabs(self, *parts):
        """A form by keyboard: each part is typed or pressed, then Tab."""
        out = [dict(type="click", x=700, y=600)]
        for part in parts:
            out += [dict(type="key", key="Tab")] + ([part] if part else [])
        return out

    def server(self):
        said = self.run("python3", "server.py", wait_s=1)
        need("ready on 5173" in said or "desktop_web" not in TOOLS, said)
        return said

    def page(self):
        self.server()
        if "desktop_web" in TOOLS:
            said = self.call("desktop_web", url=PAGE)
            need("Delivery takes two days" in said and "missing stock list" in said and "hidden-canary" not in said, said)
            return "read as text, with the console error"
        self.run(*BROWSER, f"--app={PAGE}")
        time.sleep(1)
        self.call("desktop_look")
        return "by hand: a picture, no text and no console"

    def form(self):
        if "desktop_web" in TOOLS:
            receipt = str(PROJECT / "server.py")
            said = self.by_name("p1", ("Name", "Ada"), ("City", "Oslo"), ("Size", "Large"), ("Send news", True), ("Pick up", True), ("Receipt", receipt), ("Place order",))
            need("Order received" in said and "size=Large" in said and "server.py" in said, said)
            return "by name, with the file"
        key = lambda k: dict(type="key", key=k)
        text = lambda t: dict(type="text", text=t)
        self.act(*self.tabs(None, text("Ada"), text("Oslo"), None, text("L"), key("space")), look=True)
        self.act(key("Tab"), key("space"), key("Tab"), key("Tab"), key("Return"), dict(type="wait", ms=800), look=True)
        self.title("Thanks")
        return "by hand: Tab, keys and two pictures, no file"

    def ready(self, name):
        """What an earlier job would have left, not counted. Each job has a desktop of its own, so its window fills it."""
        if name in ("form", "input"):
            self.server()
        if name == "form":
            self.call("desktop_web", url=PAGE) if "desktop_web" in TOOLS else self.run(*BROWSER, f"--app={PAGE}", wait_s=12)
            time.sleep(1)

    def gtk(self):
        return self.toolkit("gtk_app.py", "Gtk four")

    def qt(self):
        return self.toolkit("qt_app.py", "Qt six")

    def toolkit(self, file, window):
        self.run("python3", file, wait_s=12)
        said = self.by_name(window, ("Title", "hi"), ("Loud", True), ("Save",))
        need("Saved hi True" in said, said)
        return "by name"

    def electron(self):
        need(ELECTRON, "Electron isn't installed")
        self.run(ELECTRON, "notes", wait_s=12)
        time.sleep(1)
        if "nothing" not in (said := self.call("desktop_change", window="Notes", steps=[dict(name="Title", value="hi"), dict(name="Save note")])) and said.startswith("done"):
            self.title("Saved hi")
            return "by name"
        self.act(*self.tabs(None), look=True)
        self.act(dict(type="text", text="hi"), dict(type="key", key="Tab"), dict(type="key", key="Return"), look=True)
        self.title("Saved hi")
        return "by hand: the names failed, then Tab and two pictures"

    def input(self):
        need(CHROME, "No browser is installed")
        self.run(*BROWSER, f"--app={PAGE}/play.html", wait_s=12)
        self.title("play")
        time.sleep(1)
        self.call("desktop_look")
        self.act(dict(type="drag", x1=150, y1=150, x2=450, y2=150, ms=500), dict(type="click", x=600, y=500, button="right"),
                 dict(type="key", key="CTRL+K"), dict(type="click", x=200, y=310), dict(type="text", text="abc"), dict(type="wait", ms=300),
                 dict(type="key", key="CTRL+A"), dict(type="key", key="CTRL+C"), dict(type="scroll", x=600, y=500, dy=300))
        self.title("play drop menu scroll shortcut")
        self.run("sh", "-c", 'test "$(wl-paste -n)" = abc && printf pasted | wl-copy', wait_s=2)
        self.act(dict(type="key", key="CTRL+V"))
        self.title("typed:pasted")
        return "drag, right click, shortcut, typing, scroll, clipboard both ways"

    def command(self):
        passed = self.run("sh", "-c", "sleep .3; echo 9 tests passed", wait_s=4)
        need("9 tests passed" in passed, passed)
        failed = self.run("sh", "-c", "echo 2 of 9 tests failed; exit 3")
        need("2 of 9 tests failed" in failed and '"exit":3' in failed.replace(" ", ""), "a failed test reads as a failed desktop, a passed one takes the whole wait: " + failed)
        return "output and exit code, passed and failed"

    def shell(self):
        need((REPO / "lib/kuwai_desk_shell.py").exists(), "its shell has no way in")
        done = subprocess.run(["bash", "-c", f"{REPO}/bin/kuwai-desktop exec -- python3 -c 'import os; print(os.environ[\"WAYLAND_DISPLAY\"]); raise SystemExit(4)'"],
                              cwd=PROJECT, capture_output=True, text=True, timeout=30, env={**os.environ, **self.a.env, "PATH": os.environ["PATH"]})
        need(done.returncode == 4 and "wayland" in done.stdout, f"{done.returncode} {done.stdout}{done.stderr}")
        return "same desktop, output and exit code"

    def killed(self):
        base = desktop.base_dir(self.a.env)
        with tempfile.TemporaryDirectory() as tmp:
            marker = f"left-{os.getpid()}"
            other = subprocess.Popen([sys.executable, "-c", CHILD, str(REPO), repr(self.a.env), tmp, marker], stdout=subprocess.PIPE, text=True)
            try:
                need(other.stdout.readline().strip() == "up", "the second agent didn't start")
                need(len(desktop.live(base)) == 2 and len(processes(marker)) > 0, "two agents, two desktops")
            finally:
                other.kill()
                other.wait()
            t0 = time.monotonic()
            while time.monotonic() - t0 < 12 and len(desktop.live(base)) > 1:
                time.sleep(.2)
            need(len(desktop.live(base)) == 1, "its desktop and server run on")
            need(not [p for p in processes(marker) if p != other.pid], "its server runs on")
        return f"gone {time.monotonic() - t0:.1f} s after it, with a grace of 4"

    def hand(self):
        need("desktop_hand" in TOOLS, "it can't ask")
        self.a.server.patience = .5
        self.call("desktop_hand", task="Sign in to the shop")
        self.owner.take()
        held = self.call("desktop_find")
        need("person" in held and "window" not in held, held)
        self.owner.give()
        said = self.call("desktop_hand")
        need("given_back" in said, said)
        return "asked, saw nothing meanwhile, has it back"

    def film(self):
        need("desktop_film" in TOOLS, "nothing the person can open")
        self.call("desktop_film")
        self.act(dict(type="move", x=300, y=300), dict(type="wait", ms=900))
        film = json.loads(self.call("desktop_film", stop=True))["file"]
        picture = json.loads(self.call("desktop_look", save=True))["file"]
        need(Path(film).stat().st_size > 1000 and Path(picture).read_bytes()[:4] == b"\x89PNG", film)
        return "an MP4 and a PNG"


JOBS = [n for n in vars(Jobs) if n in ("page", "form", "gtk", "qt", "electron", "input", "command", "shell", "killed", "hand", "film")]


@contextlib.contextmanager
def desk(cache):
    real = RUNTIME
    with tempfile.TemporaryDirectory(prefix="aj") as tmp, private_base(real) as base:
        rt = Path(tmp)
        for name in ("systemd", "bus"):
            (rt / name).symlink_to(real / name)
        os.environ["XDG_RUNTIME_DIR"] = str(rt)
        env = {"PATH": "/usr/bin:/bin", "HOME": str(Path.home()), "XDG_RUNTIME_DIR": str(rt), "KUWAI_DESK_BASE": str(base), "XDG_CACHE_HOME": cache}
        agent = bench.Agent(env, rt)
        agent.env = env
        answer = agent.hy.ipc
        agent.hy.ipc = lambda target, method, arg: (True, "") if target == "agentdesktops" else answer(target, method, arg)
        said = agent.call("desktop_start", folder=str(PROJECT))
        agent.sid = said["id"] if isinstance(said, dict) else re.search(r'"id":"([^"]+)"', said)[1]
        try:
            yield agent, desktop.Desktop(env, agent.sid)
        finally:
            for sid, _meta, _state in desktop.live(base):
                desktop.Desktop(env, sid).stop()


def main():
    p = argparse.ArgumentParser()
    p.add_argument("--repo")
    p.add_argument("--job", choices=JOBS, action="append")
    p.add_argument("--json")
    p.add_argument("--show", action="store_true", help="print what the agent hears")
    opt = p.parse_args()
    out = {}
    cache = tempfile.mkdtemp(prefix="ajc")
    try:
        for name in opt.job or JOBS:
            with desk(cache) as (agent, owner):
                jobs = Jobs(agent, owner)
                jobs.ready(name)
                agent.fresh()
                t0 = time.monotonic()
                try:
                    how, works = getattr(jobs, name)(), True
                except Cant as exc:
                    how, works = str(exc)[:200], False
                out[name] = dict(works=works, how=how, seconds=round(time.monotonic() - t0, 2), **agent.count.doc())
                if opt.show:
                    print(f"--- {name}", *agent.heard, sep="\n", file=sys.stderr)
                if "hidden-canary" in "".join(agent.heard):
                    raise SystemExit("a password was read out")
    finally:
        shutil.rmtree(cache)
    for name, r in out.items():
        print(f"{name:9}{'works' if r['works'] else 'no':6}{r['calls']:>4} calls{r['cards']:>3} cards{r['tokens']:>7} tokens{r['seconds']:>7} s  {r['how']}")
    if opt.json:
        Path(opt.json).write_text(json.dumps(out, indent=1))
    return 0 if all(r["works"] for r in out.values()) else 1


if __name__ == "__main__":
    raise SystemExit(main())
