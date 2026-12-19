import subprocess
from pathlib import Path

REPO = Path(__file__).resolve().parents[1]


def run(tmp_path, *args):
    env = {"PATH": "/usr/bin:/bin", "HOME": str(tmp_path), "XDG_STATE_HOME": str(tmp_path / "state"),
           "XDG_RUNTIME_DIR": str(tmp_path / "run")}
    return subprocess.run([str(REPO / "bin" / "kuwai"), *args], capture_output=True, text=True, env=env, timeout=10)


def test_the_creator_presets_save_for_the_next_login(tmp_path):
    for name in ["design", "photo", "video", "accurate"]:
        r = run(tmp_path, "display", name)
        assert r.returncode == 0, r.stderr
        assert r.stdout == f"display: {name}\n"
        assert run(tmp_path, "display").stdout == f"{name}\n"
    run(tmp_path, "display", "everyday")
    assert run(tmp_path, "display").stdout == "everyday\n"


def test_an_unknown_preset_names_them_all(tmp_path):
    r = run(tmp_path, "display", "cinema")
    assert r.returncode == 2
    assert "everyday accurate design photo video movie gaming battery" in r.stderr


def test_the_list_never_claims_a_calibration(tmp_path):
    out = run(tmp_path, "display", "list").stdout
    for name in ["design", "photo", "video"]:
        assert f"\n{name} " in out
    assert "calibrat" not in out.lower() and "709" not in out


def test_screen_icc_takes_only_its_two_words(tmp_path):
    r = run(tmp_path, "screen", "DP-1", "icc", "on")
    assert r.returncode == 2 and "always or creator" in r.stderr
    r = run(tmp_path, "screen", "DP-1", "icc", "always")
    assert r.returncode == 1 and "running session" in r.stderr


def test_report_command_forwards_an_offline_snapshot(tmp_path):
    import json
    fixture = tmp_path / "two panels.json"
    fixture.write_text(json.dumps([{
        "name": "DP-3", "width": 2560, "height": 1440, "physicalWidth": 600,
        "physicalHeight": 340, "refreshRate": 200, "scale": 1, "currentFormat": "XBGR2101010",
        "availableModes": ["2560x1440@120.00Hz", "2560x1440@200.00Hz", "1920x1080@240.00Hz"],
    }]))
    r = run(tmp_path, "display", "report", "--input", str(fixture), "--json")
    assert r.returncode == 0, r.stderr
    monitor, = json.loads(r.stdout)["monitors"]
    assert monitor["frameBudgetMs"] == 5
    assert monitor["playback"]["mixed"]["hz"] == 120
    assert monitor["highestNativeHz"] == 200
    assert not (tmp_path / "state").exists()


def test_hybrid_sync_trial_is_separate_from_saved_gpu_choice(tmp_path):
    assert run(tmp_path, "gpu", "nvidia").returncode == 0
    state = tmp_path / "state/kuwai/state"
    for choice in ("stock", "workaround"):
        assert run(tmp_path, "gpu", "sync", choice).returncode == 0
        assert state.read_text().splitlines() == ["gpu=nvidia", "gpu_sync_next=" + choice]
    assert run(tmp_path, "gpu", "sync", "bogus").returncode == 2
    assert run(tmp_path, "gpu", "sync", "cancel").returncode == 0
    assert state.read_text() == "gpu=nvidia\n"
    (state.parent / "channel").write_text("stable\n")
    assert run(tmp_path, "gpu", "sync", "stock").returncode == 1
    assert state.read_text() == "gpu=nvidia\n"
