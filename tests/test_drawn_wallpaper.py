"""Rain and Tide: `kuwai wall draw` picks them for every screen or for one, and `off` ends them."""
import json
import os
import subprocess
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[1]


@pytest.fixture
def wall(tmp_path):
    stub = tmp_path / "stub"
    stub.mkdir()
    for name, body in (("hyprctl", 'cat "$FAKE_MONITORS"'), ("awww", "exit 0"), ("qs", "echo '[]'"), ("notify-send", "exit 0")):
        (stub / name).write_text(f"#!/bin/sh\n{body}\n")
        (stub / name).chmod(0o755)
    monitors = tmp_path / "monitors.json"
    monitors.write_text('[{"name":"eDP-1"},{"name":"DP-3"}]')
    env = {"PATH": f"{stub}:{os.environ['PATH']}", "HOME": str(tmp_path / "home"), "FAKE_MONITORS": str(monitors),
           "XDG_STATE_HOME": str(tmp_path / "state"), "XDG_CACHE_HOME": str(tmp_path / "cache"), "XDG_RUNTIME_DIR": str(tmp_path / "run")}
    state = tmp_path / "state/live-wallpaper"

    def run(*args):
        return subprocess.run([str(ROOT / "bin/kuwai-wall"), *args], env=env, capture_output=True, text=True, timeout=20)
    return run, state, monitors


def chosen(state):
    return json.loads((state / "outputs.json").read_text())


def test_rain_goes_on_every_screen_and_ends_a_video(wall):
    run, state, _ = wall
    state.mkdir(parents=True)
    (state / "last").write_text("/clip.mp4")
    (state / "enabled").touch()
    assert run("draw", "rain").returncode == 0
    assert chosen(state) == {name: {"mode": "shader", "path": "rain"} for name in ("eDP-1", "DP-3")}
    assert (state / "last").read_text() == "" and not (state / "enabled").exists()
    assert run("draw", "tide", "--output", "DP-3").returncode == 0
    assert {name: c["path"] for name, c in chosen(state).items()} == {"eDP-1": "rain", "DP-3": "tide"}
    assert run("off").returncode == 0
    assert chosen(state) == {}


def test_only_the_two_drawings_and_real_screens_are_taken(wall):
    run, state, monitors = wall
    assert run("draw", "snow").returncode == 2
    assert run("draw").returncode == 2
    assert run("draw", "rain", "extra").returncode == 2
    assert run("draw", "rain", "--output", "../x").returncode == 2
    monitors.write_text("[]")
    gone = run("draw", "rain")
    assert gone.returncode == 1 and "No screen was found" in gone.stderr
    monitors.write_text('[{"name":"a b;c"}]')
    assert run("draw", "rain").returncode != 0
    assert not (state / "outputs.json").exists() or chosen(state) == {}
