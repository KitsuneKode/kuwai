import json
from pathlib import Path
import runpy
import subprocess

import pytest

ROOT = Path(__file__).resolve().parents[1]


@pytest.fixture
def dev():
    return runpy.run_path(str(ROOT / "bin/kuwai-dev"))


def test_worktree_index_and_launch_arguments(tmp_path, dev):
    d = tmp_path / "repo with $shell text"
    d.mkdir()
    env = {"HOME": str(tmp_path), "PATH": "/usr/bin:/bin", "GIT_CONFIG_NOSYSTEM": "1"}
    subprocess.run(["git", "init", "-q", "-b", "main", d], env=env, check=True)
    data = subprocess.run([ROOT / "bin/kuwai", "dev", "list", "--json"], cwd=d,
                          env=env, check=True, capture_output=True)
    assert json.loads(data.stdout)[0]["path"] == str(d)
    sample = (b"worktree /fake/bare\0bare\0\0worktree " + bytes(d)
              + b"\0HEAD 1234567890abcdef\0branch refs/heads/team/api\0locked reason\0\0"
                b"worktree /missing/source\0HEAD abcdef123456\0detached\0prunable stale\0\0")
    g = dev["worktrees"].__globals__
    g["read"] = lambda *args: sample
    rows = dev["worktrees"](".")
    assert len(rows) == 2
    assert dev["select"](rows, "team/api", ".") == rows[0]
    with pytest.raises(ValueError, match="no longer"):
        dev["select"](rows, "abcdef1234", ".")
    with pytest.raises(ValueError, match="unique"):
        dev["select"]([rows[0], dict(rows[0], path="/elsewhere/" + d.name)], d.name, ".")


def test_existing_terminal_can_only_focus_a_matching_valid_address(dev, tmp_path, monkeypatch):
    g = dev["terminal"].__globals__
    path = str(tmp_path / "work $()")
    window = {"initialClass": dev["app_id"](path), "address": "0xbeef", "mapped": True}
    g["hypr"] = lambda *args: [window]
    label, cmd = dev["terminal"](path)
    assert label == "Focus terminal"
    assert cmd == ["hyprctl", "dispatch", "hl.dsp.focus({window = 'address:0xbeef'})"]
    window["address"] = "0xbeef');bad()"
    with pytest.raises(ValueError):
        dev["terminal"](path)
    g["hypr"] = lambda *args: None
    with pytest.raises(ValueError):
        dev["terminal"](path)
    window["address"] = "0xbeef"
    g["hypr"] = lambda *args: [window]
    monkeypatch.setenv("KUWAI_TERMINAL", "kitty")
    monkeypatch.setattr(g["shutil"], "which", lambda p: p)
    _, cmd = dev["terminal"](path + "-other")
    assert cmd[-2:] == ["--directory", path + "-other"]
    assert cmd[-3] != window["initialClass"]


def test_keyboard_picker_uses_original_path_and_cancels_safely(dev, monkeypatch):
    g = dev["pick"].__globals__
    rows = [{"path": "/work/folder\nsecond", "available": True, "branch": "dev", "head": "01234"}]
    monkeypatch.setenv("FZF_DEFAULT_OPTS", "--preview=unwanted")
    monkeypatch.setattr(g["shutil"], "which", lambda p: p)

    def fake(cmd, **kw):
        assert "FZF_DEFAULT_OPTS" not in kw["env"]
        assert kw["input"].splitlines() == ["0\tdev  /work/folder?second"]
        return subprocess.CompletedProcess(cmd, 0, kw["input"])
    monkeypatch.setattr(subprocess, "run", fake)
    assert dev["pick"](rows) == rows[0]
    monkeypatch.setattr(subprocess, "run", lambda *a, **k: subprocess.CompletedProcess([], 130, ""))
    assert dev["pick"](rows) is None


def test_scrolling_presets_are_local_only(dev):
    g = dev["fit"].__globals__
    ws = {"id": 8, "tiledLayout": "scrolling"}
    win = {"mapped": True, "workspace": {"id": 8}}
    g["hypr"] = lambda which, _: ws if which == "activeworkspace" else win
    assert dev["fit"]("wide")[-1] == 'dispatch hl.dsp.layout("colresize 0.666667") ; dispatch hl.dsp.layout("fit_into_view")'
    for mode in ("all", "visible", "grow", "focus"):
        assert "fit " in dev["fit"](mode)[-1]
    for flag in ("fullscreen", "floating"):
        win[flag] = True
        with pytest.raises(ValueError):
            dev["fit"]("half")
        win.pop(flag)
    ws["id"] = 9
    with pytest.raises(ValueError):
        dev["fit"]("half")
    ws["tiledLayout"] = "dwindle"
    with pytest.raises(ValueError):
        dev["fit"]("all")


def test_status_separates_cpu_stalls_memory_and_stops(dev):
    g = dev["status"].__globals__
    samples = iter([(100, 40), (180, 60)])
    g["cpu_sample"] = lambda: next(samples)
    def read(*cmd):
        if cmd[0] == "systemctl":
            return b"LoadState=loaded\nMemoryCurrent=100\nMemorySwapCurrent=200\nTasksCurrent=15\n"
        if cmd[0] == "journalctl":
            return b"Marked /app/t3code-codex-demo.scope for killing due to memory pressure\n"
        return b'{"id":4,"tiledLayout":"scrolling","lastwindowtitle":"private"}'
    g["read"] = read
    report = dev["status"]()
    assert report["cpuPercent"] == 75
    assert report["agents"] == {"memoryBytes":100, "swapBytes":200, "tasks":15, "pressureStopsRecorded":1}
    assert "private" not in json.dumps(report)
    assert dev["clean"]("repo\x1bname") == "repo?name"


def test_launcher_finds_project_groups_and_live_folders_without_following_links(tmp_path, dev):
    root = tmp_path / "Projects"
    inside = root / "tools" / "App with spaces"
    outside = tmp_path / "Other"
    env = {"HOME": str(tmp_path), "PATH": "/usr/bin:/bin", "GIT_CONFIG_NOSYSTEM": "1"}
    for folder in (inside, outside, tmp_path / "Skip"):
        folder.mkdir(parents=True)
        subprocess.run(["git", "init", "-q", "-b", "main", folder], env=env, check=True)
    (root / "alias").symlink_to(tmp_path / "Skip")
    result = subprocess.run([ROOT / "bin/kuwai-dev", "launcher"], env=env, text=True,
                            input=json.dumps([str(outside / "lib"), str(inside), str(inside), None]),
                            capture_output=True, check=True)
    rows = json.loads(result.stdout)
    assert sorted(r["project"] for r in rows) == ["App with spaces", "Other"]
    assert all(r["branch"] == "main" and r["appId"] == dev["app_id"](r["path"]) for r in rows)
