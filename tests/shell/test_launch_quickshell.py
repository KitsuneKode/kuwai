"""Apps.launch (shell/services/Apps.qml) in a real Quickshell, with real desktop entries.

A DesktopEntry's `command` is a QML list, not a JS Array (Array.isArray is
false). On 1 Dec 2026 cleanExecArgs dropped every such list, so nothing opened
from the launcher, and bun's plain-array tests stayed green. This runs the real
Apps.qml on entries Quickshell itself read from .desktop files, with
systemd-run replaced by a stub that records what it was asked to run. It runs
offscreen in the same bwrap sandbox as test_tr_quickshell.py (no host bus,
home or network), so nothing of the session is touched.
"""
import json
import shutil
import subprocess
import tempfile
import threading
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[2]
NEEDS = ("qs", "bwrap", "dbus-run-session")
pytestmark = pytest.mark.skipif(any(shutil.which(b) is None for b in NEEDS), reason="needs qs, bwrap and dbus-run-session")

ENTRIES = {
    "kuwai-probe-plain": "Name=Probe Plain\nExec=/usr/bin/true\n",
    "kuwai-probe-codes": "Name=Probe Codes\nExec=/usr/bin/true --name %c %U\nPath=/nowhere/at/all\n",
    "kuwai-probe-env": "Name=Probe Env\nExec=FOO=1 /usr/bin/true %F\n",
    "kuwai-probe-missing": "Name=Probe Missing\nExec=/usr/bin/kuwai-no-such-app\n",
    "kuwai-probe-tray": "Name=Probe Tray\nExec=/usr/bin/true --tray\n",
}

STUB_RUN = r"""#!/bin/sh
f=$(mktemp /out/runs/run.XXXXXX)
for a in "$@"; do printf '%s\n' "$a"; done > "$f"
while [ $# -gt 0 ] && [ "$1" != "--" ]; do shift; done
shift
[ "$1" = env ] && { shift; while [ $# -gt 0 ] && case $1 in *=*) true;; *) false;; esac; do shift; done; }
command -v "$1" >/dev/null || exit 1
"""

PROBE = """import QtQuick
import Quickshell
import qs.services

ShellRoot {
    Timer {
        interval: 200; running: true; repeat: true
        onTriggered: {
            const ids = %s;
            const es = ids.map(i => DesktopEntries.byId(i));
            if (es.some(e => !e)) return;
            running = false;
            es.forEach(e => Apps.launch(e));
            done.start();
        }
    }
    Timer { id: done; interval: 3500; onTriggered: { console.log("LAUNCH_DONE"); Qt.quit(); } }
}
"""

SERVICES = {
    "Tray": 'readonly property var items: [{ id: "kuwai-probe-tray", title: "Probe Tray", activate: function() { console.log("TRAY_ACTIVATED"); } }]',
    "Moments": 'function show(m, ms) { console.log("MOMENT " + JSON.stringify(m)); } function failed(f) { show(f); }',
}


