"""kuwai-procs lists yours first, the system's last, with what the launcher needs to draw and end a row."""
import json
import os
import subprocess
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
PROCS = ROOT / "bin/kuwai-procs"


def listing(*query):
    r = subprocess.run([str(PROCS), *query], capture_output=True, text=True, timeout=20)
    return json.loads(r.stdout)


def test_yours_come_before_the_systems_and_every_row_says_which():
    rows = listing()
    assert rows
    flags = [r["system"] for r in rows]
    assert flags == sorted(flags), "a system row sits above one of yours"
    for r in rows:
        assert {"exe", "system", "inside", "tabs", "term"} <= r.keys()
        assert "members" not in r


def test_a_process_of_yours_is_named_by_its_binary_and_the_launcher_itself_is_protected():
    p = subprocess.Popen(["sleep", "30"])
    try:
        rows = listing("sleep")
        mine = [r for r in rows if r["pid"] == p.pid]
        assert mine and mine[0]["exe"] == "sleep" and mine[0]["mine"] and not mine[0]["system"]
        me = [r for r in listing("python") if r["pid"] == os.getpid()]
        assert not me or (me[0]["protected"] and me[0]["system"])
    finally:
        p.kill()
        p.wait()
