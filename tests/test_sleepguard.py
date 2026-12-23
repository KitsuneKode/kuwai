"""kuwai-sleepguard: sleep waits for a confirmed lock, never lets go of it unlocked, locks again on waking and says so, and runs as its own unit."""
import json
import re
import subprocess
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]


def run(tmp_path, lock_ok, events, fail_first=""):
    bin_ = tmp_path / "bin"
    bin_.mkdir(exist_ok=True)
    log = tmp_path / "log"
    def stub(name, body):
        (bin_ / name).write_text("#!/bin/bash\n" + body)
        (bin_ / name).chmod(0o755)
    stub("systemd-inhibit", f"""
echo hold >> {log}
while [[ $1 == --* ]]; do shift; done
{fail_first}
trap 'echo release >> {log}; kill "$s"; exit 0' TERM
"$@" & s=$!
wait
""")
    stub("busctl", 'echo "t 2000000"\n')
    stub("systemctl", 'echo WAYLAND_DISPLAY=wayland-test\n')
    stub("notify-send", f'echo "tell ${{@: -2:1}} · ${{@: -1}}" >> {log}\n')
    stub("gdbus", "".join(
        f'sleep {d}; {"touch " + str(tmp_path / "woke") + "; " if v == "false" else ""}'
        f'echo "/org/freedesktop/login1: org.freedesktop.login1.Manager.PrepareForSleep ({v},)"\n'
        for d, v in events) + "sleep 0.5\n")
    stub("kuwai", f'n=$(( $(cat {tmp_path}/n 2>/dev/null || echo 0) + 1 )); echo $n > {tmp_path}/n; echo "lock $n" >> {log}; {lock_ok}\n')
    env = {"HOME": str(tmp_path), "XDG_RUNTIME_DIR": str(tmp_path), "PATH": f"{bin_}:/usr/bin:/bin"}
    p = subprocess.run([str(ROOT / "bin/kuwai-sleepguard"), str(bin_ / "kuwai")], env=env, capture_output=True, text=True, timeout=30)
    return p.returncode, log.read_text().split("\n")[:-1]


def test_released_only_after_the_lock_is_confirmed_then_held_again(tmp_path):
    code, log = run(tmp_path, "[ $n -ge 3 ]", [(0.3, "true"), (0.3, "false")])
    assert log[:5] == ["hold", "lock 1", "lock 2", "lock 3", "release"]
    assert log[5] == "hold"
    assert log[-1] == "release"
    assert not any(l.startswith("tell") for l in log)
    assert code == 1


def test_a_lock_that_never_comes_keeps_the_hold_and_says_so_on_waking(tmp_path):
    code, log = run(tmp_path, "false", [(0.3, "true"), (2.5, "false")])
    assert log[0] == "hold"
    assert log.count("hold") == 1, "the hold is never let go before a lock, so it is never taken again"
    assert log.count("release") == 1 and log[-1] == "release", "let go only when the guard itself stops"
    tells = [l for l in log if l.startswith("tell")]
    assert len(tells) == 1 and "wasn’t locked before sleep" in tells[0] and "Super+L" in tells[0]
    assert sum(1 for l in log if l.startswith("lock")) >= 6, "it kept trying before sleep and again after waking"


def test_a_lock_that_comes_only_after_waking_is_taken_and_reported(tmp_path):
    woke = tmp_path / "woke"
    code, log = run(tmp_path, f"[ -e {woke} ]", [(0.3, "true"), (2.5, "false")])
    tells = [l for l in log if l.startswith("tell")]
    assert len(tells) == 1 and "locked now" in tells[0]
    assert log.index(tells[0]) > max(i for i, l in enumerate(log) if l.startswith("lock"))
    assert log.count("release") == 1 and log[-1] == "release"


