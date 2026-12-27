"""Lock screen, greeter, screensaver, and brightness OSD hardening tests."""
import os
import shutil
import subprocess
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]


def make_stub(path: Path, body: str) -> None:
    path.write_text("#!/bin/sh\n" + body + "\n")
    path.chmod(0o755)


def setup_recover_fixture(tmp_path: Path):
    repo = tmp_path / "repo"
    (repo / "bin").mkdir(parents=True)
    (repo / "lib").mkdir(parents=True)
    shutil.copy2(ROOT / "bin/kuwai-lock-recover", repo / "bin/kuwai-lock-recover")
    shutil.copy2(ROOT / "lib/fallback-lock.sh", repo / "lib/fallback-lock.sh")
    shutil.copy2(ROOT / "lib/hyprlock.conf", repo / "lib/hyprlock.conf")

    trace = tmp_path / "trace"
    make_stub(repo / "bin/kuwai-shell", f'echo "shell-restart" >> "{trace}"')

    tools = tmp_path / "tools"
    tools.mkdir()
    make_stub(tools / "pidof", 'if [ -n "${PIDOF_OUT:-}" ]; then echo "$PIDOF_OUT"; exit 0; fi; exit "${PIDOF_EXIT:-1}"')
    make_stub(tools / "hyprlock", f'echo "hyprlock $*" >> "{trace}"\necho onLockLocked')

    run = tmp_path / "run"
    (run / "kuwai").mkdir(parents=True, mode=0o700)
    home = tmp_path / "home"
    home.mkdir()

    env = {
        "PATH": f"{tools}:/usr/bin:/bin",
        "HOME": str(home),
        "XDG_RUNTIME_DIR": str(run),
        "HYPRLAND_INSTANCE_SIGNATURE": "sig1",
    }
    flag = run / "kuwai/locked-sig1"
    return repo, run, flag, trace, env


def make_fake_proc(tmp_path: Path, pid: int, comm: str, sig: str) -> Path:
    proc = tmp_path / "proc"
    pdir = proc / str(pid)
    pdir.mkdir(parents=True, exist_ok=True)
    (pdir / "comm").write_text(comm + "\n")
    (pdir / "environ").write_bytes(f"HYPRLAND_INSTANCE_SIGNATURE={sig}\0USER=me\0".encode())
    return proc


def test_lock_recover_noop_when_hyprlock_running(tmp_path):
    repo, _, flag, trace, env = setup_recover_fixture(tmp_path)
    proc = make_fake_proc(tmp_path, 4242, "hyprlock", "sig1")
    flag.touch()
    r = subprocess.run(
        [str(repo / "bin/kuwai-lock-recover")],
        env=dict(env, PIDOF_OUT="4242", KUWAI_PROC=str(proc)),
        capture_output=True,
        text=True,
        timeout=5,
    )
    assert r.returncode == 0, r.stderr
    assert not trace.exists()


def test_lock_recover_ignores_hyprlock_from_other_session(tmp_path):
    repo, _, flag, trace, env = setup_recover_fixture(tmp_path)
    proc = make_fake_proc(tmp_path, 4243, "hyprlock", "other-session")
    flag.touch()
    r = subprocess.run(
        [str(repo / "bin/kuwai-lock-recover")],
        env=dict(env, PIDOF_OUT="4243", KUWAI_PROC=str(proc)),
        capture_output=True,
        text=True,
        timeout=5,
    )
    assert r.returncode == 0, r.stderr
    assert trace.read_text().splitlines() == ["shell-restart"]


