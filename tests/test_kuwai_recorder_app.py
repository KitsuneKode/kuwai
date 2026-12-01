"""Unit tests for the standalone Kuwai Recorder app engine and launcher."""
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


def test_build_start_and_replay_argv_for_all_options():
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
        "--source", "monitor",
        "--fps", "120",
        "--audio", "both",
        "--preset", "showcase",
        "--fps-mode", "cfr",
        "--container", "mkv",
        "--no-cursor",
        "--display", "DP-3",
    ]

    r_start = build_replay_argv(
        "/bin/kuwai-rec", "start",
        {"seconds": 90, "fps": 60, "audio": "system", "preset": "sharp", "source": "monitor", "display": "eDP-1"},
    )
    assert "--seconds" in r_start and "90" in r_start and "--display" in r_start and "eDP-1" in r_start
    assert build_replay_argv("/bin/kuwai-rec", "save", {"last": 30}) == ["/bin/kuwai-rec", "replay", "save", "--last", "30"]
    assert build_replay_argv("/bin/kuwai-rec", "save", {"last": 0}) == ["/bin/kuwai-rec", "replay", "save"]
    assert build_replay_argv("/bin/kuwai-rec", "stop") == ["/bin/kuwai-rec", "replay", "stop"]


def test_status_capabilities_formatting_and_library_scan(tmp_path):
    st = parse_status(json.dumps({"recording": True, "paused": False, "replay": True, "elapsed": 125, "replay_seconds": 60, "preset": "sharp", "fps": 60}))
    assert st["recording"] is True and st["elapsed"] == 125 and st["replay"] is True
    assert format_elapsed(125) == "02:05"
    assert format_elapsed(3665) == "1:01:05"
    assert format_bytes(1536 * 1024) == "1.5 MB"

    caps = parse_capabilities(json.dumps({"has_gsr": True, "av1": True, "hevc": True, "color_10bit": True, "hdr": True, "monitors": ["eDP-1", "DP-3"]}))
    assert capability_badges(caps) == ["AV1", "HEVC", "10-bit", "HDR"]
    assert caps["monitors"] == ["eDP-1", "DP-3"]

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
    assert items[0]["ext"] == "MKV" and items[0]["size_bytes"] == 4096


def test_kuwai_recorder_cli_check_passes():
    res = subprocess.run([str(ROOT / "bin/kuwai-recorder"), "--check"], capture_output=True, text=True, timeout=10)
    assert res.returncode == 0, res.stderr
    doc = json.loads(res.stdout)
    assert doc["ok"] is True
    assert doc["app_class"] == "KuwaiRecorderApp"
    assert set(doc["presets"]) == {"share", "sharp", "showcase", "hdr"}
