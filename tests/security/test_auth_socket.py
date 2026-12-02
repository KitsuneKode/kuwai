"""Tests for kuwai-auth-ctl 0600 SO_PEERCRED control socket and pinned auth assets."""
import json
import os
import stat
import subprocess
import time
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[2]
CTL = ROOT / "bin/kuwai-auth-ctl"


def test_auth_ctl_socket_0600_peercred_status_watch_and_summon(tmp_path):
    sock_dir = tmp_path / "kuwai"
    sock = sock_dir / "auth.sock"
    env = {**os.environ, "KUWAI_AUTH_SOCK": str(sock)}
    srv = subprocess.Popen(
        [str(CTL), "serve"],
        stdin=subprocess.PIPE,
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        text=True,
        env=env,
    )
    try:
        ready = json.loads(srv.stdout.readline())
        assert ready["event"] == "ready"
        assert ready["socket"] == str(sock)
        assert stat.S_IMODE(os.lstat(sock_dir).st_mode) == 0o700
        st = os.lstat(sock)
        assert stat.S_ISSOCK(st.st_mode)
        assert stat.S_IMODE(st.st_mode) == 0o600

        srv.stdin.write(json.dumps({
            "pending": "Install updates",
            "screen": "DP-3",
            "pid": str(os.getpid()),
            "state": "open",
        }) + "\n")
        srv.stdin.flush()
        time.sleep(0.05)

        r = subprocess.run([str(CTL), "status"], capture_output=True, text=True, env=env, timeout=5)
        assert r.returncode == 0, r.stderr
        doc = json.loads(r.stdout)
        assert doc["pending"] == "Install updates"
        assert doc["screen"] == "DP-3"
        assert doc["state"] == "open"
        assert doc["peerPid"] == srv.pid

        s = subprocess.run([str(CTL), "summon", "eDP-1"], capture_output=True, text=True, env=env, timeout=5)
        assert s.returncode == 0, s.stderr
        ev = json.loads(srv.stdout.readline())
        assert ev["event"] == "summon"
        assert ev["screen"] == "eDP-1"
        assert isinstance(ev["peerPid"], int) and ev["peerPid"] > 0

        bad = subprocess.run([str(CTL), "summon", "../evil"], capture_output=True, text=True, env=env, timeout=5)
        assert bad.returncode == 2
    finally:
        srv.stdin.close()
        srv.wait(timeout=5)
    assert not sock.exists(), "socket must be unlinked on clean shutdown"


def test_auth_ctl_refuses_world_readable_socket(tmp_path):
    sock_dir = tmp_path / "kuwai"
    sock = sock_dir / "auth.sock"
    env = {**os.environ, "KUWAI_AUTH_SOCK": str(sock)}
    srv = subprocess.Popen(
        [str(CTL), "serve"],
        stdin=subprocess.PIPE,
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        text=True,
        env=env,
    )
    try:
        assert json.loads(srv.stdout.readline())["event"] == "ready"
        os.chmod(sock, 0o666)
        r = subprocess.run([str(CTL), "summon", "DP-3"], capture_output=True, text=True, env=env, timeout=5)
        assert r.returncode != 0
        assert "0600" in r.stderr
    finally:
        srv.stdin.close()
        srv.wait(timeout=5)


def test_shell_auth_has_no_auth_pending_or_summon_files():
    src = (ROOT / "shell-auth/shell.qml").read_text()
    assert "auth-pending" not in src
    assert "auth-summon" not in src
    assert 'command: [root.ctlBin, "serve"]' in src
    theme = (ROOT / "shell-auth/config/Theme.qml").read_text()
    assert "../assets/fonts/" in theme
