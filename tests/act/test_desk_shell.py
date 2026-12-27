"""kuwai desktop exec: an agent's own shell reaches that agent's desktop, and only that one (lib/kuwai_desk_shell.py)."""
import io
import json
import os
import signal
import socket
import subprocess
import sys
import tempfile
import time
from pathlib import Path

import pytest
from common import ROOT, act
import kuwai_desk_jobs as jobs
import kuwai_desk_shell as shell
import kuwai_desktop as desktop
import kuwai_leftovers as leftovers
import kuwai_sandbox_session as sbx

EXEC = "import sys, json; sys.path.insert(0, sys.argv[1]); import kuwai_desk_shell as s; from pathlib import Path; sys.exit(s.execute(json.loads(sys.argv[2]), sys.argv[3:]))"


@pytest.fixture
def here():
    """A desktop's end without the desktop: real programs, a real socket, and the permission in the test's hands."""
    made = jobs.Jobs({"PATH": "/usr/bin:/bin"}, lambda: [], sbx._match_launched_client)

    class Desk:
        deny = None
        asked = []

        def follow(self, job, wait_s, limit, argv=None, cwd=None, stop=False):
            if Desk.deny:
                raise Desk.deny
            Desk.asked.append((job, argv, cwd, stop))
            ask = {"job": job, "stop": stop} if job else {"argv": argv, "cwd": cwd, "whole": True}
            got = made.answer({"timeout": wait_s, "limit": limit, **ask}, lambda: False, lambda: False)
            if not got["ok"]:
                raise desktop.DesktopError(got["code"], "Not there.")
            return got

    meta = Path(tempfile.mkdtemp(prefix="k"))
    links = []

    def link(agent=None):
        links.append(shell.Link(meta, Desk, agent=agent or os.getpid()))
        return links[-1]
    state = {"owner": {"pid": os.getpid(), "start": leftovers.start_ticks(os.getpid())}}
    link.rows = [("k7q2", str(meta), state)]
    link.desk, link.jobs, link.meta = Desk, made, meta
    Desk.asked = []
    yield link
    for one in links:
        one.close()
    for job in made.all.values():
        job.stop()


def run(here, *argv, wait=True):
    code = EXEC.replace("import kuwai_desk_shell as s;", f"import kuwai_desk_shell as s; s.agent_of = lambda _p: {os.getpid()};")
    p = subprocess.Popen([sys.executable, "-c", code, str(ROOT / "lib"), json.dumps(here.rows), *argv], stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
    return (*p.communicate(timeout=20), p.returncode) if wait else p


def test_output_and_exit_come_through_as_in_any_shell(here):
    here()
    assert run(here, "sh", "-c", "echo hé; echo no >&2; exit 7") == ("hé\nno\n", "", 7)
    assert here.desk.asked[0][2] == os.path.realpath(os.getcwd())


def test_nothing_of_a_long_output_is_lost(here):
    here()
    out, _, code = run(here, "seq", "1", "200000")
    assert code == 0 and out == "".join(f"{n}\n" for n in range(1, 200001))


def test_a_command_ends_with_the_shell_that_asked(here):
    here()
    p = run(here, "sleep", "60", wait=False)
    end = time.monotonic() + 8
    while not here.jobs.all and time.monotonic() < end:
        time.sleep(.05)
    p.send_signal(signal.SIGKILL)
    p.communicate()
    job = here.jobs.all["j1"].proc
    while job.poll() is None and time.monotonic() < end:
        time.sleep(.05)
    assert job.poll() is not None


def test_a_stranger_is_turned_away_by_the_server_itself(here):
    link = here(agent=2 ** 22 - 3)
    with socket.socket(socket.AF_UNIX) as s:
        s.connect(str(link.path))
        assert json.loads(s.makefile().readline())["error"] == shell.NO_DESKTOP
        time.sleep(.05)
        s.sendall(b'{"argv":["true"]}\n')
    assert not here.jobs.all and link.path.stat().st_mode & 0o777 == 0o600


def test_the_permission_is_asked_every_time(here):
    here()
    here.desk.deny = act.Denied("lease_required")
    out, err, code = run(here, "true")
    assert code == 1 and err.strip() == act.SAY["lease_required"] and not here.jobs.all


def test_only_the_nearest_agents_desktop_is_found(monkeypatch):
    family = {50: [40, 30, 20]}
    monkeypatch.setattr(shell, "ancestors", lambda pid: family.get(pid, []))
    monkeypatch.setattr(shell, "agent_of", lambda server: {7: 40, 8: 20, 9: 99}[server])
    monkeypatch.setattr(shell.leftovers, "start_ticks", lambda pid: 1)
    monkeypatch.setattr(shell.Path, "exists", lambda self: True)
    rows = [(sid, "/x", {"owner": {"pid": pid, "start": start}}) for sid, pid, start in (("outer", 8, 1), ("inner", 7, 1), ("other", 9, 1), ("dead", 7, 2))]
    assert [sid for sid, _ in shell.find(rows, 50)] == ["inner"]


def test_an_agent_is_the_program_behind_the_shells(monkeypatch):
    names = {5: "bash", 4: "claude", 3: "zsh", 2: "systemd"}
    monkeypatch.setattr(shell, "ancestors", lambda pid: {6: [5, 4, 3, 2], 9: [3, 2]}[pid])
    monkeypatch.setattr(shell, "called", names.get)
    assert shell.agent_of(6) == 4 and shell.agent_of(9) is None


def test_without_a_desktop_it_says_what_to_do(capsys):
    assert shell.execute([], ["true"], out=io.StringIO()) == 1 and "desktop_start" in capsys.readouterr().err
