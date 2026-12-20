import json
import os
import secrets
import socket
import struct
import subprocess
import sys
import tempfile
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[1]
VAULT = ROOT / "bin/kuwai-vault"
ID = "d6aa695b-553e-4e9c-baef-31bd8c149433"
NAME = "猫\t<&>\n'$(false)"


@pytest.fixture
def env(tmp_path):
    fake = tmp_path / "rbw"
    fake.write_text("""#!/usr/bin/env python3
import json, os, sys
args = sys.argv[1:]
assert "UNRELATED_TOKEN" not in os.environ
with open("fixtures") as source:
    settings = json.load(source)
with open("calls", "a") as out:
    print(json.dumps(args), file=out)
print("private diagnostic", file=sys.stderr)
if args == ["config", "show"]:
    print(json.dumps({"email": settings.get("EMAIL", "a@example.org")}))
elif args == ["unlocked"]:
    sys.exit(int(settings.get("LOCKED", 0)))
elif args == ["unlock"]:
    print("private response")
elif args == ["list", "--raw"]:
    print(settings["ROWS"])
else:
    if settings.get("SHARE"):
        with open(".local/state/kuwai/state", "w") as out:
            print("sharing=1", file=out)
    print(settings.get("VALUE", ""))
    sys.exit(int(settings.get("FAIL", 0)))
""")
    fake.chmod(0o755)
    state = tmp_path / ".local/state/kuwai/state"
    state.parent.mkdir(parents=True)
    state.write_text("sharing=0\n")
    row = dict(type="Login", id=ID, name=NAME, user="alice", folder="Work", uris=["private"])
    row.update(password=secrets.token_hex(), totp=secrets.token_hex())
    return {"HOME": str(tmp_path), "PATH": f"{tmp_path}:/usr/bin", "XDG_RUNTIME_DIR": str(tmp_path),
            "UNRELATED_TOKEN": "private", "ROWS": json.dumps([row, dict(row, type="Note"), dict(row, id="--help"),
                                                               dict(row, folder="kuwai-env"), dict(row, user=["private"])])}


def prepare(env):
    (Path(env["HOME"]) / "fixtures").write_text(json.dumps(env))


def run(env, *args, code=0):
    prepare(env)
    p = subprocess.run([sys.executable, VAULT, *args], env=env, cwd=env["HOME"],
                       capture_output=True, timeout=5)
    assert p.returncode == code and not p.stderr
    assert b"private" not in p.stdout
    return json.loads(p.stdout) if p.stdout else None


def calls(env):
    return [json.loads(line) for line in (Path(env["HOME"]) / "calls").read_text().splitlines()]


def test_list_only_login_metadata(env):
    assert run(env, "status", "--json") == {"status": "ready"}
    assert run(env, "list", "--json") == {
        "status": "ready", "entries": [dict(id=ID, name=NAME, user="alice", folder="Work")]}
    assert calls(env) == [["config", "show"], ["unlocked"]] * 2 + [["list", "--raw"]]
    assert run(dict(env, ROWS="private"), "list", "--json") == {"status": "error"}


def test_missing_setup_locked_and_explicit_unlock(env):
    assert run(dict(env, PATH=""), "list", "--json") == {"status": "missing"}
    assert run(dict(env, EMAIL=""), "list", "--json") == {"status": "setup"}
    env["LOCKED"] = "1"
    assert run(env, "list", "--json") == {"status": "locked"}
    assert run(env, "copy", ID, "password", code=1) is None
    assert run(env, "unlock") is None
    assert calls(env) == [["config", "show"]] + [["config", "show"], ["unlocked"]] * 2 + [["unlock"]]


def test_rejects_options_bad_fields_and_failed_reads(env):
    for args in [("--help", "password"), (ID, "notes")]:
        assert run(env, "copy", *args, code=2) is None
    assert not (Path(env["HOME"]) / "calls").exists()
    with tempfile.TemporaryDirectory(dir="/tmp") as runtime, socket.socket(socket.AF_UNIX) as server:
        server.bind(runtime + "/wayland-test")
        server.listen()
        env.update(XDG_RUNTIME_DIR=runtime, WAYLAND_DISPLAY="wayland-test")
        assert run(dict(env, VALUE="private", FAIL="1"), "copy", ID, "totp", code=1) is None
        assert run(env, "copy", ID, "username", code=1) is None
        server.setblocking(False)
        with pytest.raises(BlockingIOError):
            server.accept()


def test_locked_session_never_reads_or_unlocks_the_vault(env):
    marker = Path(env["XDG_RUNTIME_DIR"]) / "kuwai/locked-session"
    marker.parent.mkdir()
    marker.touch()
    assert run(env, "list", "--json") == {"status": "hidden"}
    assert run(env, "copy", ID, "password", code=1) is None
    assert run(env, "unlock", code=2) is None
    assert not (Path(env["HOME"]) / "calls").exists()


