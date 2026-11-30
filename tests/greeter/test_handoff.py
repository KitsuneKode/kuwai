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
