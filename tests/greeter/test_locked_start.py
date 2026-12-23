"""The locked start: greetd's one automatic login opens a session that is locked before anything shows,
and whatever goes wrong ends that session, so the login screen (the default session) takes over."""
import os
import shutil
import signal
import subprocess
import time
import tomllib
from pathlib import Path

import pytest

REPO = Path(__file__).resolve().parents[2]


def stub(folder, name, body):
    exe = folder / name
    exe.write_text("#!/bin/bash\n" + body + "\n")
    exe.chmod(0o755)


def ended(pid):
    try:
        stat = Path(f"/proc/{pid}/stat").read_text()
    except (FileNotFoundError, ProcessLookupError):
        return True
    return stat.rpartition(")")[2].split()[0] == "Z"


def holding(fifo):
    held = []
    for fd in Path("/proc").glob("[0-9]*/fd/*"):
        try:
            if os.readlink(fd).startswith(str(fifo)):
                held.append(fd.parts[2])
        except OSError:
            pass
    return held


@pytest.fixture
def boot(tmp_path):
    tools = tmp_path / "tools"
    tools.mkdir()
    home = tmp_path / "home"
    (home / ".config/kuwai/hypr").mkdir(parents=True)
    (home / ".config/kuwai/hypr/hyprland.lua").write_text("-- kuwai\n")
    runtime = tmp_path / "runtime"
    runtime.mkdir(mode=0o700)
    start = tmp_path / "installed/session-start"
    start.parent.mkdir()
    shutil.copy2(REPO / "greeter/session-start", start)
    trace = tmp_path / "trace"
    env = {"PATH": f"{tools}:/usr/bin:/bin", "HOME": str(home), "XDG_RUNTIME_DIR": str(runtime),
           "TRACE": str(trace), "KUWAI_LOCKED_START_LIMIT": "3", "LANG": "C.UTF-8"}
    stub(tools, "systemd-cat", 'shift 2; if [ $# -gt 0 ]; then exec "$@"; else cat >/dev/null; fi')
    stub(tools, "systemctl", 'echo "systemctl $*" >>"$TRACE"')

    class Boot:
        failed = home / ".local/state/kuwai/locked-start.failed"
        fifo = runtime / "kuwai/locked-start"

        def __init__(self):
            self.env, self.trace, self.tools, self.start = env, trace, tools, start

        def hyprland(self, body):
            stub(tools, "start-hyprland", 'while [ $# -gt 0 ]; do if [ "$1" = --locked-cmd ]; then locker=$2; fi; shift; done\n'
                 'say() { printf "%s\\n" "$1" 1<>"$KUWAI_LOCKED_START"; }\necho up >>"$TRACE"\n' + body)

        def run(self, timeout=15):
            t = time.monotonic()
            r = subprocess.run([str(start), "--locked"], env=env, capture_output=True, text=True, timeout=timeout,
                               stdin=subprocess.DEVNULL)
            self.took = time.monotonic() - t
            return r

        def lines(self):
            return trace.read_text().splitlines() if trace.exists() else []

    return Boot()


def test_a_locked_session_lives_until_it_ends_and_leaves_no_failure(boot):
    boot.hyprland('sh -c "$locker"; say secure; sleep 0.3; say unlocked; sleep 1.2; echo ended >>"$TRACE"')
    r = boot.run()
    assert r.returncode == 0, r.stderr
    assert boot.lines() == ["up", "ended"]
    assert not boot.failed.exists()
    assert not boot.fifo.exists()
    assert not holding(boot.fifo)


def test_hyprland_is_asked_to_start_locked_with_roots_own_copy_as_the_command(boot):
    boot.hyprland('printf "%s\\n" "$locker" >>"$TRACE"')
    boot.run()
    assert boot.lines()[1] == f"{boot.start} --locker"


def test_no_lock_in_time_ends_the_session_and_the_next_boot_uses_the_login_screen(boot):
    boot.hyprland('sh -c "$locker"; echo $$ >"$XDG_RUNTIME_DIR/pid"; exec sleep 60')
    r = boot.run()
    assert r.returncode == 0
    assert "no lock screen after 3 seconds" in boot.failed.read_text()
    pid = int((Path(boot.env["XDG_RUNTIME_DIR"]) / "pid").read_text())
    with pytest.raises(ProcessLookupError):
        os.kill(pid, 0)
    before = boot.lines()
    r = boot.run()
    assert r.returncode == 0 and "skipped" in r.stderr
    assert boot.lines() == before


