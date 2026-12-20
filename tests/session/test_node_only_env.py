"""2026-11-30: ELECTRON_RUN_AS_NODE=1 reached the user manager (a test pushed its whole
environment) and every Electron app kuwai opened ran as plain Node and exited in 0.2 s.
Nothing kuwai starts inherits these, kuwai never pushes them, and doctor names them."""
import re
import subprocess
from pathlib import Path

REPO = Path(__file__).resolve().parents[2]
NODE_ONLY = ["ELECTRON_RUN_AS_NODE", "ELECTRON_NO_ASAR", "ELECTRON_NO_ATTACH_CONSOLE", "ELECTRON_ENABLE_LOGGING",
             "ELECTRON_ENABLE_STACK_DUMPING", "ELECTRON_LOG_FILE", "NODE_OPTIONS"]
SPACED = " ".join(NODE_ONLY)


def stub(path, body):
    path.write_text("#!/bin/sh\n" + body + "\n")
    path.chmod(0o755)


def test_every_launcher_drops_the_same_list():
    apps = (REPO / "shell/services/Apps.qml").read_text()
    unset = set(re.search(r'"--property=UnsetEnvironment=([^"]+)"', apps)[1].split())
    assert set(NODE_ONLY) <= unset
    scrub = re.search(r"const scrub = \{([^}]*)\}", apps)[1]
    assert all(f"{n}: null" in scrub for n in NODE_ONLY)
    notifs = (REPO / "shell/services/Notifs.qml").read_text()
    open_url = notifs[notifs.index("function openUrl("):notifs.index("function jumpTo(")]
    assert "Apps.open(u)" in open_url and "systemd-run" not in open_url
    for path in ("bin/kuwai-feeds", "lib/transient.py"):
        src = (REPO / path).read_text()
        assert f'NODE_ONLY = "{SPACED}"' in src and "UnsetEnvironment={NODE_ONLY}" in src, path
    assert f"unset {SPACED}\n" in (REPO / "bin/kuwai-launch").read_text()
    session = (REPO / "bin/kuwai-session-env").read_text()
    assert "|".join(NODE_ONLY) + "|PYTEST_*) continue" in session
    assert f"unset-environment {SPACED}" in session
    health = (REPO / "bin/kuwai-stack-health").read_text()
    assert "NODE_ONLY = (" + ", ".join(f'"{n}"' for n in NODE_ONLY) + ")" in health


def test_an_app_from_a_shortcut_never_inherits_them(tmp_path):
    env = {"PATH": "/usr/bin:/bin", "HOME": str(tmp_path), "KUWAI_LAUNCH_PLAIN": "1",
           "ELECTRON_OZONE_PLATFORM_HINT": "auto", **{n: "1" for n in NODE_ONLY}}
    out = subprocess.run([REPO / "bin/kuwai-launch", "env"], env=env, capture_output=True, text=True, timeout=10).stdout
    names = {line.split("=", 1)[0] for line in out.splitlines()}
    assert not names & set(NODE_ONLY)
    assert "ELECTRON_OZONE_PLATFORM_HINT" in names, "Wayland's hint is a real setting and stays"


def test_the_session_never_pushes_them_and_clears_a_leak(tmp_path):
    fake = tmp_path / "fakebin"
    fake.mkdir()
    out, calls = tmp_path / "args", tmp_path / "systemctl"
    stub(fake / "dbus-update-activation-environment", f'printf "%s\\n" "$@" >{out}')
    stub(fake / "systemctl", f'printf "%s\\n" "$*" >>{calls}')
    env = {"PATH": f"{fake}:/usr/bin:/bin", "HOME": str(tmp_path), "WAYLAND_DISPLAY": "wayland-1",
           "ELECTRON_OZONE_PLATFORM_HINT": "auto", "PYTEST_CURRENT_TEST": "x", "TMPDIR": "/c/kw/kuwai-pytest-1/t",
           **{n: "1" for n in NODE_ONLY}}
    subprocess.run([REPO / "bin/kuwai-session-env", "7"], env=env, check=True, timeout=10)
    pushed = set(out.read_text().split())
    assert {"WAYLAND_DISPLAY", "ELECTRON_OZONE_PLATFORM_HINT"} <= pushed
    assert not pushed & (set(NODE_ONLY) | {"PYTEST_CURRENT_TEST", "TMPDIR"})
    assert calls.read_text().strip() == f"--user unset-environment {SPACED}"
