import io
import json
from pathlib import Path
import subprocess
import sys
import time

import pytest

from lib.kuwai_shazam import change


def test_prune_is_reversible_and_repeat_matches_remain_one_song(tmp_path, monkeypatch):
    history = tmp_path / "history.jsonl"
    rows = [
        {"track": {"key": "song"}, "timestamp": 17, "id": "latest"},
        {"track": {"key": "song", "apple_id": "42"}, "timestamp": 2, "count": 3},
        {"track": {"title": "A"}, "timestamp": 1},
        {"track": {"title": "B"}, "timestamp": 3},
    ]
    original = "\n".join(map(json.dumps, rows)).encode()
    history.write_bytes(original)
    assert change(history, "prune", "") == 0
    assert next(tmp_path.glob("*.bak")).read_bytes() == original
    saved = history.read_bytes()
    assert change(history, "prune", "") == 0 and saved == history.read_bytes()
    songs = [json.loads(line) for line in saved.splitlines()]
    assert len(songs) == 3 and songs[-1]["count"] == 4
    assert songs[-1]["id"] == "latest" and songs[-1]["track"]["apple_id"] == "42"
    for when, expected in [(20, 2), (1000, 0)]:
        monkeypatch.setattr(sys, "stdin", io.StringIO(json.dumps(dict(rows[0], timestamp=when, id="repeat"))))
        assert change(history, "save", "600") == expected
    assert json.loads(history.read_bytes().splitlines()[-1])["count"] == 5
    assert change(history, "delete", "repeat") == 0
    assert len(history.read_bytes().splitlines()) == 2


def test_malformed_file_is_not_overwritten(tmp_path):
    path = tmp_path / "history.jsonl"
    path.write_bytes(b'{"track":')
    with pytest.raises(json.JSONDecodeError):
        change(path, "prune", "")
    assert path.read_bytes() == b'{"track":'


@pytest.mark.parametrize("mode", ["match", "timeout", "stop"])
def test_recognizer_cleanup(tmp_path, mode):
    for name, command in {
        "pactl": """[ "$1" = get-default-sink ] && echo dummy""",
        "songrec": """[ "$2" = -d ] && [ "$3" = dummy.monitor ] || exit 3
case "$MODE" in
match) echo '{"track":{"key":"611","title":"Sample","subtitle":"Artist"}}';;
timeout) exit 124;;
stop) touch "$HOME/ready"; sleep 8;;
esac""",
        "notify-send": "exit 0",
        "pkill": "exit 0",
    }.items():
        tool = tmp_path / name
        tool.write_text("#!/bin/sh\n" + command + "\n")
        tool.chmod(0o700)
    env = dict(HOME=str(tmp_path), PATH=f"{tmp_path}:/usr/bin", MODE=mode, TMPDIR=str(tmp_path),
               XDG_RUNTIME_DIR=str(tmp_path), XDG_DATA_HOME=str(tmp_path))
    cmd = Path(__file__).resolve().parents[1] / "bin/kuwai-shazam"
    proc = subprocess.Popen([cmd, "recognize"], env=env, start_new_session=True, stdout=subprocess.PIPE,
                            stderr=subprocess.PIPE, text=True)
    if mode == "stop":
        for _ in range(100):
            if (tmp_path / "ready").exists():
                break
            time.sleep(0.02)
        assert (tmp_path / "ready").exists()
        subprocess.run([cmd, "stop"], env=env, check=True, timeout=5)
    out, err = proc.communicate(timeout=4)
    assert not (tmp_path / "shazam-now/recognize.pid").exists(), err
    assert not list(tmp_path.glob("tmp.*"))
    if mode == "match":
        assert proc.returncode == 0 and "Found:" in out, err
        assert json.loads((tmp_path / "shazam-now/history.jsonl").read_text())["track"]["key"] == "611"
    if mode == "timeout":
        assert proc.returncode == 1 and "No song recognised" in out


def test_recognizer_does_not_retry_plain_on_ordinary_failure(tmp_path):
    for name, command in {
        "pactl": """[ "$1" = get-default-sink ] && echo dummy""",
        "songrec": """echo call >> "$HOME/calls"
echo "audio device unavailable" >&2
exit 1""",
        "notify-send": "exit 0",
        "pkill": "exit 0",
    }.items():
        tool = tmp_path / name
        tool.write_text("#!/bin/sh\n" + command + "\n")
        tool.chmod(0o700)
    env = dict(HOME=str(tmp_path), PATH=f"{tmp_path}:/usr/bin", TMPDIR=str(tmp_path),
               XDG_RUNTIME_DIR=str(tmp_path), XDG_DATA_HOME=str(tmp_path))
    cmd = Path(__file__).resolve().parents[1] / "bin/kuwai-shazam"
    proc = subprocess.run([cmd, "recognize"], env=env, capture_output=True, text=True, timeout=5)
    assert proc.returncode == 1
    assert (tmp_path / "calls").read_text().splitlines() == ["call"]
