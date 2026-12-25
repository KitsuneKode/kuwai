import signal
import subprocess
import sys
import time
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[1]
if str(ROOT / "lib") not in sys.path:
    sys.path.insert(0, str(ROOT / "lib"))

from look import reload

READY = "import signal,sys,time\n{early}\nprint('up',flush=True)\ntime.sleep({late})\n{handler}\nprint('ready',flush=True)\ntime.sleep(30)\n"
CAUGHT = "signal.signal(signal.SIGUSR1, lambda *_: print('reloaded', flush=True))"
BLOCKED = "signal.pthread_sigmask(signal.SIG_BLOCK, [signal.SIGUSR1])"


@pytest.fixture
def program(monkeypatch):
    monkeypatch.delenv("KUWAI_APP_RELOAD", raising=False)
    started = []

    def start(early="", late=0, handler=""):
        child = subprocess.Popen(
            [sys.executable, "-c", READY.format(early=early, late=late, handler=handler)],
            stdout=subprocess.PIPE, text=True,
        )
        started.append(child)
        assert child.stdout.readline() == "up\n"
        return child

    yield start
    for child in started:
        child.kill()
        child.wait()
        child.stdout.close()


def test_a_terminal_that_is_still_starting_is_left_alive(program):
    child = program()
    assert reload.send([child.pid], signal.SIGUSR1, wait=0.1) == 0
    time.sleep(0.1)
    assert child.poll() is None


@pytest.mark.parametrize("ready", [CAUGHT, BLOCKED])
def test_a_ready_terminal_is_told_at_once(program, ready):
    child = program(early=ready)
    begun = time.monotonic()
    assert reload.send([child.pid], signal.SIGUSR1, wait=5) == 1
    assert time.monotonic() - begun < 2
    assert child.poll() is None


def test_a_terminal_that_becomes_ready_in_time_still_gets_the_new_look(program):
    child = program(late=0.3, handler=CAUGHT)
    assert reload.send([child.pid], signal.SIGUSR1, wait=10) == 1
    assert {child.stdout.readline(), child.stdout.readline()} == {"ready\n", "reloaded\n"}


def test_a_closed_terminal_costs_no_waiting(program):
    child = program()
    child.kill()
    child.wait()
    begun = time.monotonic()
    assert reload.send([child.pid], signal.SIGUSR1, wait=10) == 0
    assert time.monotonic() - begun < 2


def test_the_tests_themselves_never_reach_a_real_terminal():
    import os

    assert os.environ["KUWAI_APP_RELOAD"] == "0"
    assert reload.send([os.getpid()], signal.SIGUSR1) == 0
