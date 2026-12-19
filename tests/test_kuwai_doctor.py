import json
import shutil
import subprocess
import sys
from pathlib import Path

import pytest


ROOT = Path(__file__).resolve().parents[1]


def fake(path, body):
    path.write_text("#!/bin/sh\n" + body + "\n")
    path.chmod(0o755)


def world(tmp_path, family="fedora"):
    tools = tmp_path / "bin"
    tools.mkdir()
    (tools / "python3").symlink_to(sys.executable)
    release = tmp_path / "os-release"
    release.write_text(f"ID={family}\n")
    (tmp_path / "manager").write_text("API_TOKEN=hidden_value\n")
    return {"HOME": str(tmp_path), "PATH": str(tools), "KUWAI_OS_RELEASE": str(release),
            "KUWAI_SYSROOT": str(tmp_path), "KUWAI_PROC": str(tmp_path), "KUWAI_SYS": str(tmp_path),
            "KUWAI_MANAGER_ENV": str(tmp_path / "manager"), "XDG_RUNTIME_DIR": str(tmp_path),
            "KUWAI_DOCTOR_NO_SMOKE": "1", "KUWAI_IN_DOCTOR": "1", "API_TOKEN": "hidden_value"}


def doctor(env, *args, root=ROOT):
    result = subprocess.run([root / "bin/kuwai-doctor", *args], env=env, capture_output=True, text=True, timeout=10)
    assert "hidden_value" not in result.stdout + result.stderr
    assert not result.stderr
    return result


@pytest.mark.parametrize("family,command", [
    ("arch", "pacman -S"), ("fedora", "dnf install"), ("nixos", "nix profile install"),
    ("ubuntu", "apt install tesseract-ocr"),
])
def test_missing_tools_have_fixes(tmp_path, family, command):
    env = world(tmp_path, family)
    result = doctor(env, "--json")
    assert result.returncode == 1
    report = json.loads(result.stdout)
    assert report["ok"] is False
    checks = {c["id"]: c for c in report["checks"]}
    assert checks["hyprland"]["status"] == checks["quickshell"]["status"] == "bad"
    assert command in checks["tesseract"]["fix"]
    for name in ("reaper-overlay", "kirx-mcp", "shuush", "kura", "pipewire", "xdg-desktop-portal.service"):
        assert checks[name]["status"] == "warn"
    for name in ("reaper-overlay", "kirx-mcp", "shuush", "kura"):
        assert "https://github.com/KitsuneKode/" in checks[name]["fix"]
    for name in ("shell", "notifications", "focus", "kuwai-feeds.service"):
        assert checks[name]["status"] == "skipped"
    for item in report["checks"]:
        assert item["status"] in ("ok", "warn", "bad", "skipped")
        assert item["message"]
        if item["status"] in ("bad", "warn"):
            assert item["fix"]


@pytest.mark.parametrize("version,flag,expected", [
    ("0.56.9", "--ocr-select", "ok"),
    ("0.57.0", "--ocr-selection", "warn"),
    ("0.60.1", "[--ocr-select]", "ok"),
])
def test_versions_capabilities_and_private_output(tmp_path, version, flag, expected):
    env = world(tmp_path)
    tools = tmp_path / "bin"
    for name in ("qs", "pipewire", "tesseract", "kirx-mcp", "shuush", "kura"):
        fake(tools / name, 'echo "$API_TOKEN" >&2; echo "v1.0.2"')
    fake(tools / "systemctl", '[ "$2" = is-active ]')
    fake(tools / "Hyprland", f'echo "Hyprland {version} built from branch $API_TOKEN"')
    fake(tools / "reaper-overlay", f'echo "$API_TOKEN {flag}"')
    result = doctor(env, "--json")
    checks = {c["id"]: c for c in json.loads(result.stdout)["checks"]}
    assert result.returncode == int(version == "0.56.9")
    assert checks["reaper-overlay"]["status"] == expected
    for name in ("tesseract", "kirx-mcp", "shuush", "kura", "xdg-desktop-portal.service"):
        assert checks[name]["status"] == "ok"
    assert checks["hyprland"]["status"] == ("bad" if version == "0.56.9" else "ok")


def test_doctor_reports_greeter_drift_without_sync(tmp_path):
    env = world(tmp_path, "arch")
    tools = tmp_path / "bin"
    for name in ("kuwai-stack-health", "kuwai-doctor"):
        shutil.copy(ROOT / "bin" / name, tools)
    (tmp_path / "lib").symlink_to(ROOT / "lib")
    fake(tools / "kuwai-system", """
[ "$*" = "status --json" ] || exit 2
echo '{"pieces":{"greeter":{"state":"drifted"}},"target":{"channel":"stable"},"private":"hidden_value"}'
""")
    result = doctor(env, "--json", root=tmp_path)
    greeter = next(c for c in json.loads(result.stdout)["checks"] if c["id"] == "greeter")
    assert greeter["status"] == "warn" and greeter["fix"] == "kuwai system sync --stable"