def test_a_compositor_that_ignores_term_is_killed(boot):
    boot.hyprland('trap "" TERM; sh -c "$locker"; echo $$ >"$XDG_RUNTIME_DIR/pid"; while :; do sleep 0.2; done')
    boot.run()
    pid = int((Path(boot.env["XDG_RUNTIME_DIR"]) / "pid").read_text())
    with pytest.raises(ProcessLookupError):
        os.kill(pid, 0)


def test_hyprland_that_ends_before_the_lock_counts_as_a_failure(boot):
    boot.hyprland("exit 1")
    boot.run()
    assert "ended before the lock screen was up" in boot.failed.read_text()


@pytest.mark.parametrize("words", ["say lost", 'sh -c "$locker"'])
def test_a_lock_that_cannot_be_kept_up_ends_the_session(boot, words):
    boot.hyprland(f'sh -c "$locker"; say secure; sleep 0.2; {words}; exec sleep 60')
    boot.run()
    assert boot.failed.exists()
    assert boot.took < 8
    assert any("stop kuwai-shell.service" in line for line in boot.lines())


def test_a_later_crash_goes_to_the_login_screen_without_blaming_the_start(boot):
    boot.hyprland('sh -c "$locker"; say secure; say unlocked; sleep 1.5; sh -c "$locker"; exec sleep 60')
    boot.run()
    assert not boot.failed.exists()
    assert boot.took < 10


def test_unlocking_long_after_the_limit_keeps_the_session(boot):
    boot.hyprland('sh -c "$locker"; say secure; sleep 4.5; say unlocked; sleep 2; echo ended >>"$TRACE"')
    r = boot.run()
    assert boot.lines() == ["up", "ended"], r.stderr
    assert "no lock screen" not in r.stderr
    assert not boot.failed.exists()


def test_a_message_that_the_lock_was_lost_means_nothing_once_unlocked(boot):
    boot.hyprland('sh -c "$locker"; say secure; say unlocked; sleep 1.2; say lost; sleep 1; echo ended >>"$TRACE"')
    boot.run()
    assert boot.lines() == ["up", "ended"]


def test_nothing_but_the_lock_screens_own_confirmation_counts(boot):
    boot.hyprland('sh -c "$locker"; say unlocked; say nonsense; exec sleep 60')
    boot.run()
    assert "no lock screen" in boot.failed.read_text()


