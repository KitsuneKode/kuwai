import os
from pathlib import Path
import shutil
import subprocess

import pytest


def test_assistive_actions_in_private_desktop(tmp_path):
    for program in ("bwrap", "Xvfb", "dbus-run-session", "qs"):
        if not shutil.which(program):
            pytest.skip(f"{program} unavailable")
    gi = pytest.importorskip("gi")
    try:
        gi.require_version("Atspi", "2.0")
    except ValueError:
        pytest.skip("AT-SPI unavailable")
    here = Path(__file__).resolve().parent
    root = here.parents[1]
    shell = shutil.copytree(root / "shell", tmp_path / "shell")
    shutil.copyfile(here / "access.qml", shell / "access.qml")
    passwd = tmp_path / "passwd"
    passwd.write_text(f"tester:x:{os.getuid()}:{os.getgid()}::/home/test:/bin/sh\n")
    args = [
        "bwrap", "--unshare-all", "--die-with-parent", "--new-session", "--clearenv",
        "--ro-bind", "/usr", "/usr", "--symlink", "usr/bin", "/bin",
        "--symlink", "usr/lib", "/lib", "--symlink", "usr/lib", "/lib64",
        "--dir", "/etc", "--ro-bind", "/etc/fonts", "/etc/fonts",
        "--ro-bind", str(passwd), "/etc/passwd", "--dir", "/etc/dbus-1",
        "--proc", "/proc", "--dev", "/dev", "--tmpfs", "/run", "--tmpfs", "/tmp",
        "--tmpfs", "/home", "--ro-bind", str(shell), "/app/shell",
        "--ro-bind", str(here / "access_probe.py"), "/app/probe.py", "--chdir", "/app",
    ]
    env = dict(PATH="/usr/bin:/bin", HOME="/home/test", LANG="C.UTF-8", XDG_RUNTIME_DIR="/run/test",
               QT_LINUX_ACCESSIBILITY_ALWAYS_ON="1", ACCESSIBILITY_ENABLED="1", QT_QPA_PLATFORM="xcb",
               __EGL_VENDOR_LIBRARY_FILENAMES="/usr/share/glvnd/egl_vendor.d/50_mesa.json",
               __GLX_VENDOR_LIBRARY_NAME="mesa", LIBGL_ALWAYS_SOFTWARE="true",
               DISPLAY=":99", QT_QUICK_BACKEND="software", KUWAI_ROOT="/app", KUWAI_REDUCE_MOTION="1")
    for key, value in env.items():
        args += ["--setenv", key, value]
    args += ["sh", "-ec", "mkdir -m700 /home/test /run/test; mkdir -m1777 /tmp/.X11-unix; "
             """mkdir -p /home/test/.config/kuwai; echo '{"focusZoom":true}' > /home/test/.config/kuwai/settings.json; """
             "Xvfb :99 -screen 0 1100x700x24 -nolisten tcp & sleep .3; exec dbus-run-session -- python /app/probe.py"]
    run = subprocess.run(args, capture_output=True, text=True, timeout=25)
    assert run.returncode == 0, run.stdout + run.stderr
    assert "Focus zoom active" in run.stdout + run.stderr, run.stdout + run.stderr
