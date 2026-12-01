import os
import subprocess
from pathlib import Path

REPO = Path(__file__).resolve().parents[1]


def run(*args):
    env = {"PATH": "/usr/bin:/bin", "HOME": "/nonexistent", "XDG_STATE_HOME": "/nonexistent/state",
           "XDG_RUNTIME_DIR": "/nonexistent/run"}
    return subprocess.run([str(REPO / "bin" / "kuwai"), *args], capture_output=True, text=True, env=env, timeout=10)


def test_an_unknown_command_says_so_in_one_line():
    r = run("zzqxv", "koipond")
    assert r.returncode == 2
    assert r.stdout == ""
    assert r.stderr == "kuwai: no command 'zzqxv' (kuwai help lists them)\n"


def test_a_near_miss_names_the_command_meant():
    for typed, meant in [("wal", "wall"), ("promte", "promote"), ("updat", "update"), ("doctr", "doctor")]:
        r = run(typed)
        assert r.returncode == 2
        assert r.stderr.count("\n") == 1
        assert f"did you mean '{meant}'?" in r.stderr, r.stderr


def test_help_still_lists_both_halves():
    r = run("help")
    assert r.returncode == 0
    assert "kuwai doctor" in r.stdout and "kuwai start|restart" in r.stdout


def test_every_command_the_dispatchers_know_is_a_suggestion_candidate():
    src = (REPO / "bin" / "kuwai-ctl").read_text()
    fn = src[src.index("known_commands() {"):src.index("\n}\n", src.index("known_commands() {")) + 3]
    out = subprocess.run(["bash", "-c", fn + "known_commands", "x"], capture_output=True, text=True,
                         env={"PATH": "/usr/bin:/bin", "KUWAI": str(REPO)}).stdout.split()
    for name in ["wall", "promote", "update", "doctor", "info", "saver", "assistant"]:
        assert name in out
    assert not [n for n in out if n.startswith("-")]