def launch_all(out_dir: Path) -> dict:
    with tempfile.TemporaryDirectory(prefix="kuwai-launch-") as private:
        private = Path(private)
        app, home = private / "app", private / "home"
        apps = home / "data/applications"
        apps.mkdir(parents=True)
        for name, body in ENTRIES.items():
            (apps / f"{name}.desktop").write_text("[Desktop Entry]\nType=Application\n" + body)
        (app / "shell").mkdir(parents=True)
        shutil.copytree(ROOT / "shell/config", app / "shell/config")
        services = app / "shell/services"
        services.mkdir()
        for name in ("Apps.qml", "appmatch.mjs", "appsLaunch.mjs"):
            shutil.copy(ROOT / "shell/services" / name, services / name)
        for name, body in SERVICES.items():
            (services / f"{name}.qml").write_text(f"pragma Singleton\nimport Quickshell\nSingleton {{ {body} }}\n")
        (app / "shell/launch-probe.qml").write_text(PROBE % json.dumps(list(ENTRIES)))
        helpers = app / "bin"
        helpers.mkdir()
        (helpers / "systemd-run").write_text(STUB_RUN)
        (helpers / "systemd-run").chmod(0o755)
        (out_dir / "runs").mkdir()
        command = ["bwrap", "--unshare-all", "--die-with-parent", "--new-session",
                   "--ro-bind", "/usr", "/usr", "--symlink", "usr/bin", "/bin",
                   "--symlink", "usr/lib", "/lib", "--symlink", "usr/lib", "/lib64",
                   "--dir", "/etc", "--ro-bind", "/etc/fonts", "/etc/fonts", "--dir", "/etc/dbus-1",
                   "--proc", "/proc", "--dev", "/dev", "--tmpfs", "/run", "--tmpfs", "/tmp",
                   "--dir", "/home", "--bind", str(home), "/home/test",
                   "--ro-bind", str(app), "/app", "--bind", str(out_dir), "/out", "--chdir", "/app"]
        env = {"PATH": "/app/bin:/usr/bin:/bin", "HOME": "/home/test", "USER": "test", "XDG_RUNTIME_DIR": "/run/test",
               "XDG_CONFIG_HOME": "/home/test/config", "XDG_STATE_HOME": "/home/test/state",
               "XDG_CACHE_HOME": "/home/test/cache", "XDG_DATA_HOME": "/home/test/data",
               "XDG_DATA_DIRS": "/home/test/none", "LANG": "C.UTF-8",
               "QT_QPA_PLATFORM": "offscreen", "QT_QUICK_BACKEND": "software", "QSG_RENDER_LOOP": "basic",
               "KUWAI_ROOT": "/app", "KUWAI_SHELL_UNIT": "1", "KUWAI_DRYRUN": "1"}
        for k, v in env.items():
            command += ["--setenv", k, v]
        command += ["/usr/bin/sh", "-c", "mkdir -p /run/test; chmod 700 /run/test; exec dbus-run-session -- qs -p /app/shell/launch-probe.qml"]
        proc = subprocess.Popen(command, env={"PATH": "/usr/bin:/bin"}, stdout=subprocess.PIPE,
                                stderr=subprocess.STDOUT, text=True, start_new_session=True)
        lines = []
        timer = threading.Timer(30, proc.kill)
        timer.start()
        try:
            for line in proc.stdout:
                lines.append(line)
                if "LAUNCH_DONE" in line:
                    break
        finally:
            timer.cancel()
            proc.kill()
            proc.wait()
    log = "".join(lines)
    (out_dir / "runtime.log").write_text(log)
    assert "LAUNCH_DONE" in log, "the probe never finished:\n" + log[-3000:]
    runs = [p.read_text().splitlines() for p in sorted((out_dir / "runs").iterdir())]
    moments = [json.loads(line.split("MOMENT ", 1)[1]) for line in log.splitlines() if "MOMENT " in line]
    return {"runs": runs, "moments": moments, "log": log}


@pytest.fixture(scope="module")
def result(tmp_path_factory):
    return launch_all(tmp_path_factory.mktemp("launch"))


def app_of(argv):
    return argv[argv.index("--") + 1:]


def run_for(result, tail):
    found = [r for r in result["runs"] if app_of(r) == tail]
    assert found, f"never ran {tail}: {[app_of(r) for r in result['runs']]}\n" + result["log"][-2000:]
    return found[0]


def test_a_desktop_entry_opens_through_systemd_run(result):
    argv = run_for(result, ["/usr/bin/true"])
    assert argv[0] == "--user"
    assert "--property=Type=exec" in argv
    assert "--property=WorkingDirectory=/home/test" in argv


def test_field_codes_and_a_missing_path(result):
    argv = run_for(result, ["/usr/bin/true", "--name"])
    assert not any("%" in a for a in app_of(argv))
    assert "--property=WorkingDirectory=-/nowhere/at/all" in argv


def test_leading_assignments_go_through_env(result):
    run_for(result, ["env", "FOO=1", "/usr/bin/true"])


def test_an_app_that_cannot_start_says_so(result):
    run_for(result, ["/usr/bin/kuwai-no-such-app"])
    labels = [m["label"] for m in result["moments"]]
    assert "Couldn’t open Probe Missing" in labels
    assert len(labels) == 1, labels
    told = result["moments"][0]
    assert told["still"] and told["act"][0] == "Try again"


def test_a_tray_item_that_brings_no_window_back_falls_back_to_opening(result):
    assert "TRAY_ACTIVATED" in result["log"]
    run_for(result, ["/usr/bin/true", "--tray"])