def test_the_guard_is_its_own_unit_outside_the_shell():
    unit = (ROOT / "systemd/kuwai-sleepguard.service").read_text()
    assert re.search(r"^Restart=always$", unit, re.M)
    assert re.search(r"^StartLimitIntervalSec=0$", unit, re.M)
    assert "kuwai-sleepguard" in unit and "PartOf=graphical-session.target" in unit
    units = re.search(r"^UNITS=\((.*)\)$", (ROOT / "install.sh").read_text(), re.M).group(1).split()
    assert "kuwai-sleepguard.service" in units
    assert "kuwai-sleepguard.service" in (ROOT / "bin/kuwai-shell").read_text()
    assert "kuwai-sleepguard.service" in (ROOT / "migrations/0008-sleepguard-unit.sh").read_text()
    stop = re.search(r"^    stop\)(.*?);;", (ROOT / "bin/kuwai-ctl").read_text(), re.M | re.S).group(1)
    assert "sleepguard" not in stop, "kuwai stop leaves the guard running"


def test_a_wake_asks_once_for_the_tray_icons_back(tmp_path):
    bin_ = tmp_path / "bin"
    bin_.mkdir()
    marks = tmp_path / "tray"
    (bin_ / "kuwai-tray-recover").write_text(f'#!/bin/bash\necho "$*" >> {marks}\n')
    (bin_ / "kuwai-tray-recover").chmod(0o755)
    run(tmp_path, "true", [(0.3, "true"), (0.3, "false")])
    for _ in range(50):
        if marks.exists():
            break
        time.sleep(0.05)
    assert marks.read_text().splitlines() == ["--settle 3"], "one pass after the wake, none before sleep"


def test_manual_sleep_requires_lock_confirmation(tmp_path):
    cli = tmp_path / "kuwai"
    cli.write_bytes((ROOT / "bin/kuwai").read_bytes())
    cli.chmod(0o755)
    helper = tmp_path / "kuwai-sleep"
    helper.write_bytes((ROOT / "bin/kuwai-sleep").read_bytes())
    helper.chmod(0o755)
    for name, body in [("kuwai-ctl", 'exit "$LOCK_RESULT"'), ("systemctl", "exit 0")]:
        stub = tmp_path / name
        stub.write_text('#!/bin/sh\necho "$*" >> "$HOME/log"\n' + body + '\n')
        stub.chmod(0o755)
    probe = tmp_path / "busctl"
    probe.write_text("#!/bin/sh\necho '{\"data\":[[]]}'\n")
    probe.chmod(0o755)
    log = tmp_path / "log"
    for status in ("1", "0"):
        log.write_text("")
        env = {"HOME": str(tmp_path), "PATH": f"{tmp_path}:/usr/bin:/bin", "LOCK_RESULT": status}
        result = subprocess.run([cli, "sleep"], env=env, capture_output=True, text=True, timeout=10)
        calls = log.read_text().splitlines()
        if status == "1":
            assert calls == ["lock --wait"]
            assert result.returncode != 0 and "lock" in result.stderr.lower()
        else:
            assert result.returncode == 0
            assert calls in (["lock --wait", "suspend"], ["lock --wait", "sleep"])

def test_inhibitor_crash_degrades_then_reacquires(tmp_path):
    health = tmp_path / "kuwai/sleepguard-health.json"
    first = f"""
if [[ ! -e {tmp_path}/attempt ]]; then
    touch {tmp_path}/attempt
    echo ready
    sleep 0.2
    exit 1
fi
cp {health} {tmp_path}/after
"""
    _, log = run(tmp_path, f"cp {health} {tmp_path}/recovered", [(1.8, "true")], first)
    assert log[:2] == ["hold", "hold"]
    assert json.loads((tmp_path / "after").read_text()) == {"status": "degraded", "held": False}
    assert json.loads((tmp_path / "recovered").read_text())["held"] is True


def test_inhibitor_failure_before_ready_never_reports_held(tmp_path):
    health = tmp_path / "kuwai/sleepguard-health.json"
    _, log = run(tmp_path, f"cp {health} {tmp_path}/failed", [(0.3, "true")], "exit 1")
    assert log.count("hold") == 1
    assert json.loads((tmp_path / "failed").read_text())["status"] == "degraded"


