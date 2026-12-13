"""Unit and real-CLI contract tests for the standalone Kuwai Recorder app."""
import json
import os
import subprocess
import sys
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))

from lib.recorder.engine import (
    build_replay_argv,
    build_start_argv,
    capability_badges,
    format_bytes,
    format_elapsed,
    list_recordings,
    parse_capabilities,
    parse_status,
)


def test_build_start_and_replay_argv_matches_kuwai_rec_cli():
    argv = build_start_argv(
        "/bin/kuwai-rec",
        {
            "source": "monitor",
            "fps": 120,
            "audio": "both",
            "preset": "showcase",
            "fps_mode": "cfr",
            "container": "mkv",
            "cursor": False,
            "display": "DP-3",
        },
    )
    assert argv == [
        "/bin/kuwai-rec", "start",
        "DP-3", "both", "120", "showcase",
        "--fps-mode", "cfr",
        "--container", "mkv",
        "--cursor", "no",
    ]

    r_start = build_replay_argv(
        "/bin/kuwai-rec", "start",
        {"seconds": 90, "fps": 60, "audio": "system", "preset": "sharp", "source": "monitor", "display": "eDP-1"},
    )
    assert r_start == ["/bin/kuwai-rec", "replay", "start", "eDP-1", "system", "60", "90", "sharp"]
    assert build_replay_argv("/bin/kuwai-rec", "save", {"span": "30s"}) == ["/bin/kuwai-rec", "replay", "save", "30s"]
    assert build_replay_argv("/bin/kuwai-rec", "save", {"span": ""}) == ["/bin/kuwai-rec", "replay", "save"]
    assert build_replay_argv("/bin/kuwai-rec", "stop") == ["/bin/kuwai-rec", "replay", "stop"]


def test_real_kuwai_rec_contract_and_status_parsing(tmp_path):
    fake = tmp_path / "gpu-screen-recorder"
    fake.write_text("#!/bin/sh\nexit 0\n")
    fake.chmod(0o755)
    env = dict(HOME=str(tmp_path), PATH=f"{tmp_path}:/usr/bin", XDG_RUNTIME_DIR=str(tmp_path / "rt"), XDG_STATE_HOME=str(tmp_path / "st"))
    (tmp_path / "rt").mkdir()
    caps_proc = subprocess.run([str(ROOT / "bin/kuwai-rec"), "capabilities"], env=env, capture_output=True, text=True, timeout=10)
    assert caps_proc.returncode == 0, caps_proc.stderr
    caps = parse_capabilities(caps_proc.stdout)
    assert caps["backend"] in ("gpu-screen-recorder", "wf-recorder", "none")
    assert caps["av1"] is True and caps["hevc"] is True and caps["hdr"] is True
    assert "AV1" in capability_badges(caps)

    st_proc = subprocess.run([str(ROOT / "bin/kuwai-rec"), "status", "--json"], env=env, capture_output=True, text=True, timeout=10)
    rp_proc = subprocess.run([str(ROOT / "bin/kuwai-rec"), "replay", "status", "--json"], env=env, capture_output=True, text=True, timeout=10)
    assert st_proc.returncode == 0 and rp_proc.returncode == 0
    idle_st = parse_status(st_proc.stdout, rp_proc.stdout)
    assert idle_st["recording"] is False and idle_st["replay"] is False

    live_st = parse_status(
        json.dumps({"state": "recording", "pid": 42, "since": 1000, "path": "/tmp/a.mp4", "target": "DP-3", "preset": "sharp", "fps": 60, "paused": True}),
        json.dumps({"state": "replay", "pid": 43, "since": 900, "path": "/tmp/r", "target": "DP-3"}),
        now_ts=1125,
    )
    assert live_st["recording"] is True and live_st["paused"] is True and live_st["elapsed"] == 125
    assert live_st["replay"] is True and live_st["file"] == "/tmp/a.mp4"
    assert format_elapsed(125) == "02:05"
    assert format_elapsed(3665) == "1:01:05"
    assert format_bytes(1536 * 1024) == "1.5 MB"

    old = tmp_path / "rec-old.mp4"
    new = tmp_path / "rec-new.mkv"
    ign = tmp_path / "notes.txt"
    old.write_bytes(b"a" * 2048)
    new.write_bytes(b"b" * 4096)
    ign.write_text("ignore")
    now = time.time()
    os.utime(old, (now - 100, now - 100))
    os.utime(new, (now, now))
    items = list_recordings(tmp_path)
    assert [i["name"] for i in items] == ["rec-new.mkv", "rec-old.mp4"]


def test_pause_freezes_elapsed_and_resume_excludes_pauses():
    data = dict(state="recording", since=1000, paused=True, pausedSince=1020.5, pausedTotalMs=2500, canPause=True)
    paused = parse_status(json.dumps(data), now_ts=1100)
    assert paused["elapsed"] == 18 and paused["can_pause"]
    data.update(paused=False, pausedSince=0, pausedTotalMs=82000)
    assert parse_status(json.dumps(data), now_ts=1101)["elapsed"] == 19


def test_kuwai_recorder_cli_check_passes():
    res = subprocess.run([str(ROOT / "bin/kuwai-recorder"), "--check"], capture_output=True, text=True, timeout=10)
    assert res.returncode == 0, res.stderr
    doc = json.loads(res.stdout)
    assert doc["ok"] is True
    assert doc["app_class"] == "KuwaiRecorderApp"
    assert set(doc["presets"]) == {"share", "sharp", "showcase", "hdr"}
