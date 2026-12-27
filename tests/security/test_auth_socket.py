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


def _clean_env(sock):
    return {
        "PATH": os.environ.get("PATH", "/usr/bin:/bin"),
        "HOME": str(sock.parent),
        "KUWAI_AUTH_SOCK": str(sock),
    }


def test_auth_ctl_socket_0600_peercred_status_watch_and_summon(tmp_path):
    sock_dir = tmp_path / "kuwai"
    sock = sock_dir / "auth.sock"
    env = _clean_env(sock)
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


def test_auth_ctl_second_server_does_not_steal_or_unlink_live_socket(tmp_path):
    sock = tmp_path / "kuwai" / "auth.sock"
    env = _clean_env(sock)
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
        second = subprocess.run(
            [str(CTL), "serve"],
            input="",
            capture_output=True,
            text=True,
            env=env,
            timeout=5,
        )
        assert second.returncode == 3
        r = subprocess.run([str(CTL), "status"], capture_output=True, text=True, env=env, timeout=5)
        assert r.returncode == 0, r.stderr
    finally:
        srv.stdin.close()
        srv.wait(timeout=5)


def test_auth_ctl_watch_rejects_forged_pid_and_accepts_parent_pid(tmp_path):
    sock = tmp_path / "kuwai" / "auth.sock"
    env = _clean_env(sock)
    srv = subprocess.Popen(
        [str(CTL), "serve"],
        stdin=subprocess.PIPE,
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        text=True,
        env=env,
    )
    watcher = None
    try:
        assert json.loads(srv.stdout.readline())["event"] == "ready"
        watcher = subprocess.Popen(
            [str(CTL), "watch"],
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            text=True,
            env=env,
        )
        first = json.loads(watcher.stdout.readline())
        assert first["pid"] == str(os.getpid())
        srv.stdin.write(json.dumps({
            "pending": "Install updates",
            "screen": "DP-3",
            "pid": "1",
            "state": "open",
        }) + "\n")
        srv.stdin.flush()
        forged = json.loads(watcher.stdout.readline())
        assert forged["pending"] == ""
    finally:
        if watcher is not None:
            watcher.terminate()
            watcher.wait(timeout=5)
        srv.stdin.close()
        srv.wait(timeout=5)


def test_auth_ctl_refuses_world_readable_socket(tmp_path):
    sock_dir = tmp_path / "kuwai"
    sock = sock_dir / "auth.sock"
    env = _clean_env(sock)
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
    assert 'command: ["setpriv", "--pdeathsig", "TERM", "--", root.ctlBin, "serve"]' in src
    theme = (ROOT / "shell-auth/config/Theme.qml").read_text()
    assert "../assets/fonts/" in theme


def test_watcher_before_server_and_idle_termination(tmp_path):
    import select

    sock = tmp_path / "kuwai/auth.sock"
    env = _clean_env(sock)
    watcher = subprocess.Popen([CTL, "watch"], env=env, stdout=subprocess.PIPE)
    srv = None
    try:
        assert select.select([watcher.stdout], [], [], 3)[0]
        assert json.loads(watcher.stdout.readline())["pid"] == ""
        srv = subprocess.Popen([CTL, "serve"], env=env, stdin=subprocess.PIPE, stdout=subprocess.PIPE)
        assert select.select([watcher.stdout], [], [], 3)[0]
        assert json.loads(watcher.stdout.readline())["pid"] == str(os.getpid())
        srv.terminate()
        assert srv.wait(timeout=2) == 0
        assert not sock.exists()
    finally:
        for proc in (watcher, srv):
            if proc and proc.poll() is None:
                proc.kill()
                proc.wait(timeout=3)


def test_the_shells_watcher_leaves_when_no_prompt_is_up_and_keeps_one_that_is(tmp_path):
    import select

    sock = tmp_path / "kuwai/auth.sock"
    env = _clean_env(sock)
    watcher = subprocess.Popen([CTL, "watch", "--while-asked"], env=env, stdout=subprocess.PIPE)
    srv = None
    try:
        assert json.loads(watcher.stdout.readline())["pid"] == ""
        srv = subprocess.Popen([CTL, "serve"], env=env, stdin=subprocess.PIPE, stdout=subprocess.PIPE)
        assert select.select([watcher.stdout], [], [], 3)[0]
        assert json.loads(watcher.stdout.readline())["pid"] == str(os.getpid())
        time.sleep(5.5)
        assert watcher.poll() is None, "it stays as long as the prompt does"
        srv.terminate()
        srv.wait(timeout=2)
        assert json.loads(watcher.stdout.readline())["pid"] == ""
        assert watcher.poll() is None, "a prompt that comes straight back is still followed"
        assert watcher.wait(timeout=8) == 0
    finally:
        for proc in (watcher, srv):
            if proc and proc.poll() is None:
                proc.kill()
                proc.wait(timeout=3)


def test_the_status_helper_runs_only_while_something_asks():
    prompt = (ROOT / "shell-auth/shell.qml").read_text()
    helper = prompt[prompt.index("id: authCtl\n"):]
    assert "running:" not in helper[:helper.index("stdout:")]
    assert "onUiWarmChanged: authCtl.running = uiWarm" in prompt
    island = (ROOT / "shell/services/Island.qml").read_text()
    assert '"/kuwai-auth-ctl", "watch", "--while-asked"]' in island
    assert 'event.name === "openlayer" && event.data === "kuwai-auth") root.watchAuth()' in island


def test_a_used_prompt_starts_afresh_only_behind_the_lock_with_nothing_asking():
    prompt = (ROOT / "shell-auth/shell.qml").read_text()
    assert "running: root.used && root.sessionLocked && !root.flow && !root.uiWarm\n        onTriggered: Qt.exit(9)" in prompt
    assert prompt.count("Qt.exit(9)") == 1


def test_output_power_observes_modes_and_releases_both_handles_without_setting_power(capsys):
    import io
    import runpy
    import struct

    watch = runpy.run_path(str(ROOT / "shell-auth/output-power.py"))["watch"]

    def uint(*values):
        return struct.pack("=" + "I" * len(values), *values)

    def event(obj, opcode, payload):
        return uint(obj, (8 + len(payload)) << 16 | opcode) + payload

    def string(value):
        raw = value.encode() + b"\0"
        return uint(len(raw)) + raw.ljust((len(raw) + 3) & ~3, b"\0")

    def announce(key, interface, version):
        return event(2, 0, uint(key) + string(interface) + uint(version))

    incoming = b"".join([
        announce(42, "wl_output", 4), announce(43, "zwlr_output_power_manager_v1", 1),
        event(5, 0, uint(1)), event(4, 4, string("R")),
        announce(44, "wl_output", 4), event(6, 4, string("L")), event(7, 0, uint(0)),
        event(5, 0, uint(0)), event(7, 0, uint(1)), event(2, 1, uint(42)),
    ])
    sent = []

    class Socket:
        def makefile(self, mode):
            return io.BytesIO(incoming)

        def sendall(self, message):
            sent.append(message)

    watch(Socket())
    assert [json.loads(line) for line in capsys.readouterr().out.splitlines()] == [
        ["R", True], ["L", False], ["R", False], ["L", True],
    ]
    assert [m for m in sent if m[:4] in (uint(5), uint(7))] == [event(5, 1, b"")]
    assert sent[-1] == event(4, 0, b"")
