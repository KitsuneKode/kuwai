"""What an agent hears from the programs it starts on a private desktop (lib/kuwai_desk_jobs.py)."""
import os
import sys
import time

import pytest
from common import ROOT  # noqa: F401
import kuwai_desk_jobs as jobs  # noqa: E402
import kuwai_sandbox_session as sbx  # noqa: E402

PY = sys.executable


@pytest.fixture
def desk():
    windows = []
    made = jobs.Jobs({"PATH": "/usr/bin:/bin"}, lambda: list(windows), sbx._match_launched_client)
    made.windows = windows
    made.ask = lambda **req: made.answer({"timeout": 5, **req}, lambda: False, lambda: False)
    yield made
    for job in made.all.values():
        job.stop()


def test_a_command_answers_with_its_end_and_what_it_said(desk):
    got = desk.ask(argv=["sh", "-c", "echo out; echo err >&2; exit 3"])
    assert (got["job"], got["exit"], got["said_untrusted"]) == ("j1", 3, "out\nerr\n") and "window" not in got


def test_a_program_that_isnt_there_is_named_as_such_and_starts_nothing(desk):
    assert desk.ask(argv=["no-such-program-here"])["code"] == "no_such_program"
    assert desk.ask(job="j1")["code"] == "no_such_job" and not desk.all


def test_a_server_keeps_running_and_only_news_is_told(desk):
    first = desk.ask(argv=[PY, "-u", "-c", "import time; print('up'); time.sleep(.6); print('request'); time.sleep(60)"], timeout=.4)
    assert first["exit"] is None and first["said_untrusted"] == "up\n"
    assert desk.ask(job="j1", timeout=3)["said_untrusted"] == "request\n"
    assert desk.ask(job="j1", timeout=0)["said_untrusted"] == ""


def test_stop_ends_what_the_program_started_too(desk):
    said = desk.ask(argv=["sh", "-c", "sleep 60 & echo $!; wait"], timeout=.4)["said_untrusted"]
    assert desk.ask(job="j1", stop=True, timeout=0)["exit"] is not None
    end = time.monotonic() + 3
    while time.monotonic() < end and os.path.exists(f"/proc/{int(said)}") and "Z" not in open(f"/proc/{int(said)}/stat").read().rsplit(")")[1].split()[0]:
        time.sleep(.05)
    assert not os.path.exists(f"/proc/{int(said)}") or open(f"/proc/{int(said)}/stat").read().rsplit(")")[1].split()[0] == "Z"


def test_long_output_keeps_its_end_and_says_so(desk):
    got = desk.ask(argv=["seq", "1", "200000"])
    assert got["cut"] and got["said_untrusted"].endswith("199999\n200000\n") and len(got["said_untrusted"]) == jobs.TOLD
    assert len(desk.all["j1"].kept) <= jobs.KEEP


def test_a_window_answers_at_once(desk):
    desk.match = lambda clients, before, pid, app_exited_zero: {"class": "app", "title": "Hi", "at": [0, 0], "size": [9, 9], "pid": pid}
    t0 = time.monotonic()
    got = desk.ask(argv=["sleep", "60"])
    assert got["window"]["title"] == "Hi" and time.monotonic() - t0 < 2


def test_the_kernel_ends_these_before_the_screen(desk):
    desk.ask(argv=["sleep", "60"], timeout=.3)
    assert open(f"/proc/{desk.all['j1'].proc.pid}/oom_score_adj").read().strip() == jobs.FIRST_TO_GO


def test_nothing_starts_once_the_person_has_it(desk):
    assert desk.answer({"argv": ["true"]}, lambda: True, lambda: False)["code"] == "person_has_it" and not desk.all
