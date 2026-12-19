"""Exercise the installed dispatcher and isolated fake stores, including child I/O."""

import json
import subprocess
import sys
from pathlib import Path
from uuid import uuid4

import pytest

ROOT = Path(__file__).resolve().parents[1]
VALUE = "  #one $two ; three 雪  "
OTHER = "second-test-value"

RBW = r'''
import json, os, sys, uuid
from pathlib import Path

home = Path.home()
vault = home / "vault"
entries = json.loads(vault.read_text())
cmd, *args = sys.argv[1:]
mode = (home / "mode").read_text()
with (home / "calls").open("a") as log:
    print(json.dumps([sys.argv, dict(os.environ)]), file=log)
if cmd == "unlocked":
    sys.exit(int(mode in ("locked", "logged-out")))
assert mode not in ("locked", "logged-out")
if cmd == "list":
    assert args == ["--raw"]
    print(json.dumps([{k: v for k, v in item.items() if k != "data"} for item in entries]))
elif cmd == "get":
    assert args[0] == "--raw"
    item = next(e for e in entries if e["id"] == args[1])
    if mode == "moved":
        item["folder"] = "personal"
    print(json.dumps(item))
elif cmd == "add":
    assert args[:2] == ["--folder", "kuwai-env"]
    assert not sys.stdin.isatty()
    value = sys.stdin.read()
    assert value.count("\n") == 1 and value.endswith("\n")
    print(value)
    print(value, file=sys.stderr)
    if mode == "fail":
        sys.exit(1)
    entries.append(dict(id=str(uuid.uuid4()), folder=args[1], name=args[2], type="Login",
                        data=dict(password="wrong" if mode == "corrupt" else value[:-1])))
    vault.write_text(json.dumps(entries))
else:
    sys.exit(2)
'''


def login(name, value=VALUE, folder="kuwai-env", kind="Login"):
    return dict(id=str(uuid4()), name=name, folder=folder, type=kind, data=dict(password=value))


@pytest.fixture
def home(tmp_path):
    tools = tmp_path / "bin"
    tools.mkdir()
    (tools / "python3").symlink_to(sys.executable)
    (tools / "rbw").write_text("#!/usr/bin/env python3\n" + RBW)
    (tools / "rbw").chmod(0o700)
    (tmp_path / "vault").write_text("[]")
    (tmp_path / "mode").write_text("ok")
    (tmp_path / "calls").touch()
    return tmp_path


def environment(home):
    return {"HOME": str(home), "PATH": f"{home}/bin:{ROOT}/bin:/usr/bin:/bin",
            "XDG_STATE_HOME": str(home / "state")}


def call(home, *args, **extra):
    env = environment(home) | extra
    result = subprocess.run([ROOT / "bin/kuwai-secrets", *args], env=env, timeout=15,
                            text=True, capture_output=True)
    for value in (VALUE, OTHER):
        assert value not in result.stderr
        if args[0] != "get" or result.returncode:
            assert value not in result.stdout
        assert json.dumps(value)[1:-1] not in (home / "calls").read_text()
    return result


def test_choice_and_move(home):
    assert call(home, "backend").stdout == "keyring\n"
    assert call(home, "backend", "other").returncode == 2
    assert call(home, "backend", "bitwarden").returncode == 0
    assert call(home, "backend").stdout == "bitwarden\n"
    state = home / "state/kuwai/secrets-backend"
    assert state.stat().st_mode & 0o777 == 0o600
    rc = home / ".zshrc"
    rc.write_text(f"export APP_TOKEN='{VALUE}'\n")
    assert call(home, "move", "APP_TOKEN", APP_TOKEN=VALUE).returncode == 0
    assert VALUE not in rc.read_text()
    assert "kuwai secrets get APP_TOKEN" in rc.read_text()
    assert call(home, "list").stdout == "APP_TOKEN\n"
    assert call(home, "get", "APP_TOKEN").stdout == VALUE
    assert call(home, "run", "APP_TOKEN", "--", "sh", "-c", 'test -n "$APP_TOKEN"').returncode == 0
    result = subprocess.run(["bash", "-c", '. "$HOME/.zshrc" && printf %s "$APP_TOKEN"'],
                            env=environment(home), capture_output=True, text=True, timeout=5)
    assert result.stdout == VALUE
    state.write_text("invalid")
    assert call(home, "get", "APP_TOKEN").returncode == 1


@pytest.mark.parametrize("mode", ["corrupt", "fail", "moved"])
def test_readback_required(home, mode):
    call(home, "backend", "bitwarden")
    (home / "mode").write_text(mode)
    rc = home / ".profile"
    before = f"APP_TOKEN='{VALUE}'\n"
    rc.write_text(before)
    assert call(home, "move", "APP_TOKEN").returncode == 1
    assert rc.read_text() == before


@pytest.mark.parametrize(("mode", "fix"), [("locked", "Bitwarden is locked: rbw unlock"),
                                           ("logged-out", "rbw login"), ("missing", "install rbw")])
def test_unavailable_vault_never_runs_command(home, mode, fix):
    call(home, "backend", "bitwarden")
    (home / "mode").write_text(mode)
    extra = {"PATH": str(home / "bin")} if mode == "missing" else {}
    if extra:
        (home / "bin/rbw").unlink()
    for args in [("get", "APP_TOKEN"), ("run", "APP_TOKEN", "--", "/usr/bin/touch", str(home / "ran"))]:
        result = call(home, *args, **extra)
        assert result.returncode == 1 and fix in result.stderr and not result.stdout
    assert not (home / "ran").exists()
    for line in (home / "calls").read_text().splitlines():
        assert json.loads(line)[0][1] == "unlocked"


def test_exact_login_only(home):
    call(home, "backend", "bitwarden")
    entries = [login("APP_TOKEN", folder="private"), login("APP_TOKEN", kind="Note"),
               login("bad\nname"), login("APP_TOKEN_X", OTHER)]
    (home / "vault").write_text(json.dumps(entries))
    assert call(home, "list").stdout == "APP_TOKEN_X\n"
    assert call(home, "get", "APP_TOKEN").returncode == 1
    entries.append(login("APP_TOKEN_X"))
    (home / "vault").write_text(json.dumps(entries))
    assert call(home, "get", "APP_TOKEN_X").returncode == 1