def test_fallback_lock_pid_rejects_wrong_session_pidfile(tmp_path):
    proc = make_fake_proc(tmp_path, 5151, "hyprlock", "other-session")
    run = tmp_path / "run"
    (run / "kuwai").mkdir(parents=True, mode=0o700)
    (run / "kuwai/hyprlock.pid").write_text("5151\n")
    env = {
        "PATH": "/usr/bin:/bin",
        "HOME": str(tmp_path),
        "XDG_RUNTIME_DIR": str(run),
        "HYPRLAND_INSTANCE_SIGNATURE": "sig1",
        "KUWAI_PROC": str(proc),
    }
    r = subprocess.run(
        ["bash", "-c", '. "$1" && fallback_lock_pid', "bash", str(ROOT / "lib/fallback-lock.sh")],
        env=env,
        capture_output=True,
        text=True,
        timeout=5,
    )
    assert r.returncode != 0


def test_lock_recover_noop_when_unlocked(tmp_path):
    repo, _, _, trace, env = setup_recover_fixture(tmp_path)
    r = subprocess.run([str(repo / "bin/kuwai-lock-recover")], env=env, capture_output=True, text=True, timeout=5)
    assert r.returncode == 0, r.stderr
    assert not trace.exists()


def test_lock_recover_restarts_once_then_falls_back_to_hyprlock(tmp_path):
    repo, run, flag, trace, env = setup_recover_fixture(tmp_path)
    flag.touch()

    r1 = subprocess.run([str(repo / "bin/kuwai-lock-recover")], env=env, capture_output=True, text=True, timeout=5)
    assert r1.returncode == 0, r1.stderr
    assert trace.read_text().splitlines() == ["shell-restart"]
    assert (run / "kuwai/lock-recover").exists()

    r2 = subprocess.run([str(repo / "bin/kuwai-lock-recover")], env=env, capture_output=True, text=True, timeout=5)
    assert r2.returncode == 0, r2.stderr
    for _ in range(40):
        lines = trace.read_text().splitlines()
        if any(line.startswith("hyprlock ") for line in lines):
            break
        time.sleep(0.05)
    assert any(line.startswith("hyprlock ") for line in trace.read_text().splitlines())


def first_lock(run):
    (run / "kuwai/first-lock-sig1").touch()
    os.mkfifo(run / "kuwai/locked-start")
    return os.open(run / "kuwai/locked-start", os.O_RDWR | os.O_NONBLOCK)


def test_the_first_lock_of_a_locked_start_goes_to_the_login_screen_never_to_hyprlock(tmp_path):
    repo, run, flag, trace, env = setup_recover_fixture(tmp_path)
    flag.touch()
    fifo = first_lock(run)
    for _ in range(2):
        subprocess.run([str(repo / "bin/kuwai-lock-recover")], env=env, check=True, timeout=5)
    time.sleep(0.5)
    assert os.read(fifo, 64) == b"lost\n"
    os.close(fifo)
    assert trace.read_text().splitlines() == ["shell-restart"]


