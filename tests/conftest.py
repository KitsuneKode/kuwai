"""Throwaway OpenPGP keys for the release tests, in a GNUPGHOME of their own (never yours).

Every run also gets a temporary folder of its own (TMPDIR for the tests and what they start), which
goes when the run ends, fails, is interrupted, or is stopped with SIGTERM (KUWAI_TEST_KEEP_FAILED=1
keeps a failed run's folder for a day, to read its files). Leftovers of runs that were killed outright are reaped when the next run
starts: their folders, their gpg-agents, and the agents' socket folders."""
import atexit
import ctypes
import functools
import os
import shutil
import signal
import subprocess
import sys
import tempfile
import time
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[1]
VERIFY = ROOT / "bin/kuwai-verify"
sys.path.insert(0, str(Path(__file__).resolve().parent / "helpers"))
sys.path.insert(1, str(ROOT / "lib"))
import kuwai_undo  # noqa: E402
import leftovers  # noqa: E402

RUN_PREFIX = "kuwai-pytest-"
GNUPG_PREFIX = "kuwai-test-gnupg-"
FAILED_KEEP_S = 24 * 3600
_run = {"dir": None, "failed": False}


def _end_run():
    d = _run["dir"]
    _run["dir"] = None
    if not d:
        return
    if _run["tmpdir"] is None:
        os.environ.pop("TMPDIR", None)
    else:
        os.environ["TMPDIR"] = _run["tmpdir"]
    tempfile.tempdir = None
    leftovers.stop_gnupg_homes(d, GNUPG_PREFIX)
    if _run["failed"] and os.environ.get("KUWAI_TEST_KEEP_FAILED") == "1":
        (Path(d) / leftovers.FAILED).touch()
        sys.stderr.write(f"kuwai tests: this failed run's files are kept in {d} (removed by a run a day from now)\n")
    elif not leftovers.remove_tree(d):
        sys.stderr.write(f"kuwai tests: could not remove {d}; remove it by hand\n")


def _on_term(signum, frame):
    signal.signal(signal.SIGTERM, signal.SIG_DFL)
    raise KeyboardInterrupt("SIGTERM")


LIVE_SESSION_VARS = ("HYPRLAND_INSTANCE_SIGNATURE", "WAYLAND_DISPLAY", "DISPLAY", "SWAYSOCK", "NIRI_SOCKET",
                     "YDOTOOL_SOCKET", "KUWAI_HANDOFF_ID", "KUWAI_ENV_STAMP", "NOTIFY_SOCKET", "INVOCATION_ID",
                     "JOURNAL_STREAM", "SYSTEMD_EXEC_PID", "MANAGERPID")


PR_SET_NO_NEW_PRIVS = 38


def never_root():
    """No test, and nothing it starts, can gain rights: sudo and pkexec then stop before they ask the owner
    for a password. Three passwords not given lock the owner's account for ten minutes."""
    if ctypes.CDLL(None, use_errno=True).prctl(PR_SET_NO_NEW_PRIVS, 1, 0, 0, 0):
        raise pytest.UsageError("refusing to run: couldn't keep the tests from asking for root (no_new_privs)")


def keep_buses_dead():
    """A test that builds its own environment leaves the bus addresses out, and systemctl then finds the real
    system bus and asks the owner for a password. What a test starts gets them, unless the test names its own."""
    start = subprocess.Popen.__init__
    dead = {k: os.environ[k] for k in ("DBUS_SYSTEM_BUS_ADDRESS", "DBUS_SESSION_BUS_ADDRESS")}

    @functools.wraps(start)
    def init(self, *args, **kw):
        if kw.get("env") is not None:
            kw["env"] = {**dead, **kw["env"]}
        start(self, *args, **kw)

    subprocess.Popen.__init__ = init


def isolate_from_the_live_session(run_dir):
    """Every test, and everything it starts, gets a runtime folder of its own and bus addresses that lead
    nowhere. A helper a test forgot to fake then fails instead of reaching the owner's user manager
    (systemctl --user, dbus-update-activation-environment), session or system bus (notify-send, busctl,
    loginctl), compositor (hyprctl) or shell (qs ipc)."""
    runtime = os.path.join(run_dir, "runtime")
    os.makedirs(runtime, mode=0o700, exist_ok=True)
    for name in LIVE_SESSION_VARS:
        os.environ.pop(name, None)
    os.environ["XDG_RUNTIME_DIR"] = runtime
    os.environ["KUWAI_APP_RELOAD"] = "0"
    os.environ["DBUS_SESSION_BUS_ADDRESS"] = f"unix:path={runtime}/bus"
    os.environ["DBUS_SYSTEM_BUS_ADDRESS"] = f"unix:path={runtime}/system_bus_socket"
    for probe in (["systemctl", "--user", "show-environment"], ["busctl", "--user", "status"], ["busctl", "status"]):
        if not shutil.which(probe[0]):
            continue
        reached = subprocess.run(probe, stdin=subprocess.DEVNULL, capture_output=True, timeout=10).returncode == 0
        if reached:
            raise pytest.UsageError(f"refusing to run: {' '.join(probe)} reached a live manager or bus from the "
                                    "test environment (tests/conftest.py isolate_from_the_live_session)")


