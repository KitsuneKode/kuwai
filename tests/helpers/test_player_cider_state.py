import json
import os
import subprocess
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
PLAYER = ROOT / "bin" / "kuwai-player"


def fake_bin(tmp_path, curl_body, curl_status=0):
    b = tmp_path / "bin"
    b.mkdir()
    (b / "secret-tool").write_text("#!/bin/sh\nexit 1\n")
    (b / "curl").write_text("#!/bin/sh\ncat \"$FAKE_BODY\"\nexit \"$FAKE_STATUS\"\n")
    for f in b.iterdir():
        f.chmod(0o755)
    body = tmp_path / "body.json"
    body.write_text(curl_body)
    env = {"PATH": f"{b}:/usr/bin:/bin", "HOME": str(tmp_path), "FAKE_BODY": str(body), "FAKE_STATUS": str(curl_status)}
    return env


def run(env):
    return subprocess.run([str(PLAYER), "cider", "state"], env=env, capture_output=True, text=True, timeout=10)


def test_state_reads_love_and_library(tmp_path):
    info = {"name": "A Song", "artistName": "Someone", "inFavorites": True, "inLibrary": False, "playParams": {"id": "1"}}
    r = run(fake_bin(tmp_path, json.dumps({"status": "ok", "info": info})))
    assert r.returncode == 0, r.stderr
    assert json.loads(r.stdout) == {"title": "A Song", "artist": "Someone", "loved": True, "library": False}


def test_state_missing_fields_are_false(tmp_path):
    r = run(fake_bin(tmp_path, json.dumps({"info": {"name": "Other"}})))
    assert r.returncode == 0, r.stderr
    assert json.loads(r.stdout) == {"title": "Other", "artist": "", "loved": False, "library": False}


def test_state_when_cider_is_away(tmp_path):
    r = run(fake_bin(tmp_path, "", curl_status=7))
    assert r.returncode == 2
    assert r.stdout == ""
    assert "isn't answering" in r.stderr


def test_state_unreadable_answer(tmp_path):
    r = run(fake_bin(tmp_path, "<html>"))
    assert r.returncode == 1
    assert r.stdout == ""
