import json
import os
import shutil
import socket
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
    (tmp_path / "failed").write_text("")
    return {"HOME": str(tmp_path), "PATH": str(tools), "KUWAI_OS_RELEASE": str(release),
            "KUWAI_SYSROOT": str(tmp_path), "KUWAI_PROC": str(tmp_path), "KUWAI_SYS": str(tmp_path),
            "KUWAI_MANAGER_ENV": str(tmp_path / "manager"), "KUWAI_FAILED_UNITS": str(tmp_path / "failed"),
            "XDG_RUNTIME_DIR": str(tmp_path),
            "KUWAI_DOCTOR_NO_SMOKE": "1", "KUWAI_DOCTOR_NO_NETWORK": "1", "KUWAI_IN_DOCTOR": "1", "API_TOKEN": "hidden_value"}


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


def test_stable_channel_checks_launchers_and_provider_commands(tmp_path):
    env = world(tmp_path)
    state = tmp_path / ".local/state/kuwai"
    state.mkdir(parents=True)
    (state / "channel").write_text("stable")
    dev = tmp_path / "custom-checkout"
    (state / "dev-root").write_text(str(dev))
    launch = tmp_path / ".local/bin"
    launch.mkdir()
    (launch / "kuwai").symlink_to(dev / "bin/kuwai")
    (launch / "kirx-mcp").symlink_to(tmp_path / ".local/share/kuwai-preview/gone/bin/kirx-mcp")
    providers = tmp_path / ".config/kuwai/providers"
    providers.mkdir(parents=True)
    (providers / "search.json").write_text(json.dumps({"command": ["python", str(dev / "search")]}))
    (providers / "good.json").write_text(json.dumps({"command": ["/usr/bin/true"]}))

    def integrity():
        result = json.loads(doctor(env, "--json").stdout)
        return next(item for item in result["checks"] if item["id"] == "channel-integrity")

    item = integrity()
    assert item["status"] == "bad"
    assert all(name in item["message"] for name in ("kuwai", "kirx-mcp", "search.json"))
    assert "good.json" not in item["message"] and str(tmp_path) not in item["message"]
    (launch / "kuwai").unlink()
    fake(launch / "kuwai", 'exec "$HOME/Projects/rice/bin/kuwai" "$@"')
    assert "kuwai" in integrity()["message"]
    (state / "channel").write_text("dev")
    assert integrity()["status"] == "skipped"


def test_report_is_private_redacted_and_tolerates_failed_checks(tmp_path):
    env = world(tmp_path)
    tools = tmp_path / "bin"
    for name in ("kuwai", "kuwai-ctl", "kuwai-doctor"):
        shutil.copy(ROOT / "bin" / name, tools)
    for name in ("bash", "dirname", "readlink"):
        (tools / name).symlink_to("/usr/bin/" + name)
    (tmp_path / "lib").symlink_to(ROOT / "lib")
    (tmp_path / "VERSION").write_text("0.2.1")
    fake(tools / "Hyprland", 'echo "Hyprland 0.57.1 $API_TOKEN"')
    fake(tools / "kuwai-suite", """
[ "$*" = "status --json" ] || exit 2
echo '{"tools":{"kirx":{"installed":true,"version":"1.2.3","path":"/home/alice/secret","token":"hidden_value"}}}'
""")
    fake(tools / "kuwai-system", """
[ "$*" = "status --json" ] || exit 2
echo '{"in_sync":false,"pieces":{"auth":{"state":"drifted","metadata_ok":false,"password":"hidden_value"}}}'
exit 1
""")
    fake(tools / "journalctl", 'echo "inhibitor degraded Bearer hidden_value /home/alice/secret"')
    fake(tools / "qs", 'echo "Failed to load /home/alice/secret?apiKey=$API_TOKEN"')
    for args in (["--json"], []):
        result = subprocess.run([tools / "kuwai", "report", *args], env=env, capture_output=True,
                                text=True, timeout=12, check=True)
        if args:
            content = result.stdout
        else:
            path = Path(result.stdout.strip())
            assert path.name.startswith("kuwai-report-") and path.stat().st_mode & 0o777 == 0o600
            content = path.read_text()
        assert "hidden_value" not in content + result.stderr and "/home/alice" not in content
        report = json.loads(content)
        assert report["versions"]["hyprland"] == "0.57.1"
        assert report["doctor"]["ok"] is False and report["doctor"]["checks"]
        assert report["suite"]["tools"]["kirx"]["version"] == "1.2.3"
        assert report["system"]["pieces"]["auth"]["metadata_ok"] is False
        assert report["journal"] == ["inhibitor degraded"] and report["shell_log"] == ["Failed to load"]


