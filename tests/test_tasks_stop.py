"""Stopping a row: asked, watched, forced, and told as it went. Only throwaway processes this file starts itself are
ever signalled: `fence` fails the test before a signal for anything else leaves, and the units are made up."""
import json
import os
import signal
import socket
import subprocess
import sys
import time
from types import SimpleNamespace

import pytest
from taskworld import ROOT, World

from tasks import stop
from tasks.rows import Sampler
from tasks.table import look

STUBBORN = 'trap "" TERM; echo up; i=0; while [ $i -lt 400 ]; do sleep 0.1; i=$((i+1)); done'


@pytest.fixture
def world(tmp_path):
    return World(tmp_path)


def mine(pid):
    """Whether this test run started it."""
    for _ in range(12):
        try:
            with open("/proc/%d/stat" % pid) as f:
                pid = int(f.read().rpartition(")")[2].split()[1])
        except (OSError, ValueError, IndexError):
            return False
        if pid == os.getpid():
            return True
        if pid <= 1:
            return False
    return False


@pytest.fixture(autouse=True)
def fence(monkeypatch):
    """Every pid the code under test may pin has to be one of ours; the pin is what every signal goes through."""
    real, ours = os.pidfd_open, set()

    def pin(pid, *a):
        if pid not in ours and os.path.exists("/proc/%d" % pid):
            assert mine(pid), "a test reached for a process it did not start"
            ours.add(pid)
        return real(pid, *a)
    monkeypatch.setattr(os, "pidfd_open", pin)
    monkeypatch.setattr(stop, "STUCK", 0.8)
    monkeypatch.setattr(stop, "AFTER", 1.5)
    monkeypatch.setattr(stop, "LATER", 0.3)
    return ours


@pytest.fixture
def started(fence, tmp_path):
    held = []

    def start(argv, ready=False, **more):
        more.setdefault("cwd", tmp_path)
        p = subprocess.Popen(argv, stdout=subprocess.PIPE if ready else subprocess.DEVNULL, start_new_session=True, **more)
        held.append(p)
        if ready:
            p.stdout.readline()
        fence.update(tree(p.pid))
        return p
    yield start
    for p in held:
        if p.poll() is None:
            for pid in tree(p.pid)[1:]:
                child = look(pid)
                if child and mine(pid):
                    os.kill(pid, signal.SIGKILL)
            p.kill()
        p.wait()
        if p.stdout:
            p.stdout.close()


def tree(pid):
    kids = {}
    for d in os.listdir("/proc"):
        p = look(int(d)) if d.isdigit() else None
        if p:
            kids.setdefault(p.ppid, []).append(p.pid)
    out, todo = [], [pid]
    while todo:
        out.append(todo.pop())
        todo += kids.get(out[-1], [])
    return out


def sampler(world, **more):
    s = Sampler(str(world.cg), "/proc", 8, system_root=str(world.system), home=str(world.home), weigh=False, **more)
    s.own = "none"
    return s


def ignored(argv, **_):
    return None


def run(world, key, live=(), orders=(), confirmed=False, views=None, start=ignored, **more):
    """Every step told. `live` keeps the made-up unit in step with the real processes; `orders` come one per "stuck"."""
    steps, waiting, seen = [], list(orders), set()

    def turn(wait):
        for unit, top in live:
            if top.poll() is None:
                seen.update(tree(top.pid))
            world.unit(unit, [p for p in seen if look(p)])
        time.sleep(wait)
        return waiting.pop(0) if waiting and steps and steps[-1]["s"] == "stuck" else ""
    turn(0)
    stop.Stop(sampler(world, ask_windows=lambda: views or {}), key, steps.append, confirmed=confirmed, orders=turn, start=start, **more).run()
    return steps


def names_of(steps):
    out = []
    for x in steps:
        if x["s"] != "waiting" and (not out or out[-1] != x["s"]):
            out.append(x["s"])
    return out


def ident(p):
    return "%d:%d" % (p.pid, look(p.pid).start)


