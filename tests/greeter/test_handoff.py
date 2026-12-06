import os
import shutil
import subprocess
from pathlib import Path

import pytest

REPO = Path(__file__).resolve().parents[2]


@pytest.fixture
def greeter(tmp_path):
    root = tmp_path / "installed"
    root.mkdir()
    for name in ("compositor-start", "session-start", "start"):
        shutil.copy2(REPO / "greeter" / name, root / name)
    home = root / "home"
    home.mkdir()
    (home / ".kuwai-user").write_text("session-owner\n")
    tools = tmp_path / "tools"
    tools.mkdir()
    runtime = tmp_path / "runtime"
    runtime.mkdir()
    trace = tmp_path / "trace"
    env = {
        "PATH": f"{tools}:{os.environ['PATH']}",
        "HOME": str(tmp_path),
        "XDG_RUNTIME_DIR": str(runtime),
        "KUWAI_GREETER_DIR": str(root),
        "FIXTURE_ROOT": str(root),
        "TRACE": str(trace),
    }

    def stub(name, body):
        exe = tools / name
        exe.write_text("#!/bin/sh\n" + body + "\n")
        exe.chmod(0o755)

    stub("systemd-cat", 'shift 2; if [ "$#" -gt 0 ]; then exec "$@"; else cat; fi')
    stub("agreety", 'printf "text %s\\n" "$*" >>"$TRACE"')
    stub("start-hyprland", 'printf "session %s\\n" "$*" >>"$TRACE"')
    stub("Hyprland", 'printf "compositor %s\\n" "${KUWAI_GREETER_SAFE_MODE:-0}" >>"$TRACE"; "$FIXTURE_ROOT/start"')
    stub("hyprctl", "exit 1")
    return root, env, trace, stub


def test_crashing_graphical_greeter_falls_back_to_text(greeter):
    root, env, trace, stub = greeter
    stub("qs", 'printf "qs %s\\n" "${QS_DISABLE_CRASH_HANDLER:-}" >>"$TRACE"; exit 139')
    result = subprocess.run([root / "compositor-start"], env=env, capture_output=True, timeout=10)
    assert result.returncode == 0, result.stderr
    assert trace.read_text().splitlines() == ["compositor 0", "qs 1", "compositor 1", "qs 1", "text --cmd /bin/sh"]
    assert b"\x1b[?25h" in result.stdout
    assert not list(Path(env["XDG_RUNTIME_DIR"]).glob("kuwai-greeter.*"))


def test_acknowledged_handoff_exits_even_when_hyprctl_fails(greeter):
    root, env, trace, stub = greeter
    stub("qs", 'printf "ack\\n" >>"$TRACE"; "$FIXTURE_ROOT/start" --handoff')
    result = subprocess.run([root / "compositor-start"], env=env, capture_output=True, timeout=10)
    assert result.returncode == 0, result.stderr
    assert trace.read_text().splitlines() == ["compositor 0", "ack"]


def test_session_fallback_passes_explicit_config(greeter):
    root, env, trace, _ = greeter
    cfg = Path(env["HOME"]) / ".config/hypr/hyprland.lua"
    cfg.parent.mkdir(parents=True)
    cfg.touch()
    result = subprocess.run([root / "session-start"], env=env, capture_output=True, timeout=5)
    assert result.returncode == 0, result.stderr
    assert trace.read_text().splitlines() == [f"session -- --config {cfg}"]


def test_qml_keeps_lock_until_launch_ack_and_keeps_cover_without_wallpaper():
    source = (REPO / "shell/greeter.qml").read_text()
    ack = source.split("function onLaunched()", 1)[1].split("\n        }", 1)[0]
    handoff = source.split("id: handoff", 1)[1].split("id: launchAck", 1)[0]
    assert "root.locked = false" in ack
    assert "root.locked = false" not in handoff
    assert "Greetd.launch([root.session]" in handoff
    assert "visible: coverWall.status" not in source


def test_qml_session_command_works_with_and_without_source_profile(greeter):
    root, env, trace, _ = greeter
    source = (REPO / "shell/greeter.qml").read_text()
    line = next(l for l in source.splitlines() if "readonly property string session:" in l)
    assert "exec '" not in line and 'exec "' not in line
    assert '+ "/../session-start"' in line
    shell_dir = root / "shell"
    shell_dir.mkdir()
    cmd = f"{shell_dir}/../session-start"
    cfg = Path(env["HOME"]) / ".config/hypr/hyprland.lua"
    cfg.parent.mkdir(parents=True)
    cfg.touch()
    direct = subprocess.run([cmd], env=env, capture_output=True, timeout=5)
    assert direct.returncode == 0, direct.stderr
    profiled = subprocess.run(["/bin/sh", "-c", f"exec {cmd}"], env=env, capture_output=True, timeout=5)
    assert profiled.returncode == 0, profiled.stderr
    assert trace.read_text().splitlines() == [f"session -- --config {cfg}", f"session -- --config {cfg}"]


def test_compositor_start_keeps_hyprland_logs_off_tty_and_disables_dbus(greeter):
    root, env, trace, stub = greeter
    stub("systemd-cat", 'shift 2; if [ "$#" -gt 0 ]; then exec "$@" >/dev/null 2>&1; else cat >/dev/null; fi')
    stub(
        "Hyprland",
        'printf "ASCII BANNER\\n"; printf "dbus=%s\\n" "${DBUS_SESSION_BUS_ADDRESS:-unset}" >>"$TRACE"; "$FIXTURE_ROOT/start"',
    )
    stub("qs", '"$FIXTURE_ROOT/start" --handoff')
    env["DBUS_SESSION_BUS_ADDRESS"] = "unix:path=/run/user/940/bus"
    result = subprocess.run([root / "compositor-start"], env=env, capture_output=True, timeout=10)
    assert result.returncode == 0, result.stderr
    assert b"ASCII BANNER" not in result.stdout
    assert b"ASCII BANNER" not in result.stderr
    assert trace.read_text().splitlines() == ["dbus=unset"]
    lua = (REPO / "greeter/hyprland.lua").read_text()
    assert "xwayland = { enabled = false }" in lua
    assert "disable_watchdog_warning = true" in lua


def test_login_recover_skips_when_seat_session_exists(greeter, tmp_path):
    _, env, _, stub = greeter
    log = tmp_path / "calls.log"
    stub("systemctl", f'if [ "$1" = "is-active" ]; then exit 0; fi\nprintf "%s\\n" "$*" >> "{log}"\n')
    stub("loginctl", 'printf "1 1000 kitsunekode seat0 tty1\\n"\n')
    result = subprocess.run([REPO / "greeter/login-recover"], env=env, capture_output=True, text=True, timeout=10)
    assert result.returncode == 0
    assert not log.exists()


def test_login_recover_restarts_failed_display_manager_when_seat_empty(greeter, tmp_path):
    _, env, _, stub = greeter
    log = tmp_path / "calls.log"
    stub(
        "systemctl",
        f'if [ "$1" = "is-active" ]; then exit 3; fi\n'
        f'if [ "$1" = "is-failed" ]; then exit 0; fi\n'
        f'printf "%s\\n" "$*" >> "{log}"\n',
    )
    stub("loginctl", 'printf "c1 1000 kitsunekode - -\\n"\n')
    result = subprocess.run([REPO / "greeter/login-recover"], env=env, capture_output=True, text=True, timeout=10)
    assert result.returncode == 0
    assert log.read_text().splitlines() == [
        "reset-failed display-manager.service",
        "start --no-block display-manager.service",
    ]
