"""A key answers at once: what a key, an agent's hook or a timer starts stays a small program.

The budget is CPU, not time on the clock, and it is counted in bare Python starts measured
beside it on the same machine, so a slow or busy one doesn't fail it. Each helper is held to
about twice what it costs today: a heavy import or a second interpreter at start-up breaks
it, noise doesn't. Everything runs in an empty home, with no session to reach.
"""
import os
import resource
import subprocess
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[1]
RUNS = 7

BUDGET = {
    "kuwai-settings get clock24": 5,
    "kuwai-settings set clock24 true": 6,
    "kuwai-agent-hook --agent cursor --event stop": 6,
    "kuwai-paste --class=kitty --address=0x1": 7,
    "kuwai-hotwatch": 6,
    "kuwai-wallstep saver next": 13,
    "kuwai-wallstep still next": 10,
}


@pytest.fixture(scope="module")
def session(tmp_path_factory):
    home = tmp_path_factory.mktemp("budget")
    stubs = home / "bin"
    stubs.mkdir()
    for name in ("qs", "hyprctl", "systemctl", "notify-send", "gdbus", "busctl", "wtype", "awww"):
        (stubs / name).write_text("#!/bin/sh\nexit 0\n")
        (stubs / name).chmod(0o755)
    walls = home / "Pictures/Wallpapers"
    walls.mkdir(parents=True)
    for name in ("a.jpg", "b.jpg"):
        (walls / name).write_bytes(b"x")
    (home / "run").mkdir(mode=0o700)
    return {"HOME": str(home), "PATH": f"{stubs}:/usr/bin:/bin", "LANG": "C.UTF-8", "XDG_RUNTIME_DIR": str(home / "run"),
            "DBUS_SESSION_BUS_ADDRESS": "unix:path=/nonexistent"}


def cpu(argv, env):
    """The least CPU a few runs took, children included: the least is the one nothing disturbed."""
    spent = []
    for _ in range(RUNS):
        before = resource.getrusage(resource.RUSAGE_CHILDREN)
        subprocess.run(argv, env=env, cwd=env["HOME"], stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
                       stderr=subprocess.DEVNULL, timeout=60)
        after = resource.getrusage(resource.RUSAGE_CHILDREN)
        spent.append(after.ru_utime + after.ru_stime - before.ru_utime - before.ru_stime)
    return min(spent)


@pytest.mark.parametrize("helper", BUDGET)
def test_a_hot_helper_stays_small(session, helper):
    name, *args = helper.split()
    script = ROOT / "bin" / name
    assert script.is_file()
    bare = cpu(["/usr/bin/python3", "-I", "-c", "0"], session)
    took = cpu([str(script), *args], session)
    if os.environ.get("KUWAI_BUDGET_SHOW"):
        print(f"\n{helper}: {took / bare:.1f} of {BUDGET[helper]} ({took * 1000:.0f} ms of CPU)")
    assert took <= BUDGET[helper] * bare, f"{helper} costs {took / bare:.1f} bare Python starts, its budget is {BUDGET[helper]}"