def test_greetd_stopping_takes_the_session_with_it(boot):
    boot.hyprland('sh -c "$locker"; say secure; echo $$ >"$XDG_RUNTIME_DIR/pid"; exec sleep 60')
    p = subprocess.Popen([str(boot.start), "--locked"], env=boot.env, stdin=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    pidfile = Path(boot.env["XDG_RUNTIME_DIR"]) / "pid"
    for _ in range(50):
        if pidfile.exists() and pidfile.read_text():
            break
        time.sleep(0.1)
    time.sleep(1.2)
    p.send_signal(signal.SIGTERM)
    p.wait(timeout=8)
    assert ended(int(pidfile.read_text()))


def test_the_session_dies_with_its_supervisor(boot):
    boot.hyprland('sh -c "$locker"; say secure; echo $$ >"$XDG_RUNTIME_DIR/pid"; exec sleep 60')
    p = subprocess.Popen([str(boot.start), "--locked"], env=boot.env, stdin=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    pidfile = Path(boot.env["XDG_RUNTIME_DIR"]) / "pid"
    for _ in range(50):
        if pidfile.exists() and pidfile.read_text():
            break
        time.sleep(0.1)
    p.kill()
    p.wait()
    time.sleep(0.5)
    assert ended(int(pidfile.read_text()))


def test_no_kuwai_config_or_an_unwritable_state_never_starts_a_session(boot):
    boot.hyprland("true")
    state = Path(boot.env["HOME"]) / ".local/state"
    state.parent.mkdir(parents=True)
    state.write_text("a file, not a folder")
    assert boot.run().returncode == 0
    state.unlink()
    (Path(boot.env["HOME"]) / ".config/kuwai/hypr/hyprland.lua").unlink()
    assert boot.run().returncode == 0
    assert boot.lines() == []


@pytest.fixture
def root(tmp_path):
    sys = tmp_path / "sys"
    (sys / "etc/greetd").mkdir(parents=True)
    (sys / "etc/passwd").write_text("root:x:0:0::/root:/bin/bash\nme:x:1000:1000::/home/me:/bin/zsh\n"
                                    "nobody:x:65534:65534::/:/usr/bin/nologin\n")
    config = sys / "etc/greetd/config.toml"
    config.write_text('[general]\nsource_profile = false\n\n[terminal]\nvt = 1\n\n[default_session]\n'
                      'command = "/var/lib/kuwai-greeter/compositor-start"\nuser = "greeter"\n')
    code = sys / "var/lib/kuwai-greeter"
    code.mkdir(parents=True)
    shutil.copy2(REPO / "greeter/session-start", code / "session-start")
    for p in [sys, *sys.rglob("*")]:
        p.chmod(p.stat().st_mode & ~0o022)

    class Root:
        base = config.read_text()

        def __init__(self):
            self.sys, self.config, self.code = sys, config, code
            self.pam = sys / "etc/pam.d/kuwai-lock"
            self.dropin = sys / "etc/systemd/system/greetd.service.d/kuwai-locked-start.conf"

        def run(self, *args, user="me"):
            env = {"PATH": "/usr/bin:/bin", "KUWAI_SYSROOT": str(sys), "SUDO_USER": user}
            return subprocess.run([str(REPO / "system/locked-start"), *args, "--trust-clone"], env=env,
                                  capture_output=True, text=True, timeout=10)

    return Root()


def test_on_adds_one_login_per_boot_and_off_puts_the_file_back(root):
    r = root.run("on")
    assert r.returncode == 0, r.stderr
    conf = tomllib.loads(root.config.read_text())
    assert conf["initial_session"] == {"command": "/var/lib/kuwai-greeter/session-start --locked", "user": "me"}
    assert conf["default_session"] == tomllib.loads(root.base)["default_session"]
    assert "pam_gnome_keyring.so" in root.pam.read_text()
    assert root.run("status").stdout == "on\n"
    assert root.run("off").returncode == 0
    assert root.config.read_text() == root.base
    assert not root.pam.exists() and not root.dropin.exists()
    assert root.run("status").stdout == "off\n"


def test_a_first_login_greetd_cannot_start_is_not_tried_again(root):
    root.run("on")
    assert "ExecStopPost=-/usr/bin/touch /run/greetd.run" in root.dropin.read_text()


def refused(root, r, why):
    assert r.returncode == 1 and why in r.stderr, r.stderr
    assert "initial_session" not in root.config.read_text()
    assert not root.pam.exists()


def test_on_refuses_what_it_does_not_know(root):
    refused(root, root.run("on", user="root"), "your own account")
    refused(root, root.run("on", user='x"\ncommand'), "your own account")
    root.config.write_text(root.base + "# mine\n")
    refused(root, root.run("on"), "isn't the one kuwai's login screen wrote")


def test_on_refuses_an_older_login_screen_or_one_an_account_can_change(root):
    start = root.code / "session-start"
    start.chmod(0o777)
    refused(root, root.run("on"), "isn't root's alone")
    start.chmod(0o755)
    start.write_text("#!/bin/sh\n")
    refused(root, root.run("on"), "older than the locked start")


def test_on_refuses_with_other_people_unless_told(root):
    with (root.sys / "etc/passwd").open("a") as f:
        f.write("her:x:1001:1001::/home/her:/bin/bash\n")
    refused(root, root.run("on"), "other people have accounts here")
    assert root.run("on", "--shared").returncode == 0


def test_off_leaves_an_edited_config_alone(root):
    root.run("on")
    root.config.write_text(root.config.read_text() + "# mine\n")
    r = root.run("off")
    assert r.returncode == 1 and "edited since" in r.stderr
    assert root.config.read_text().endswith("# mine\n")


def test_a_clone_is_not_trusted_unasked(root):
    env = {"PATH": "/usr/bin:/bin", "KUWAI_SYSROOT": str(root.sys), "SUDO_USER": "me"}
    r = subprocess.run([str(REPO / "system/locked-start"), "on"], env=env, capture_output=True, text=True, timeout=10)
    assert r.returncode == 1 and "root doesn't install from it" in r.stderr


def test_the_shell_does_not_call_it_an_automatic_login(root):
    root.run("on")
    ns = {"__name__": "account", "__file__": str(REPO / "bin/kuwai-account")}
    exec(compile((REPO / "bin/kuwai-account").read_text(), "kuwai-account", "exec"), ns)
    ns.update(ETC=str(root.sys / "etc"), USER="me")
    assert ns["autologin"]({}) == {"on": False, "where": "locked"}
    root.config.write_text(root.config.read_text().replace("session-start --locked", "session-start"))
    assert ns["autologin"]({})["on"] is True


@pytest.fixture
def helper(tmp_path):
    tools, run = tmp_path / "tools", tmp_path / "run"
    tools.mkdir()
    (run / "kuwai").mkdir(parents=True)
    kuwai = tmp_path / "kuwai"
    (kuwai / "bin").mkdir(parents=True)
    shutil.copy2(REPO / "bin/kuwai-locked-start", kuwai / "bin")
    trace = tmp_path / "trace"
    stub(kuwai / "bin", "kuwai-handoff-log", "true")
    stub(kuwai / "bin", "kuwai-shell", 'echo shell >>"$TRACE"')
    stub(tools, "qs", 'cat "$XDG_RUNTIME_DIR/state" 2>/dev/null')
    stub(tools, "hyprctl", 'cat "$XDG_RUNTIME_DIR/hypr" 2>/dev/null')
    os.mkfifo(run / "kuwai/locked-start")
    env = {"PATH": f"{tools}:/usr/bin:/bin", "HOME": str(tmp_path), "XDG_RUNTIME_DIR": str(run),
           "HYPRLAND_INSTANCE_SIGNATURE": "sig", "TRACE": str(trace)}
    fifo = os.open(run / "kuwai/locked-start", os.O_RDWR | os.O_NONBLOCK)

    class Helper:
        first, flag = run / "kuwai/first-lock-sig", run / "kuwai/locked-sig"
        state, hypr = run / "state", run / "hypr"

        def start(self, *args):
            return subprocess.Popen([str(kuwai / "bin/kuwai-locked-start"), *args], env=env)

        def said(self):
            try:
                return os.read(fifo, 4096).decode().split()
            except BlockingIOError:
                return []

        def ran(self):
            return trace.read_text().split() if trace.exists() else []

        def until(self, fn, seconds=6):
            end = time.monotonic() + seconds
            while not fn() and time.monotonic() < end:
                time.sleep(0.05)
            return fn()

    yield Helper()
    os.close(fifo)


def test_the_first_unlock_needs_both_the_shell_and_the_compositor_to_say_so(helper):
    helper.first.touch()
    helper.hypr.write_text('{"locked": true}')
    later = helper.start("--after", 'echo later >>"$TRACE"')
    p = helper.start("--behind", 'echo behind >>"$TRACE"', "--then", 'echo then >>"$TRACE"')
    assert helper.until(helper.flag.exists), "the flag is what makes the shell lock as it starts"
    helper.state.write_text("locking")
    time.sleep(0.6)
    assert helper.said() == [] and helper.ran() == ["shell"]
    helper.state.write_text("locked")
    assert helper.until(lambda: "behind" in helper.ran())
    assert helper.said() == ["secure"]
    helper.flag.unlink()
    time.sleep(1.2)
    assert helper.said() == [] and helper.first.exists() and "then" not in helper.ran(), "Hyprland still says locked"
    helper.hypr.write_text('{"locked": false}')
    assert p.wait(timeout=5) == 0
    assert later.wait(timeout=5) == 0
    assert helper.said() == ["unlocked"]
    assert sorted(helper.ran()) == ["behind", "later", "shell", "then"]
    assert not helper.first.exists()


def test_the_helper_never_starts_the_shell_unlocked(helper):
    p = helper.start("--then", 'echo then >>"$TRACE"')
    assert p.wait(timeout=5) == 1
    assert helper.ran() == []
