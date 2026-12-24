import os
from pathlib import Path
import shutil
import subprocess

import pytest

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
APPS = {
    "alpha-notes": "[Desktop Entry]\nType=Application\nName=Alpha Notes\nGenericName=Text editor\nExec=true\n",
    "beta-paint": "[Desktop Entry]\nType=Application\nName=Beta Paint\nGenericName=Image editor\nExec=true\n",
}


def private_desktop(tmp_path, scene, probe, timeout=110):
    """Run `probe` against `scene` in a sandbox with its own X server, bus, home
    and process space: nothing reaches the owner's session."""
    for program in ("bwrap", "Xvfb", "dbus-run-session", "qs"):
        if not shutil.which(program):
            pytest.skip(f"{program} unavailable")
    gi = pytest.importorskip("gi")
    try:
        gi.require_version("Atspi", "2.0")
    except ValueError:
        pytest.skip("AT-SPI unavailable")
    shell = shutil.copytree(ROOT / "shell", tmp_path / "shell")
    shutil.copyfile(HERE / scene, shell / scene)
    apps = tmp_path / "applications"
    apps.mkdir()
    for name, entry in APPS.items():
        (apps / f"{name}.desktop").write_text(entry)
    passwd = tmp_path / "passwd"
    passwd.write_text(f"tester:x:{os.getuid()}:{os.getgid()}::/home/test:/bin/sh\n")
    args = [
        "bwrap", "--unshare-all", "--die-with-parent", "--new-session", "--clearenv",
        "--ro-bind", "/usr", "/usr", "--symlink", "usr/bin", "/bin",
        "--symlink", "usr/lib", "/lib", "--symlink", "usr/lib", "/lib64",
        "--dir", "/etc", "--ro-bind", "/etc/fonts", "/etc/fonts",
        "--ro-bind", str(passwd), "/etc/passwd", "--dir", "/etc/dbus-1",
        "--proc", "/proc", "--dev", "/dev", "--tmpfs", "/run", "--tmpfs", "/tmp",
        "--tmpfs", "/home", "--ro-bind", str(shell), "/app/shell", "--symlink", "../shell", "/app/qml/qs",
        "--ro-bind", str(apps), "/app/applications",
        "--ro-bind", str(HERE / probe), "/app/probe.py", "--chdir", "/app",
    ]
    env = dict(PATH="/usr/bin:/bin", HOME="/home/test", LANG="C.UTF-8", XDG_RUNTIME_DIR="/run/test",
               XDG_DATA_DIRS="/home/test/share", QT_LINUX_ACCESSIBILITY_ALWAYS_ON="1", ACCESSIBILITY_ENABLED="1",
               QT_QPA_PLATFORM="xcb", __EGL_VENDOR_LIBRARY_FILENAMES="/usr/share/glvnd/egl_vendor.d/50_mesa.json",
               __GLX_VENDOR_LIBRARY_NAME="mesa", LIBGL_ALWAYS_SOFTWARE="true",
               DISPLAY=":99", QT_QUICK_BACKEND="software", KUWAI_ROOT="/app", KUWAI_REDUCE_MOTION="1", QML_IMPORT_PATH="/app/qml")
    for key, value in env.items():
        args += ["--setenv", key, value]
    args += ["sh", "-ec", "mkdir -m700 /home/test /run/test; mkdir -m1777 /tmp/.X11-unix; "
             """mkdir -p /home/test/.config/kuwai /home/test/.local/share; echo '{"focusZoom":true}' > /home/test/.config/kuwai/settings.json; """
             "cp -r /app/applications /home/test/.local/share/applications; mkdir /home/test/share; "
             'for d in /usr/share/*; do [ "${d##*/}" = applications ] || ln -s "$d" /home/test/share/; done; '
             "Xvfb :99 -screen 0 1100x700x24 -nolisten tcp & sleep .3; exec dbus-run-session -- python /app/probe.py"]
    run = subprocess.run(args, capture_output=True, text=True, timeout=timeout)
    return run.returncode, run.stdout + run.stderr


def test_assistive_actions_in_private_desktop(tmp_path):
    code, log = private_desktop(tmp_path, "access.qml", "access_probe.py")
    assert code == 0, log
    assert "Focus zoom active" in log, log


def test_launcher_speaks_and_returns_focus_in_private_desktop(tmp_path):
    """The launcher as a screen reader meets it: the field describes the chosen
    row and its place and an empty list says so. In what's running, Enter opens a
    row and only a second one stops it, an app with a window asks first, a locked
    row says why, and Esc and Cancel bring the keyboard back one step."""
    code, log = private_desktop(tmp_path, "launcher-access.qml", "launcher_access_probe.py", timeout=110)
    assert code == 0 and "LAUNCHER_ACCESS_OK" in log, log