def test_only_a_working_sibling_launcher_is_dev_linked(tmp_path):
    env = world(tmp_path)
    state = tmp_path / ".local/state/kuwai"
    state.mkdir(parents=True)
    (state / "channel").write_text("stable")
    repo = tmp_path / "Projects/kittymux"
    (repo / ".git").mkdir(parents=True)
    (repo / "bin").mkdir()
    target = repo / "bin/kirx-mcp"
    fake(target, "exit 1")
    link = tmp_path / ".local/bin/kirx-mcp"
    link.parent.mkdir()
    link.symlink_to(target)

    def integrity():
        return next(c for c in json.loads(doctor(env, "--json").stdout)["checks"] if c["id"] == "channel-integrity")

    assert integrity()["status"] == "ok" and "dev-linked" in integrity()["message"]
    target.chmod(0o600)
    assert integrity()["status"] == "bad"
    target.chmod(0o700)
    providers = tmp_path / ".config/kuwai/providers"
    providers.mkdir(parents=True)
    (providers / "unsafe.json").write_text(json.dumps({"command": [str(link)]}))
    assert integrity()["status"] == "bad" and "unsafe.json" in integrity()["message"]


def ssh_check(tmp_path, choice=None, sock=None, current=None, listening=True):
    env = world(tmp_path)
    state = tmp_path / ".local/state/kuwai"
    state.mkdir(parents=True, exist_ok=True)
    if choice is not None:
        (state / "state").write_text(f"mode=focus\nssh_agent={choice}\n")
    server = None
    if sock:
        path = tmp_path / sock
        path.parent.mkdir(parents=True, exist_ok=True)
        server = socket.socket(socket.AF_UNIX)
        here = os.getcwd()
        os.chdir(path.parent)
        try:
            server.bind(path.name)
            if listening:
                server.listen()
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


def test_ssh_agent_stale_socket_is_not_a_listener(tmp_path):
    path = ".1password/agent.sock"
    assert ssh_check(tmp_path, "1password", path, path, listening=False)["status"] == "warn"


def test_recheck_recognizes_returning_audio_and_portal_services(tmp_path):
    env = world(tmp_path)
    manager = tmp_path / "bin/systemctl"
    units = ("pipewire.service", "xdg-desktop-portal.service", "xdg-desktop-portal-hyprland.service")
    for running in (False, True, False, True):
        fake(manager, 'case "$2" in is-active) exit ' + ("0" if running else "3") + ';; cat) exit 0;; *) exit 1;; esac')
        data = json.loads(doctor(env, "--json").stdout)
        results = {c["id"]: c["status"] for c in data["checks"]}
        assert [results[k] for k in units] == ["ok" if running else "warn"] * len(units)


def test_doctor_surfaces_stopped_backup_failed_unit_and_half_full_swap(tmp_path):
    env = world(tmp_path)
    (tmp_path / "meminfo").write_text("MemTotal: 24000000 kB\nSwapTotal: 20000000 kB\nSwapFree: 8000000 kB\n")
    (tmp_path / "failed").write_text(
        "kunai-wip-backup.service loaded failed failed Backup\n"
        "shiori-watch.service loaded failed failed Indexer\n"
    )
    checks = {c["id"]: c for c in json.loads(doctor(env, "--json").stdout)["checks"]}
    assert checks["backup"]["status"] == "warn"
    assert checks["backup"]["fix"] == "systemctl --user start kunai-wip-backup.service"
    assert checks["user-units"]["status"] == "warn"
    assert checks["user-units"]["fix"] == "systemctl --user --failed"
    assert checks["swap"]["status"] == "warn"
    assert "over half full" in checks["swap"]["message"]


def test_hardware_report_only_prints_allowlisted_values(tmp_path):
    env = world(tmp_path)
    env["KUWAI_GPU_PRIMARY"] = "secret"
    fake(tmp_path / "bin/hyprctl", """[ "$*" = "-j monitors" ] || exit 1
echo '[{"name":"private","model":"secret","serial":"123ABC","address":"1.2.3.4","width":1920,"height":1080,"transform":1,"scale":1.5},{"width":"/home/private","height":1,"scale":1}]'
""")
    for args in [("--hardware", "--report"), ("--report", "--hardware")]:
        result = doctor(env, *args)
        assert result.returncode == 0 and "Nothing was sent" in result.stdout
        assert all(s not in result.stdout for s in ["private", "secret", "123ABC", "1.2.3.4", "/", "hidden_value"])
        assert json.loads(result.stdout.split("\n", 1)[1])["displays"] == ["1080×1920 @1.50"]
    (tmp_path / "bin/hyprctl").unlink()
    assert json.loads(doctor(env, "--hardware", "--report", "--json").stdout)["displays"] == ["unknown"]


