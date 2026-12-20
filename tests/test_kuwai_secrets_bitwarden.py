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
if cmd == "sync":
    sys.exit(int(mode == "offline"))
elif cmd == "list":
    assert args == ["--raw"]
    print(json.dumps([{k: v for k, v in item.items() if k != "data"} for item in entries]))
elif cmd == "get":
    assert args[0] == "--raw"
    item = next(e for e in entries if e["id"] == args[1])
    if mode == "moved":
        item["folder"] = "personal"
    print(json.dumps(item))
elif cmd == "remove":
    assert args[:2] == ["--folder", "kuwai-env"]
    vault.write_text(json.dumps([e for e in entries if e["id"] != args[2]]))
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
    if mode == "source-changed":
        (home / "keyring" / args[2]).write_text("changed")
else:
    sys.exit(2)
'''


KEYRING = r"""
import json, os, sys
from pathlib import Path

home = Path.home()
keys = home / "keyring"
cmd, *args = sys.argv[1:]
with (home / "calls").open("a") as log:
    print(json.dumps([sys.argv, dict(os.environ)]), file=log)
if cmd == "search":
    assert args == ["--all", "service", "kuwai-env"]
    for key in keys.iterdir():
        print("secret = " + key.read_text())
        print("attribute.key = " + key.name, file=sys.stderr)
else:
    assert args[-4:-1] == ["service", "kuwai-env", "key"]
    path = keys / args[-1]
    if cmd == "store":
        path.write_text(sys.stdin.read())
    elif cmd == "lookup" and path.is_file():
        sys.stdout.write(path.read_text())
    elif cmd == "clear":
        path.unlink()
    else:
        sys.exit(1)
"""


def login(name, value=VALUE, folder="kuwai-env", kind="Login"):
    return dict(id=str(uuid4()), name=name, folder=folder, type=kind, data=dict(password=value))


@pytest.fixture
def home(tmp_path):
    tools = tmp_path / "bin"
    tools.mkdir()
    (tools / "python3").symlink_to(sys.executable)
    (tools / "rbw").write_text("#!/usr/bin/env python3\n" + RBW)
    (tools / "rbw").chmod(0o700)
    (tools / "secret-tool").write_text("#!/usr/bin/env python3\n" + KEYRING)
    (tools / "secret-tool").chmod(0o700)
    (tmp_path / "keyring").mkdir()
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


def test_round_trip_and_prune_later(home):
    rc = home / ".bashrc"
    rc.write_text(f"  export APP_TOKEN='{VALUE}'\n")
    assert call(home, "move", "APP_TOKEN").returncode == 0
    assert "secret-tool lookup" in rc.read_text()
    keys = home / "keyring"
    (keys / "SECOND_KEY").write_text(OTHER)
    vault = home / "vault"
    unrelated = login("APP_TOKEN", OTHER, folder="personal")
    vault.write_text(json.dumps([unrelated]))
    forward = ("migrate", "--to", "bitwarden")
    result = call(home, *forward)
    assert result.returncode == 0 and result.stdout == "Copied 2, verified 2, pruned 0.\n"
    assert call(home, "backend").stdout == "bitwarden\n"
    assert "kuwai secrets get APP_TOKEN" in rc.read_text() and "secret-tool" not in rc.read_text()
    assert (keys / "APP_TOKEN").read_text() == VALUE
    assert call(home, "get", "SECOND_KEY").stdout == OTHER
    (home / "mode").write_text("locked")
    assert call(home, "get", "APP_TOKEN").returncode == 1
    (home / "mode").write_text("ok")
    assert call(home, *forward, "--prune").stdout == "Copied 0, verified 2, pruned 2.\n"
    assert not list(keys.iterdir())
    assert call(home, "migrate", "--to", "keyring", "--prune").returncode == 0
    assert call(home, "backend").stdout == "keyring\n"
    assert json.loads(vault.read_text()) == [unrelated]
    assert call(home, "get", "APP_TOKEN").stdout == VALUE
    assert (keys / "SECOND_KEY").read_text() == OTHER


@pytest.mark.parametrize("mode", ["corrupt", "conflict", "locked", "offline", "multiline"])
def test_failed_migration_keeps_originals_and_backend(home, mode):
    key = home / "keyring/APP_TOKEN"
    original = VALUE + ("\nsecond" if mode == "multiline" else "")
    key.write_text(original)
    (home / "mode").write_text(mode)
    if mode == "conflict":
        (home / "vault").write_text(json.dumps([login("APP_TOKEN", OTHER)]))
    result = call(home, "migrate", "--to", "bitwarden", "--prune")
    assert result.returncode == 1 and "APP_TOKEN" not in result.stdout + result.stderr
    assert call(home, "backend").stdout == "keyring\n"
    assert key.read_text() == original


def test_delayed_prune_refuses_changed_copy(home):
    key = home / "keyring/APP_TOKEN"
    key.write_text(VALUE)
    args = ("migrate", "--to", "bitwarden")
    assert call(home, *args).returncode == 0
    key.write_text(OTHER)
    assert call(home, *args, "--prune").returncode == 1
    assert key.read_text() == OTHER and call(home, "get", "APP_TOKEN").stdout == VALUE


def test_source_changes_before_switch(home):
    key = home / "keyring/APP_TOKEN"
    key.write_text(VALUE)
    (home / "mode").write_text("source-changed")
    assert call(home, "migrate", "--to", "bitwarden", "--prune").returncode == 1
    assert call(home, "backend").stdout == "keyring\n"
    assert key.read_text() == "changed"


def test_move_never_overwrites_a_different_key(home):
    key = home / "keyring/APP_TOKEN"
    key.write_text(OTHER)
    rc = home / ".bashrc"
    rc.write_text(f"APP_TOKEN='{VALUE}'\n")
    assert call(home, "move", "APP_TOKEN").returncode == 1
    assert key.read_text() == OTHER and VALUE in rc.read_text()


def test_prune_keeps_logins_with_more_than_a_key(home):
    item = login("APP_TOKEN") | {"notes": "keep this"}
    (home / "vault").write_text(json.dumps([item]))
    assert call(home, "backend", "bitwarden").returncode == 0
    result = call(home, "migrate", "--to", "keyring", "--prune")
    assert result.returncode == 1 and "pruned 0" in result.stdout
    assert call(home, "backend").stdout == "keyring\n"
    assert call(home, "get", "APP_TOKEN").stdout == VALUE
    assert json.loads((home / "vault").read_text()) == [item]


def test_helpers_never_inherit_exported_keys(home):
    rc = home / ".profile"
    rc.write_text(f"APP_TOKEN='{VALUE}'\n")
    exports = {"APP_TOKEN": VALUE, "UNRELATED": OTHER, "DBUS_SESSION_BUS_ADDRESS": "unix:path=/fake"}
    assert call(home, "move", "APP_TOKEN", **exports).returncode == 0
    assert call(home, "migrate", "--to", "bitwarden", "--prune", **exports).returncode == 0
    for record in (home / "calls").read_text().splitlines():
        argv, env = json.loads(record)
        assert "APP_TOKEN" not in env and "UNRELATED" not in env
        assert ("DBUS_SESSION_BUS_ADDRESS" in env) == argv[0].endswith("secret-tool")
    assert all(VALUE not in file.read_text() for file in (home / "state/kuwai").iterdir())
    assert not list(home.glob(".kuwai-secrets.*"))


@pytest.mark.parametrize("command", ["move", "get", "run"])
def test_accidental_assignment_is_never_echoed_or_forwarded(home, command):
    tail = ["--", "true"] if command == "run" else []
    result = call(home, command, "APP_TOKEN=" + VALUE, *tail)
    assert result.returncode and not result.stdout
    assert not (home / "calls").read_text()


def test_multiline_keyring_value_cannot_inject_list_entries(home):
    (home / "keyring/APP_TOKEN").write_text(VALUE + "\nattribute.key = INJECTED\n")
    assert call(home, "list").stdout == "APP_TOKEN\n"