def sleeper(tmp_path, name):
    """A sleep of ours under another program's name."""
    fake = tmp_path / name
    fake.write_bytes(open("/usr/bin/sleep", "rb").read())
    fake.chmod(0o755)
    return [str(fake), "60"]


def test_the_whole_group_goes_and_nothing_else(world, started):
    app = started(["sh", "-c", "sleep 60 & sleep 60 & echo up; wait"], ready=True)
    beside = started(["sleep", "60"])
    inside = tree(app.pid)
    assert len(inside) == 3
    steps = run(world, "app-sleeper-1.scope", [("app-sleeper-1.scope", app)])
    assert names_of(steps) == ["asking", "gone", "end"] and steps[-2] == {"s": "gone", "forced": False}
    assert not [p for p in inside if look(p)], "the ones it started went with it"
    assert beside.poll() is None


def test_one_that_ignores_it_is_said_to_be_there_and_goes_only_when_forced(world, started):
    app = started(["sh", "-c", STUBBORN], ready=True)
    steps = run(world, "app-stubborn-1.scope", [("app-stubborn-1.scope", app)], orders=["force"])
    assert names_of(steps) == ["asking", "stuck", "forcing", "gone", "end"]
    assert steps[-2]["forced"] is True and app.wait(timeout=2) == -signal.SIGKILL
    again = started(["sh", "-c", STUBBORN], ready=True)
    steps = run(world, "app-stubborn-2.scope", [("app-stubborn-2.scope", again)], orders=["quit"])
    assert names_of(steps) == ["asking", "stuck"] and again.poll() is None, "it is never forced without being told to"


def test_a_reused_number_is_never_signalled(started):
    p = started(["sleep", "60"])
    start = look(p.pid).start
    assert stop.send(p.pid, start + 1, signal.SIGKILL) == "gone"
    assert stop.send(p.pid, start - 1, signal.SIGKILL) == "gone"
    time.sleep(0.1)
    assert p.poll() is None, "another process with that number is left alone"
    assert stop.send(p.pid, start, signal.SIGTERM) == "sent" and p.wait(timeout=3) == -signal.SIGTERM
    assert stop.send(p.pid, start, signal.SIGKILL) == "gone"


def test_the_start_time_is_read_after_the_process_is_pinned(monkeypatch, started):
    p = started(["sleep", "60"])
    order, pin, seen = [], os.pidfd_open, stop.look
    monkeypatch.setattr(os, "pidfd_open", lambda pid: (order.append("pin"), pin(pid))[1])
    monkeypatch.setattr(stop, "look", lambda pid, root: (order.append("look"), seen(pid, root))[1])
    stop.send(p.pid, 1, signal.SIGKILL)
    assert order == ["pin", "look"], "looked at first, the number could change hands before the signal"


def test_someone_elses_process_is_denied_without_a_signal(monkeypatch, started):
    p = started(["sleep", "60"])
    sent = []
    monkeypatch.setattr(signal, "pidfd_send_signal", lambda *a: sent.append(a))
    monkeypatch.setattr(stop, "look", lambda pid, root: SimpleNamespace(start=7, uid=0, state="S"))
    assert stop.send(p.pid, 7, signal.SIGTERM) == "denied" and sent == []


def test_a_row_that_is_gone_already_is_not_an_error(world):
    for key in ("app-nothing-9.scope", "job:999999:1", "../../init.scope", ""):
        assert run(world, key) == [{"s": "gone", "already": True}], key


def test_what_the_session_needs_is_refused_even_when_confirmed(world, started, tmp_path):
    p, q = started(sleeper(tmp_path, "pipewire")), started(["sleep", "60"])
    no = [{"s": "refused", "why": "session", "reason": "session"}]
    world.unit("app-audio-1.scope", [p.pid])
    assert run(world, "app-audio-1.scope", confirmed=True, forced=True) == no
    world.unit("app-kuwai\\x2dshell-1.scope", [q.pid])
    assert run(world, "app-kuwai\\x2dshell-1.scope", confirmed=True) == no
    assert run(world, "app-audio-1.scope", confirmed=True, process=ident(p)) == no, "nor by itself, from inside its app"
    assert p.poll() is None and q.poll() is None