def test_quiet_and_human_output(tmp_path):
    env = world(tmp_path)
    fake(tmp_path / "bin/qs", 'echo "$API_TOKEN"')
    result = doctor(env)
    assert "• tesseract" in result.stdout and "→ sudo dnf install tesseract" in result.stdout
    quiet = doctor(env, "--quiet")
    assert "✗ hyprland" in quiet.stdout and "•" not in quiet.stdout
    assert quiet.returncode == result.returncode == 1


def test_qt_and_manager_failures_are_actionable(tmp_path):
    env = world(tmp_path)
    log = tmp_path / "quickshell/by-id/1/log.qslog"
    log.parent.mkdir(parents=True)
    log.write_text("built against Qt 6.10.0 but running Qt 6.11.0")
    (tmp_path / "manager").write_text("NODE_OPTIONS=hidden_value\n")
    result = doctor(env, "--json")
    checks = json.loads(result.stdout)["checks"]
    assert any(c["id"] == "qt" and c["status"] == "bad" and "dnf install quickshell" in c["fix"] for c in checks)
    assert any(c["fix"] == "systemctl --user unset-environment NODE_OPTIONS" for c in checks)


def test_kittymux_and_pipewire_runtime(tmp_path):
    env = world(tmp_path)
    fake(tmp_path / "bin/kittymux", "echo 'kittymux 2.4.0'")
    fake(tmp_path / "bin/pipewire", "echo 'pipewire\nCompiled with libpipewire 1.6.0\nLinked with libpipewire 1.6.12'")
    checks = {c["id"]: c for c in json.loads(doctor(env, "--json").stdout)["checks"]}
    assert checks["kirx-mcp"]["message"] == "kittymux 2.4.0"
    assert checks["kirx-mcp"]["status"] == "ok"
    assert checks["pipewire"]["message"] == "1.6.12"


@pytest.mark.parametrize("variable", ["WAYLAND_DISPLAY", "HYPRLAND_INSTANCE_SIGNATURE"])
def test_json_session_checks_with_fake_desktop(tmp_path, variable):
    env = world(tmp_path)
    env[variable] = "fixture"
    tools = tmp_path / "bin"
    fake(tools / "busctl", 'echo "u 17"')
    fake(tools / "qs", """case "$1" in
    list) echo '[{"config_path":"/fixture/shell/shell.qml"}]' ;;
    ipc) echo "available" ;;
    *) echo v1.2.3 ;;
esac""")
    for name in ("kuwai-stack-health", "kuwai-doctor"):
        shutil.copy(ROOT / "bin" / name, tools)
    (tmp_path / "lib").symlink_to(ROOT / "lib")
    fake(tools / "kuwai-check", "exit 0")
    fake(tools / "kuwai-notify", "exit 1")
    checks = {c["id"]: c for c in json.loads(doctor(env, "--json", root=tmp_path).stdout)["checks"]}
    for name in ("shell", "notifications", "limits", "channel"):
        assert checks[name]["status"] == "ok"
    assert checks["kuwai-clipboard.service"]["status"] == "warn"


def ssh_check(tmp_path, choice=None, sock=None, current=None):
    import os
    import socket as so
    env = world(tmp_path)
    state = tmp_path / ".local/state/kuwai"
    state.mkdir(parents=True, exist_ok=True)
    if choice is not None:
        (state / "state").write_text(f"mode=focus\nssh_agent={choice}\n")
    server = None
    if sock:
        path = tmp_path / sock
        path.parent.mkdir(parents=True, exist_ok=True)
        server = so.socket(so.AF_UNIX)
        here = os.getcwd()
        os.chdir(path.parent)
        try:
            server.bind(path.name)
        finally:
            os.chdir(here)
    if current:
        env["SSH_AUTH_SOCK"] = str(tmp_path / current)
    try:
        report = json.loads(doctor(env, "--json").stdout)
    finally:
        if server:
            server.close()
    return {c["id"]: c for c in report["checks"]}["ssh-agent"]


def test_ssh_agent_default_is_ok(tmp_path):
    item = ssh_check(tmp_path)
    assert item["status"] == "ok" and "default" in item["message"]


def test_ssh_agent_bitwarden_not_listening_warns_with_fix(tmp_path):
    item = ssh_check(tmp_path, "bitwarden")
    assert item["status"] == "warn"
    assert "Bitwarden" in item["message"] and "Enable SSH agent" in item["fix"]


def test_ssh_agent_bitwarden_listening_is_ok(tmp_path):
    item = ssh_check(tmp_path, "bitwarden", ".bitwarden-ssh-agent.sock", ".bitwarden-ssh-agent.sock")
    assert item["status"] == "ok" and ".bitwarden-ssh-agent.sock" in item["message"]


def test_ssh_agent_flatpak_socket_counts(tmp_path):
    flat = ".var/app/com.bitwarden.desktop/data/.bitwarden-ssh-agent.sock"
    item = ssh_check(tmp_path, "bitwarden", flat, flat)
    assert item["status"] == "ok"


def test_ssh_agent_stale_shell_warns(tmp_path):
    item = ssh_check(tmp_path, "bitwarden", ".bitwarden-ssh-agent.sock", "gcr/ssh")
    assert item["status"] == "warn" and "new terminal" in item["fix"]


def test_ssh_agent_none_is_ok(tmp_path):
    item = ssh_check(tmp_path, "none")
    assert item["status"] == "ok"
