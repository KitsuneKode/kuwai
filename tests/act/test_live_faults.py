import json
import stat
import time

import pytest

from common import ROOT
import kuwai_act_live as live


def backend(tmp_path):
    return live.LiveBackend({"HOME": str(tmp_path), "PATH": str(tmp_path),
                             "XDG_RUNTIME_DIR": str(tmp_path), "XDG_DATA_DIRS": str(tmp_path / "apps")}, root=ROOT)


def stub(path, body):
    path.write_text("#!/usr/bin/python3\n" + body)
    path.chmod(0o700)


@pytest.mark.parametrize("tool", ["wpctl", "qs"])
@pytest.mark.parametrize("body", [
    "print('Volume: 0.25'); print('x' * (5 * 1024 * 1024))",
    "import os; os.write(1, bytes([255]))",
    "import time; time.sleep(15)",
])
def test_bad_helper_returns_no_partial_reply_and_recovers(tmp_path, monkeypatch, tool, body):
    b = backend(tmp_path)
    monkeypatch.setattr(live, "TOOL_TIMEOUT_S", 0.7)
    monkeypatch.setattr(live, "IPC_TIMEOUT_S", 0.7)
    stub(tmp_path / tool, body)
    start = time.monotonic()
    if tool == "qs":
        assert b.ipc("island", "state") == (False, "")
    else:
        assert b.volume() is None
    assert time.monotonic() - start < 5
    stub(tmp_path / tool, "print('Volume: 0.25')")
    if tool == "qs":
        assert b.ipc("island", "state") == (True, "Volume: 0.25\n")
    else:
        assert b.volume() == {"level": 25, "muted": False}


def test_absent_and_malformed_audio_service(tmp_path):
    b = backend(tmp_path)
    assert b.volume() is None
    stub(tmp_path / "wpctl", "print('Volume: ...')")
    assert b.volume() is None
    stub(tmp_path / "wpctl", "print('Volume: 1.15 [MUTED]')")
    assert b.volume() == {"level": 115, "muted": True}


def test_app_cache_publishes_privately_without_touching_other_files(tmp_path):
    b = backend(tmp_path)
    other = tmp_path / "other"
    other.write_text("unchanged")
    cache = tmp_path / "apps.json"
    cache.with_suffix(".json.new").symlink_to(other)
    live.cached_apps(b.env, cache)
    assert other.read_text() == "unchanged"
    assert stat.S_IMODE(cache.stat().st_mode) == 0o600
    assert not cache.is_symlink() and json.loads(cache.read_text())["apps"] == []


def test_bad_cached_app_list_rebuilds(tmp_path):
    b = backend(tmp_path)
    cache = tmp_path / "apps.json"
    cache.write_text('{"v":1,"marks":{},"apps":"broken"}')
    assert live.cached_apps(b.env, cache) == []