def test_a_shell_that_cannot_load_gives_the_first_lock_up_at_once(tmp_path):
    repo, run, flag, trace, env = setup_recover_fixture(tmp_path)
    shutil.copy2(ROOT / "bin/kuwai-shell", repo / "bin/kuwai-shell")
    shutil.copytree(ROOT / "lib", repo / "lib", dirs_exist_ok=True)
    (repo / "shell").mkdir()
    shutil.copy2(ROOT / "shell/qml-cache.sh", repo / "shell/qml-cache.sh")
    make_stub(repo / "bin/kuwai-rescue", "true")
    for name in ("systemctl", "hypridle", "gdbus", "busctl", "notify-send", "qs", "waybar", "hyprctl", "pkill", "systemd-run"):
        make_stub(tmp_path / "tools" / name, "exit 1")
    flag.touch()
    fifo = first_lock(run)
    p = subprocess.Popen([str(repo / "bin/kuwai-shell"), "--broken"], env=env, start_new_session=True,
                         stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    said, end = b"", time.monotonic() + 5
    while not said and time.monotonic() < end:
        try:
            said = os.read(fifo, 64)
        except BlockingIOError:
            time.sleep(0.05)
    time.sleep(0.3)
    os.killpg(p.pid, 9)
    p.wait()
    os.close(fifo)
    assert said == b"lost\n"
    assert not trace.exists()


def test_a_notification_nobody_answers_never_holds_up_the_rescue(tmp_path):
    repo, _, _, _, env = setup_recover_fixture(tmp_path)
    shutil.copy2(ROOT / "bin/kuwai-shell", repo / "bin/kuwai-shell")
    shutil.copytree(ROOT / "lib", repo / "lib", dirs_exist_ok=True)
    (repo / "shell").mkdir()
    shutil.copy2(ROOT / "shell/qml-cache.sh", repo / "shell/qml-cache.sh")
    order = tmp_path / "order"
    make_stub(repo / "bin/kuwai-rescue", f"echo rescue >>{order}")
    for name in ("systemctl", "hypridle", "busctl", "notify-send", "qs", "waybar", "hyprctl", "pkill", "systemd-run"):
        make_stub(tmp_path / "tools" / name, "exit 1")
    make_stub(tmp_path / "tools/pgrep", "exit 1")
    make_stub(tmp_path / "tools/gdbus", "exec sleep 8")
    make_stub(tmp_path / "tools/setsid", f"echo bar >>{order}")
    p = subprocess.Popen([str(repo / "bin/kuwai-shell"), "--broken"], env=env, start_new_session=True,
                         stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    try:
        end = time.monotonic() + 5
        while time.monotonic() < end and not (order.exists() and len(order.read_text().split()) == 2):
            time.sleep(0.05)
        assert sorted(order.read_text().split()) == ["bar", "rescue"]
    finally:
        os.killpg(p.pid, 9)
        p.wait()


def test_the_screen_still_locks_when_idle_without_a_config_of_your_own():
    body = (ROOT / "bin/kuwai-shell").read_text().split("spare_idle() {", 1)[1].split("\n}", 1)[0]
    assert 'hypridle -c "$KUWAI/hypr/hypridle.conf"' in body and (ROOT / "hypr/hypridle.conf").is_file()


def test_greeter_keys_writes_output_name_for_internal_and_external(tmp_path):
    tools = tmp_path / "tools"
    tools.mkdir()
    run = tmp_path / "greeter-run"
    run.mkdir()

    make_stub(
        tools / "hyprctl",
        'printf "Monitor eDP-1 (ID 0):\\n\\tfocused: %s\\nMonitor DP-3 (ID 1):\\n\\tfocused: %s\\n" "$EDP_FOCUSED" "$DP_FOCUSED"',
    )
    make_stub(
        tools / "brightnessctl",
        'if [ "$1" = "-m" ]; then echo "intel_backlight,backlight,55,55%,100"; fi',
    )
    make_stub(
        tools / "ddcutil",
        'case "$1" in detect) printf "Display 1\\n   I2C bus:  /dev/i2c-15\\n   DRM connector: card1-DP-3\\n" ;; *) if [ "$3" = getvcp ]; then echo "VCP 10 C 60 100"; fi ;; esac',
    )

    base_env = {
        "PATH": f"{tools}:/usr/bin:/bin",
        "HOME": str(tmp_path),
        "KUWAI_GREETER_RUN": str(run),
    }

    r_int = subprocess.run(
        [str(ROOT / "greeter/keys"), "brightness", "up"],
        env=dict(base_env, EDP_FOCUSED="yes", DP_FOCUSED="no"),
        capture_output=True,
        text=True,
        timeout=5,
    )
    assert r_int.returncode == 0, r_int.stderr
    assert (run / "brightness").read_text().strip() == "eDP-1 55"

    r_ext = subprocess.run(
        [str(ROOT / "greeter/keys"), "brightness", "up"],
        env=dict(base_env, EDP_FOCUSED="no", DP_FOCUSED="yes"),
        capture_output=True,
        text=True,
        timeout=5,
    )
    assert r_ext.returncode == 0, r_ext.stderr
    assert (run / "brightness").read_text().strip() == "DP-3 65"


def test_lock_greeter_screensaver_and_osd_hardening_invariants():
    shell_qml = (ROOT / "shell/shell.qml").read_text()
    assert "Quickshell.watchFiles = devWatch && !lockMod.locked" in shell_qml
    assert "function onLockedChanged() { syncWatchFiles(); }" in shell_qml

    greeter_qml = (ROOT / "shell/greeter.qml").read_text()
    assert "Quickshell.watchFiles = false" in greeter_qml
    assert "id: lockClaimGuard" in greeter_qml
    assert "screenName: greeterSurface.screen ? greeterSurface.screen.name : \"\"" in greeter_qml

    greeter_lua = (ROOT / "greeter/hyprland.lua").read_text()
    assert "allow_session_lock_restore = true" in greeter_lua
    assert "lockdead_screen_delay = 5000" in greeter_lua

    lock_qml = (ROOT / "shell/modules/lock/Lock.qml").read_text()
    assert "id: claimGuard" in lock_qml
    assert "kuwai-lock-recover" in lock_qml
    assert "signal brightnessUpdate(string output, real value, string error)" in lock_qml
    assert "screenName: lockSurface.screen ? lockSurface.screen.name : \"\"" in lock_qml

    lock_osd = (ROOT / "shell/modules/lock/LockOsd.qml").read_text()
    assert "LockOsdState.matchesScreen(" in lock_osd
    assert "LockOsdState.shouldPollBacklight(" in lock_osd
    assert "LockOsdState.matchesVolumeScreen(" in lock_osd
    assert "kuwai-brightness" not in lock_osd

    saver_qml = (ROOT / "shell/modules/screensaver/Screensaver.qml").read_text()
    assert "if (Saver.locked) { root.forced = false; mediaHold.release(); }" in saver_qml

    osd_qml = (ROOT / "shell/modules/osd/Osd.qml").read_text()
    assert "if (Saver.locked || quietFor(\"controls\")) return;" in osd_qml
    assert "if (Saver.locked && hud.mapped) hud.dismiss();" in osd_qml


def test_confirmed_requires_session_and_readiness(tmp_path):
    repo, run, _, trace, env = setup_recover_fixture(tmp_path)
    proc = make_fake_proc(tmp_path, 5152, "hyprlock", "sig1")
    env["KUWAI_PROC"] = str(proc)
    (run / "kuwai/hyprlock.pid").write_text("5152\n")

    def confirmed():
        return subprocess.run([repo / "bin/kuwai-lock-recover", "--confirmed"], env=env, timeout=5).returncode == 0

    assert not confirmed()
    (run / "kuwai/hyprlock.log").write_text("onLockLocked\n")
    assert confirmed()
    environ = proc / "5152/environ"
    environ.write_bytes(b"OTHER=x\nHYPRLAND_INSTANCE_SIGNATURE=sig1\0")
    assert not confirmed()
    environ.unlink()
    assert not confirmed()
    assert not trace.exists()


def test_fallback_has_no_idle_gap_after_two_hours_or_a_failed_service(tmp_path):
    script = (ROOT / "bin/kuwai-shell").read_text()
    body = script[script.index("spare_idle() {"):script.index("WATCH=")]
    config = tmp_path / ".config/hypr/hypridle.conf"
    config.parent.mkdir(parents=True)
    config.touch()
    make_stub(tmp_path / "systemctl", "exit 1")
    make_stub(tmp_path / "hypridle", 'echo "$@" > "$HOME/started"')
    subprocess.run(["bash", "-c", body + "\ninside_unit() { return 0; }\nspare_idle; wait"],
                   env={"HOME": str(tmp_path), "KUWAI": str(ROOT), "PATH": f"{tmp_path}:/usr/bin"}, timeout=5)
    assert (tmp_path / "started").read_text().strip() == f"-c {ROOT}/hypr/hypridle.conf"
    assert "seq 3600" not in script.split("WATCH=", 1)[1].split("relock()", 1)[0]
