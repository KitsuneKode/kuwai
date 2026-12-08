"""Night Shift's switch works when the schedule is off: it starts hyprsunset itself.

The switch spoke to hyprsunset over hyprctl, but only the night_light schedule
started the daemon; with the schedule off the switch did nothing and said it
was on. Now a warm setting starts hyprsunset.service and retries, and a failure
puts the switch back to off. The same script carries the Dim level (gamma), and
turning both off never starts the daemon just to say identity.
"""
import re
import subprocess
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
SRC = (ROOT / "shell/services/Display.qml").read_text()
DIM = (ROOT / "shell/services/screenDim.mjs").read_text()


def script():
    assert "warm.command = ScreenDim.argv(" in SRC, "the warm command is screenDim.mjs's script with the values as arguments"
    m = re.search(r"export const SCRIPT = ((?:'[^']*'\s*\+?\s*)+);", DIM)
    assert m
    return "".join(re.findall(r"'([^']*)'", m.group(1)))


def run(tmp_path, daemon_starts, args=("4200", "100", "0")):
    bin_ = tmp_path / "bin"
    bin_.mkdir(exist_ok=True)
    sock = tmp_path / "up"
    log = tmp_path / "log"
    (bin_ / "hyprctl").write_text(f'#!/bin/sh\necho "hyprctl $*" >> {log}\n[ -e {sock} ]\n')
    (bin_ / "systemctl").write_text(f'#!/bin/sh\necho "systemctl $*" >> {log}\n' + (f"touch {sock}\n" if daemon_starts else "exit 1\n"))
    (bin_ / "sleep").write_text("#!/bin/sh\n")
    for f in bin_.iterdir():
        f.chmod(0o755)
    r = subprocess.run(["sh", "-c", script(), "sh", *args], env={"PATH": f"{bin_}:/usr/bin:/bin"}, timeout=20)
    return r.returncode, log.read_text()


def test_it_starts_hyprsunset_when_it_isnt_running(tmp_path):
    rc, log = run(tmp_path, daemon_starts=True)
    assert rc == 0
    assert "systemctl --user start hyprsunset.service" in log
    assert log.strip().splitlines()[-2:] == ["hyprctl hyprsunset temperature 4200", "hyprctl hyprsunset gamma 100"]


def test_dim_alone_sets_gamma_and_never_identity(tmp_path):
    rc, log = run(tmp_path, daemon_starts=True, args=("6500", "70", "0"))
    assert rc == 0
    assert log.strip().splitlines()[-2:] == ["hyprctl hyprsunset temperature 6500", "hyprctl hyprsunset gamma 70"]
    assert "identity" not in log


def test_both_off_says_identity_and_never_starts_the_daemon(tmp_path):
    (tmp_path / "up").touch()
    rc, log = run(tmp_path, daemon_starts=True, args=("6500", "100", "1"))
    assert rc == 0
    assert log.strip().splitlines()[-1] == "hyprctl hyprsunset identity"
    (tmp_path / "up").unlink()
    (tmp_path / "log").unlink()
    rc, log = run(tmp_path, daemon_starts=True, args=("6500", "100", "1"))
    assert rc == 0
    assert "systemctl" not in log


def test_a_failure_is_reported_so_the_switch_goes_back_to_off(tmp_path):
    rc, _ = run(tmp_path, daemon_starts=False)
    assert rc != 0
    assert "onExited: code => { if (code !== 0 && warm.at === root.warmGen && root.nightOn) root.temperature = 6500; }" in SRC, "only the latest request may reset the switch"
