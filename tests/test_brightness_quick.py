"""A brightness key asks the running controller directly, and only one that runs this very code."""
import hashlib
import json
import os
import socket
import subprocess
import tempfile
import threading
from pathlib import Path

import pytest

REPO = Path(__file__).resolve().parents[1]
CLIENT = REPO / "lib/brightness/brightness-client.py"
DAEMON = REPO / "lib/brightness/brightness.py"


@pytest.fixture
def controller():
    with tempfile.TemporaryDirectory(prefix="kwb", dir="/tmp") as short:
        yield from serving(Path(short))


def serving(tmp_path):
    runtime = tmp_path / ("waybar-brightness-" + hashlib.sha256(b"test").hexdigest()[:12])
    runtime.mkdir(mode=0o700)
    owner = {"path": str(DAEMON), "sha": hashlib.sha256(DAEMON.read_bytes()).hexdigest()}
    (runtime / "owner").write_text(json.dumps(owner))
    server = socket.socket(socket.AF_UNIX)
    server.bind(str(runtime / "control.sock"))
    server.listen(4)
    server.settimeout(10)
    yield tmp_path, runtime, server
    server.close()


def press(tmp_path, server, reply, action="up"):
    asked = []

    def serve():
        link, _ = server.accept()
        with link:
            asked.append(json.loads(link.recv(4096)))
            if reply:
                link.sendall(json.dumps(reply).encode() + b"\n")

    thread = threading.Thread(target=serve, daemon=True)
    thread.start()
    env = {"PATH": "/usr/bin:/bin", "HOME": str(tmp_path), "XDG_RUNTIME_DIR": str(tmp_path), "HYPRLAND_INSTANCE_SIGNATURE": "test"}
    out = subprocess.run([str(REPO / "bin/kuwai-brightness"), action], env=env, capture_output=True, text=True, timeout=20)
    thread.join(10)
    return asked, out


def test_a_key_sends_one_request(controller):
    tmp_path, _, server = controller
    asked, out = press(tmp_path, server, {"ok": True})
    assert asked == [{"action": "up"}] and out.returncode == 0 and out.stderr == ""


def test_a_refused_request_is_said(controller):
    tmp_path, _, server = controller
    _, out = press(tmp_path, server, {"ok": False, "error": "No screen answers"})
    assert out.returncode == 1 and "No screen answers" in out.stderr


def test_a_controller_that_hangs_up_is_a_failure(controller):
    tmp_path, _, server = controller
    assert press(tmp_path, server, None)[1].returncode == 1


@pytest.mark.parametrize("spoil", ["owner", "mode", "action"])
def test_anything_else_is_left_to_the_full_client(controller, monkeypatch, spoil):
    import importlib.util
    tmp_path, runtime, server = controller
    if spoil == "owner":
        (runtime / "owner").write_text(json.dumps({"path": str(DAEMON), "sha": "0" * 64}))
    if spoil == "mode":
        runtime.chmod(0o755)
    monkeypatch.setenv("XDG_RUNTIME_DIR", str(tmp_path))
    monkeypatch.setenv("HYPRLAND_INSTANCE_SIGNATURE", "test")
    spec = importlib.util.spec_from_file_location("brightness_quick", CLIENT)
    client = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(client)
    assert client.quick(["status" if spoil == "action" else "up"]) is None
    server.settimeout(0.2)
    with pytest.raises(OSError):
        link, _ = server.accept()
        if not link.recv(10):
            raise ConnectionError