def test_doctor_report_file_writes_private_redacted_local_bundle_and_refuses_symlinks(tmp_path):
    env = world(tmp_path)
    tools = tmp_path / "bin"
    for name in ("kuwai", "kuwai-ctl", "kuwai-doctor"):
        shutil.copy(ROOT / "bin" / name, tools)
    for name in ("bash", "dirname", "readlink"):
        (tools / name).symlink_to("/usr/bin/" + name)
    (tmp_path / "lib").symlink_to(ROOT / "lib")
    (tmp_path / "VERSION").write_text("0.2.1")
    fake(tools / "Hyprland", 'echo "Hyprland 0.57.1 $API_TOKEN"')
    fake(tools / "journalctl", 'echo "secret line with /home/alice/private and hidden_value\nFailed to load something secret"')
    fake(tools / "qs", 'echo "TypeError at /home/alice/secret?token=$API_TOKEN"')

    dest = tmp_path / "out/bug-report.json"
    result = subprocess.run([tools / "kuwai", "doctor", "--report", str(dest)], env=env, capture_output=True, text=True, timeout=12)
    assert result.returncode == 0, result.stderr
    assert "Nothing was uploaded" in result.stdout
    assert dest.is_file() and dest.stat().st_mode & 0o777 == 0o600
    raw = dest.read_text(encoding="utf-8")
    assert "hidden_value" not in raw and "/home/alice" not in raw
    data = json.loads(raw)
    assert data["distro"] == "fedora"
    assert data["versions"]["hyprland"] == "0.57.1"
    assert isinstance(data["hardware"], dict)
    assert data["journal"] == ["[redacted]", "Failed to load"]
    assert data["shell_log"] == ["TypeError"]

    link = tmp_path / "out/link.json"
    link.symlink_to(tmp_path / "out/other.json")
    bad = subprocess.run([tools / "kuwai", "doctor", "--report", str(link)], env=env, capture_output=True, text=True, timeout=12)
    assert bad.returncode == 1 and "refusing" in bad.stderr


@pytest.mark.parametrize("preserve,notifiers,units,interface,status,detail", [
    (1, 1, "", False, "ok", "kernel"),
    (1, "unknown", "", False, "skipped", "unknown"),
    (2, 1, "", False, "ok", "kernel"),
    (0, 1, "", False, "warn", "some"),
    (2, 0, "", True, "warn", "some"),
    (1, 0, "", True, "warn", "suspend"),
    (1, 0, "suspend resume", True, "warn", "hibernate"),
    (1, 0, "suspend resume hibernate", False, "warn", "interface"),
    (1, None, "suspend resume hibernate", True, "ok", "services"),
    (1, None, "suspend hibernate", True, "warn", "resume"),
])
def test_nvidia_sleep_uses_the_loaded_driver(tmp_path, preserve, notifiers, units, interface, status, detail):
    env = world(tmp_path)
    driver = tmp_path / "driver/nvidia"
    driver.mkdir(parents=True)
    params = f"PreserveVideoMemoryAllocations: {preserve}\n"
    if notifiers is not None:
        params += f"UseKernelSuspendNotifiers: {notifiers}\n"
    (driver / "params").write_text(params)
    if interface:
        (driver / "suspend").touch()
    fake(tmp_path / "bin/systemctl", f"""
[ "$1" = is-enabled ] || exit 1
echo "$2" >> "$HOME/queries"
for action in {units}; do
    if [ "$2" = "nvidia-$action.service" ]; then echo enabled; exit 0; fi
done
echo disabled
exit 1
""")
    result = doctor(env, "--hardware", "--json")
    row = next(c for c in json.loads(result.stdout)["checks"] if c["id"] == "nvidia-sleep")
    assert row["status"] == status and detail in row["message"]
    if status == "warn":
        assert "NVIDIA" in row["fix"] and row["fix"] != "systemctl reboot"
    if notifiers:
        assert not (tmp_path / "queries").exists()