def test_sleep_blockers_before_and_after_lock(tmp_path):
    import json
    import os
    import runpy
    from unittest.mock import patch
    run = runpy.run_path(str(ROOT / "bin/kuwai-sleep"))["run"]
    guard = ["sleep", "kuwai", "Lock", "delay", os.getuid(), 5]
    t3 = ["sleep", "T3 Code", "Agents are working", "block", os.getuid(), 42]
    updates = ["sleep:idle:shutdown", "kuwai", "Installing updates", "block", os.getuid(), 8]
    def check(before, after, args, ok, force=False, locked=True):
        calls = []
        readings = iter((before, after))
        def fake(cmd, **kw):
            if cmd[0] == "busctl":
                return subprocess.CompletedProcess(cmd, 0, stdout=json.dumps({"data": [next(readings)]}))
            calls.append(cmd)
            return subprocess.CompletedProcess(cmd, 0)
        with patch("subprocess.run", fake):
            assert (run(args) == 0) == ok
        assert any(c[1:] == ["lock","--wait"] for c in calls) == locked
        assert any(c[0] == "systemctl" for c in calls) == ok
        assert any("--check-inhibitors=no" in c for c in calls) == force
    override = ["--pause-agents", "42"]
    check([guard], [guard], [], True)
    check([t3], [], [], False, locked=False)
    check([t3], [t3], ["--idle"], False)
    check([t3], [t3,guard], override, True, force=True)
    check([t3], [guard], override, True)
    check([t3], [updates,t3], override, False)
    check([t3], [t3[:-1]+[43]], override, False)
    check([t3[:-2]+[os.getuid()+1,42]], [], override, False, locked=False)
    check([updates,t3], [], override, False, locked=False)


def _sleep_tool(answers, rows, calls):
    import json
    import runpy
    from unittest.mock import patch
    run = runpy.run_path(str(ROOT / "bin/kuwai-sleep"))["run"]

    def fake(cmd, **kw):
        if cmd[0] != "busctl":
            calls.append([str(c) for c in cmd])
            return subprocess.CompletedProcess(cmd, 0)
        if cmd[-1] == "ListInhibitors":
            return subprocess.CompletedProcess(cmd, 0, stdout=json.dumps({"data": [rows]}))
        if answers is None:
            raise subprocess.CalledProcessError(1, cmd)
        return subprocess.CompletedProcess(cmd, 0, stdout=json.dumps({"data": [answers[cmd[-1]]]}))
    return run, patch("subprocess.run", fake)


def test_what_the_lock_screen_is_told_names_nobody(capsys):
    import json
    import os
    can = {"CanSuspend": "yes", "CanHibernate": "na", "CanReboot": "yes", "CanPowerOff": "challenge"}
    t3 = ["sleep", "T3 Code", "Agents are working", "block", os.getuid(), 42]
    updates = ["sleep:idle:shutdown", "kuwai", "Installing updates", "block", os.getuid(), 8]
    film = ["sleep:shutdown", "Secret Film Editor", "Rendering merger.mov", "block", os.getuid(), 9]
    for rows, sleep, end, ticket in (([], "ready", "ready", ""), ([t3], "agents", "ready", "42"),
                                     ([updates, t3], "updates", "updates", ""), ([film], "blocked", "blocked", "")):
        calls = []
        run, patched = _sleep_tool(can, rows, calls)
        with patched:
            assert run(["can"]) == 0
        said = capsys.readouterr().out
        doc = json.loads(said)
        assert doc == {"can": {"sleep": "yes", "hibernate": "na", "reboot": "yes", "poweroff": "challenge"},
                       "sleep": sleep, "end": end, "ticket": ticket}
        assert "Secret" not in said and "merger" not in said and "T3" not in said
        assert calls == []


def test_no_answer_from_the_system_is_unknown_not_an_error(capsys):
    import json
    run, patched = _sleep_tool(None, [], [])
    with patched:
        assert run(["can"]) == 0
    assert json.loads(capsys.readouterr().out)["can"] == {}


def test_hibernate_locks_first_and_keeps_the_same_guards():
    import os
    t3 = ["sleep", "T3 Code", "Agents are working", "block", os.getuid(), 42]
    for rows, args, ok in (([], ["hibernate"], True), ([t3], ["hibernate"], False), ([t3], ["hibernate", "--pause-agents", "42"], True)):
        calls = []
        run, patched = _sleep_tool({}, rows, calls)
        with patched:
            assert (run(args) == 0) == ok
        if ok:
            assert calls[0][1:] == ["lock", "--wait"]
            assert calls[-1][-1] == "hibernate"
        else:
            assert calls == []