def test_the_program_this_runs_in_is_refused(world, monkeypatch):
    monkeypatch.setattr(stop.Stop, "ask", lambda self: pytest.fail("it went ahead"))
    world.unit("app-me-1.scope", [os.getpid()])
    out = run(world, "app-me-1.scope", confirmed=True, process="%d:%d" % (os.getpid(), look(os.getpid()).start))
    assert out == [{"s": "refused", "why": "session", "reason": ""}]


def test_what_needs_a_person_is_refused_until_they_say_so(world, started):
    p = started(["sleep", "60"])
    world.unit("app-editor-1.scope", [p.pid])
    views = {p.pid: {"count": 1, "current": True}}
    assert run(world, "app-editor-1.scope", views=views) == [{"s": "refused", "why": "ask", "reason": "current"}]
    assert p.poll() is None
    assert names_of(run(world, "app-editor-1.scope", [("app-editor-1.scope", p)], views=views, confirmed=True)) == ["asking", "gone", "end"]


def test_one_process_of_an_app_goes_and_the_app_stays(world, started):
    app = started(["sh", "-c", "sleep 60 & sleep 61 & echo up; wait"], ready=True)
    one = next(p for p in tree(app.pid) if look(p).cmd == "sleep 60")
    world.unit("app-sleeper-1.scope", tree(app.pid))
    steps = run(world, "app-sleeper-1.scope", process="%d:%d" % (one, look(one).start))
    assert names_of(steps) == ["asking", "gone", "end"]
    assert look(one) is None and app.poll() is None and len(tree(app.pid)) == 2


def test_a_service_is_stopped_through_what_keeps_it_not_shot(world, started):
    p, calls = started(["sleep", "60"]), []
    world.unit("notes.service", [p.pid])

    def manager(argv, **_):
        calls.append(argv)
        p.terminate()
        p.wait()
        world.unit("notes.service", [])
    steps = run(world, "notes.service", confirmed=True, start=manager)
    assert calls == [["systemctl", "--user", "stop", "--no-block", "--", "notes.service"]]
    assert names_of(steps) == ["asking", "gone", "end"]


def test_a_service_that_starts_again_says_so(world, started):
    p, steps = started(["sleep", "60"]), []
    world.unit("notes.service", [p.pid])

    def manager(argv, **_):
        p.kill()
        p.wait()
        world.unit("notes.service", [])

    def restart(wait):
        if steps[-1]["s"] == "gone":
            world.unit("notes.service", [started(["sleep", "62"]).pid])
        time.sleep(wait)
        return ""
    stop.Stop(sampler(world, ask_windows=lambda: {}), "notes.service", steps.append, confirmed=True, orders=restart, start=manager).run()
    assert names_of(steps) == ["asking", "gone", "back"]
    assert steps[-1]["by"] == "service" and steps[-1]["key"] == "notes.service"


def test_a_stubborn_service_is_forced_through_what_keeps_it_too(world, started):
    p, calls = started(["sh", "-c", STUBBORN], ready=True), []
    world.unit("notes.service", [p.pid])
    steps = run(world, "notes.service", orders=["force", "quit"], confirmed=True, start=lambda argv, **_: calls.append(argv))
    assert ["systemctl", "--user", "kill", "-s", "KILL", "--", "notes.service"] in calls
    assert names_of(steps)[:3] == ["asking", "stuck", "forcing"]