@pytest.hookimpl(tryfirst=True)
def pytest_configure(config):
    if hasattr(config, "workerinput") or _run["dir"]:
        return
    base = tempfile.gettempdir()
    leftovers.reap(base, RUN_PREFIX, GNUPG_PREFIX, failed_keep_s=FAILED_KEEP_S)
    d = tempfile.mkdtemp(prefix=RUN_PREFIX, dir=base)
    leftovers.claim(d)
    _run.update(dir=d, tmpdir=os.environ.get("TMPDIR"), failed=False)
    os.environ["TMPDIR"] = d
    tempfile.tempdir = d
    if not config.option.basetemp:
        config.option.basetemp = os.path.join(d, "t")
    _run["real_env"] = {k: os.environ.get(k, "") for k in ("PATH", "HOME", "XDG_RUNTIME_DIR", "DBUS_SESSION_BUS_ADDRESS")}
    _run["manager_before"] = leftovers.manager_test_vars(_run["real_env"])
    never_root()
    isolate_from_the_live_session(d)
    keep_buses_dead()
    atexit.register(_end_run)
    if signal.getsignal(signal.SIGTERM) in (signal.SIG_DFL, None):
        signal.signal(signal.SIGTERM, _on_term)


def pytest_sessionfinish(session, exitstatus):
    before = _run.get("manager_before")
    after = leftovers.manager_test_vars(_run.get("real_env") or {}) if before is not None else None
    gained = sorted((after or set()) - (before or set()))
    if gained:
        sys.stderr.write("\nkuwai tests: the live user manager gained a test's environment during this run:\n  "
                         + "\n  ".join(line[:160] for line in gained)
                         + "\n  (a helper ran unfaked: dbus-update-activation-environment or systemctl --user import-environment)\n")
        session.exitstatus = pytest.ExitCode.TESTS_FAILED
    _run["failed"] = session.exitstatus == pytest.ExitCode.TESTS_FAILED


def pytest_unconfigure(config):
    _end_run()


@pytest.fixture(autouse=True)
def no_real_package_log(monkeypatch):
    """Planning an undo never reads this machine's own package log."""
    monkeypatch.setattr(kuwai_undo, "ELSEWHERE", {"LOG": "/nonexistent/pacman.log"})


class Keys:
    def __init__(self, home):
        self.home = home
        self.env = {**os.environ, "GNUPGHOME": home, "GIT_CONFIG_GLOBAL": "/dev/null", "GIT_CONFIG_NOSYSTEM": "1"}
        self.mine = self.make("Kuwai Release <release@example.invalid>")
        self.theirs = self.make("Someone Else <else@example.invalid>")

    def make(self, uid):
        subprocess.run(["gpg", "--batch", "--quiet", "--passphrase", "", "--quick-gen-key", uid, "ed25519", "sign", "never"],
                       env=self.env, check=True, capture_output=True)
        out = subprocess.run(["gpg", "--with-colons", "--fingerprint", uid], env=self.env, check=True,
                             capture_output=True, text=True).stdout
        return next(l.split(":")[9] for l in out.splitlines() if l.startswith("fpr:"))

    def asc(self, fpr):
        return subprocess.run(["gpg", "--export", "--armor", fpr], env=self.env, check=True, capture_output=True).stdout

    def signers(self, folder, *fprs):
        folder = Path(folder)
        folder.mkdir(parents=True, exist_ok=True)
        for f in fprs:
            (folder / f"{f[-8:]}.asc").write_bytes(self.asc(f))
        return folder

    def git(self, repo, *args):
        return subprocess.run(["git", "-C", str(repo), "-c", "user.name=t", "-c", "user.email=t@example.invalid", *args],
                              env=self.env, check=True, capture_output=True, text=True).stdout.strip()

    def digest(self, repo, rev):
        return subprocess.run([str(VERIFY), "manifest-rev", str(repo), rev], env=self.env, check=True,
                              capture_output=True, text=True).stdout.strip()

    def release(self, repo, name, rev="HEAD", fpr=None, digest=None, line=True):
        fpr = fpr or self.mine
        msg = ["-m", f"kuwai {name[1:]}"]
        if line:
            msg += ["-m", f"kuwai-tree-sha256 {digest or self.digest(repo, rev)}"]
        self.git(repo, "-c", "gpg.format=openpgp", "tag", "-s", "-u", fpr, *msg, name, rev)


@pytest.fixture(scope="session")
def release_keys():
    home = tempfile.mkdtemp(prefix=GNUPG_PREFIX)
    os.chmod(home, 0o700)
    leftovers.claim(home)
    Path(home, "gpg-agent.conf").write_text("disable-scdaemon\ndefault-cache-ttl 60\nmax-cache-ttl 120\n")
    try:
        yield Keys(home)
    finally:
        leftovers.stop_gnupg(home)
        shutil.rmtree(home, ignore_errors=True)