@pytest.mark.parametrize("state", ["", "sharing=1", "sharing=0\nsharing=1"])
def test_screen_share_or_unknown_privacy_hides_everything(env, state):
    (Path(env["HOME"]) / ".local/state/kuwai/state").write_text(state)
    assert run(env, "list", "--json") == {"status": "hidden"}
    assert run(env, "copy", ID, "password", code=1) is None
    assert not (Path(env["HOME"]) / "calls").exists()


def test_share_beginning_during_field_read_blocks_publication(env):
    with tempfile.TemporaryDirectory(dir="/tmp") as runtime, socket.socket(socket.AF_UNIX) as server:
        server.bind(runtime + "/wayland-test")
        server.listen()
        env.update(XDG_RUNTIME_DIR=runtime, WAYLAND_DISPLAY="wayland-test", VALUE="private", SHARE="1")
        assert run(env, "copy", ID, "password", code=1) is None
        assert calls(env)[-1] == ["get", "--field", "password", ID]
        server.setblocking(False)
        with pytest.raises(BlockingIOError):
            server.accept()


def string(text):
    data = text.encode() + b"\0"
    return struct.pack("<I", len(data)) + data + b"\0" * (-len(data) % 4)


def message(oid, op, body=b""):
    return struct.pack("<IHH", oid, op, len(body) + 8) + body


def receive(conn):
    oid, op, size = struct.unpack("<IHH", conn.recv(8, socket.MSG_WAITALL))
    return oid, op, conn.recv(size - 8, socket.MSG_WAITALL)


def request(conn, source, mime):
    read, write = os.pipe()
    with os.fdopen(read, "rb") as stream:
        socket.send_fds(conn, [message(source, 0, string(mime))], [write])
        os.close(write)
        return stream.read()


@pytest.mark.parametrize("field", ["password", "username", "totp"])
def test_sensitive_copy_uses_only_the_selected_field_and_yields_to_a_new_owner(env, field):
    value = "003456" if field == "totp" else f" {secrets.token_hex(8)}\nword \n"
    with tempfile.TemporaryDirectory(dir="/tmp") as runtime, socket.socket(socket.AF_UNIX) as server:
        server.bind(runtime + "/wayland-test")
        server.settimeout(4)
        server.listen()
        env.update(VALUE=value, XDG_RUNTIME_DIR=runtime, WAYLAND_DISPLAY="wayland-test")
        prepare(env)
        with subprocess.Popen([VAULT, "copy", ID, field, "--ack"], env=env, cwd=env["HOME"],
                              stdout=subprocess.PIPE, stderr=subprocess.PIPE) as p:
            with server.accept()[0] as conn:
                conn.settimeout(3)
                registry = struct.unpack("<I", receive(conn)[2])[0]
                sync = struct.unpack("<I", receive(conn)[2])[0]
                for i, name in enumerate(("wl_seat", "ext_data_control_manager_v1"), 1):
                    conn.sendall(message(registry, 0, struct.pack("<I", i) + string(name) + struct.pack("<I", 1)))
                conn.sendall(message(sync, 0, struct.pack("<I", 1)))
                assert b"wl_seat" in receive(conn)[2]
                assert b"ext_data_control_manager_v1" in receive(conn)[2]
                device = struct.unpack("<II", receive(conn)[2])[0]
                source = struct.unpack("<I", receive(conn)[2])[0]
                types = []
                while True:
                    obj, op, data = receive(conn)
                    if obj == device:
                        assert op == 0 and data == struct.pack("<I", source)
                        break
                    assert obj == source and op == 0
                    types.append(data[4:].rstrip(b"\0").decode())
                hint = "x-kde-passwordManagerHint"
                sync = struct.unpack("<I", receive(conn)[2])[0]
                conn.sendall(message(sync, 0, struct.pack("<I", 1)))
                assert hint in types and "text/plain" in types
                assert request(conn, source, hint) == b"secret"
                assert request(conn, source, "text/plain") == value.encode()
                assert request(conn, source, "unknown") == b""
                if field == "username":
                    p.terminate()
                elif field == "totp":
                    (Path(env["HOME"]) / ".local/state/kuwai/state").write_text("sharing=1\n")
                    assert request(conn, source, "text/plain") == b""
                else:
                    conn.sendall(message(source, 1))
                assert conn.recv(1) == b""
            assert p.communicate(timeout=4) == (b"ready\n", b"")
            assert p.returncode == (-15 if field == "username" else 0)
    assert calls(env)[-1] == (["code", ID] if field == "totp" else ["get", "--field", field, ID])
    assert value not in (Path(env["HOME"]) / "calls").read_text()
