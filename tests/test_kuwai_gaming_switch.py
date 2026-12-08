"""Gaming mode's background-service pause can be seen and switched off; shell keys are listed without values."""
import json
import subprocess
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[1]


@pytest.fixture
def gaming(tmp_path):
    tools = tmp_path / "tools"
    tools.mkdir()
    log = tmp_path / "calls.log"
    (tools / "systemctl").write_text(f'#!/bin/sh\necho "systemctl $*" >> "{log}"\ncase "$*" in *is-active*) exit 0 ;; esac\n')
    (tools / "powerprofilesctl").write_text(f'#!/bin/sh\necho "powerprofilesctl $*" >> "{log}"\n[ "$1" = get ] && echo balanced\nexit 0\n')
    for t in tools.iterdir():
        t.chmod(0o755)
    env = {"HOME": str(tmp_path), "PATH": f"{tools}:/usr/bin:/bin", "XDG_STATE_HOME": str(tmp_path / "state"), "LANG": "C.UTF-8"}

    def run(*args):
        r = subprocess.run([str(ROOT / "bin/kuwai-gaming-services"), *args], env=env, capture_output=True, text=True, timeout=10)
        assert r.returncode == 0, r.stderr
        return r.stdout

    def calls():
        return log.read_text().splitlines() if log.exists() else []

    return run, calls


def test_status_on_a_fresh_machine(gaming):
    run, _ = gaming
    assert json.loads(run("status")) == {"enabled": True, "voxtypePaused": False, "powerBefore": ""}


def test_enter_pauses_and_status_says_so(gaming):
    run, calls = gaming
    run("enter")
    assert "systemctl --user stop voxtype.service" in calls()
    assert "powerprofilesctl set performance" in calls()
    assert json.loads(run("status")) == {"enabled": True, "voxtypePaused": True, "powerBefore": "balanced"}


def test_disable_restores_and_keeps_enter_from_pausing(gaming):
    run, calls = gaming
    run("enter")
    assert json.loads(run("disable")) == {"enabled": False, "voxtypePaused": False, "powerBefore": ""}
    assert "systemctl --user start voxtype.service" in calls()
    assert "powerprofilesctl set balanced" in calls()
    before = len(calls())
    run("enter")
    assert len(calls()) == before
    assert json.loads(run("enable"))["enabled"] is True
    run("enter")
    assert "powerprofilesctl set performance" in calls()[before:]


def test_secrets_scan_json_names_files_and_lines_never_values(tmp_path):
    value = "sk-live-" + "q" * 40
    (tmp_path / ".zshrc").write_text(f'export OPENAI_API_KEY="{value}"\n# GH_TOKEN=ghp_old\ncurl -H X FOO_TOKEN={value} x\n')
    env = {"HOME": str(tmp_path), "PATH": "/usr/bin:/bin", "LANG": "C.UTF-8"}
    r = subprocess.run([str(ROOT / "bin/kuwai-secrets"), "scan", "--json"], env=env, capture_output=True, text=True, timeout=10)
    assert r.returncode == 0, r.stderr
    assert value not in r.stdout and "ghp_old" not in r.stdout
    rows = json.loads(r.stdout)
    assert [(x["name"], x["line"], x["kind"], x["movable"]) for x in rows] == [
        ("OPENAI_API_KEY", 1, "line", True), ("GH_TOKEN", 2, "commented", False), ("FOO_TOKEN", 3, "inline", False)]
    assert all(x["file"] == str(tmp_path / ".zshrc") for x in rows)