def test_a_container_is_stopped_by_its_engine(world, started):
    cid, calls = "cd" * 32, []
    unit = "libpod-%s.scope" % cid
    p = started(["sleep", "60"])
    world.unit(unit, [p.pid], slice="user.slice")

    def engine(argv, **_):
        calls.append(argv)
        if argv[1] == "kill":
            p.kill()
            p.wait()
            world.unit(unit, [], slice="user.slice")
    steps, orders = [], ["force"]

    def turn(wait):
        time.sleep(wait)
        return orders.pop() if orders and steps[-1]["s"] == "stuck" else ""
    s = sampler(world, ask_windows=lambda: {}, ask_containers=lambda e: {cid: {"name": "db", "image": "x", "ports": [], "project": ""}})
    stop.Stop(s, unit, steps.append, orders=turn, start=engine).run()
    assert calls == [["podman", "stop", "--time", "60", cid], ["podman", "kill", cid]]
    assert names_of(steps) == ["asking", "stuck", "forcing", "gone", "end"]


KEEPER = """
import subprocess, sys, time
print("up", flush=True)
while True:
    subprocess.Popen(sys.argv[1:], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL).wait()
    time.sleep(0.2)
"""


@pytest.fixture
def port(monkeypatch):
    from tasks import ports
    monkeypatch.setattr(ports, "EPHEMERAL", 70000)
    with socket.socket() as s:
        s.bind(("127.0.0.1", 0))
        return s.getsockname()[1]


def answers(port, want=True):
    for _ in range(60):
        with socket.socket() as s:
            s.settimeout(0.3)
            if (s.connect_ex(("127.0.0.1", port)) == 0) == want:
                return True
        time.sleep(0.1)
    return False


def serve(port):
    return [sys.executable, "-m", "http.server", str(port), "--bind", "127.0.0.1"]


def server_row(world):
    return next(r for r in sampler(world, ask_windows=lambda: {}).sample()["units"] if r["kind"] == "job")


def test_a_real_server_closes_its_port_and_stays_gone(world, started, port):
    p = started(serve(port), cwd=world.project("shop"), stderr=subprocess.DEVNULL)
    assert answers(port)
    world.unit("app-kitty-1.scope", [p.pid])
    row = server_row(world)
    assert (row["label"], row["project"], row["ports"][0]["port"]) == ("Python file server", "shop", port)
    assert names_of(run(world, row["key"], [("app-kitty-1.scope", p)])) == ["asking", "gone", "end"]
    assert answers(port, want=False)


def test_a_server_something_keeps_alive_is_said_to_be_back_and_by_whom(world, started, port, tmp_path):
    keeper = tmp_path / "supervisord"
    keeper.write_text("#!%s\n%s" % (sys.executable, KEEPER))
    keeper.chmod(0o755)
    top = started([str(keeper), *serve(port)], ready=True, cwd=world.project("shop"))
    assert answers(port)
    world.unit("app-kitty-1.scope", tree(top.pid))
    row = server_row(world)
    assert row["pid"] != top.pid, "what looks after several things is not part of one of them"
    steps = run(world, row["key"], [("app-kitty-1.scope", top)])
    assert names_of(steps) == ["asking", "gone", "back"]
    back = steps[-1]
    assert back["by"] == "Supervisor" and back["byKey"] == "app-kitty-1.scope" and back["pid"] != row["pid"]
    assert answers(port) and top.poll() is None


def test_the_helper_says_each_step_as_a_line_and_takes_the_order_to_force(world, started):
    app = started(["sh", "-c", STUBBORN], ready=True)
    world.unit("app-stubborn-1.scope", [app.pid])
    h = subprocess.Popen([sys.executable, "-I", str(ROOT / "bin/kuwai-procs"), "--stop", "app-stubborn-1.scope", "--confirmed",
                          "--cgroup-root", str(world.cg)], stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True)
    seen = []
    for line in h.stdout:
        seen.append(json.loads(line))
        if seen[-1]["s"] == "stuck":
            h.stdin.write("force\n")
            h.stdin.flush()
        if app.poll() is not None:
            world.unit("app-stubborn-1.scope", [])
    h.stdin.close()
    assert h.wait(timeout=10) == 0 and names_of(seen) == ["asking", "stuck", "forcing", "gone", "end"]
    assert app.wait(timeout=2) == -signal.SIGKILL
