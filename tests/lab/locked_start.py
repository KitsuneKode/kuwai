#!/usr/bin/env python3
"""Runs the real locked start (greeter/session-start --locked, start-hyprland, Hyprland, the kuwai config,
the shell and its PAM) headless inside the session sandbox's jail, and breaks it on purpose.

    tests/lab/locked_start.py [--out DIR] [unlock|locker-crash|no-locker|broken-shell|compositor-crash|later-crash|undone]...

Nothing here can reach the live session: no network, a private bus, runtime folder, home and process list."""
import argparse
import json
import os
import re
import shutil
import signal
import subprocess
import sys
import tempfile
import time
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

REPO = Path(__file__).resolve().parents[2]
PASSWORD = "open-sesame"
SCENARIOS = ("unlock", "locker-crash", "no-locker", "broken-shell", "compositor-crash", "later-crash", "undone")
RT = Path("/run/k")


class Jail:
    def __init__(self, scenario):
        self.scenario = scenario
        self.t0 = time.monotonic()
        self.steps = []
        self.env = {**os.environ, "DBUS_SESSION_BUS_ADDRESS": "unix:path=/run/k/bus"}
        self.failed = Path("/home/sbx/.local/state/kuwai/locked-start.failed")
        self.sig = ""

    def note(self, what, ok=None):
        self.steps.append({"at": round(time.monotonic() - self.t0, 2), "what": what, "ok": ok})
        print(f"{self.steps[-1]['at']:6.2f}  {'' if ok is None else 'PASS ' if ok else 'FAIL '}{what}", flush=True)
        return ok

    def until(self, fn, seconds, step=0.05):
        end = time.monotonic() + seconds
        while time.monotonic() < end:
            got = fn()
            if got:
                return got
            time.sleep(step)
        return fn()

    def spawn(self, argv, log, **kw):
        return subprocess.Popen(argv, env=kw.pop("env", self.env), stdin=subprocess.DEVNULL,
                                stdout=open(RT / log, "ab"), stderr=subprocess.STDOUT, **kw)

    def instances(self):
        hypr = RT / "hypr"
        return [p.name for p in sorted(hypr.iterdir(), key=lambda p: p.stat().st_mtime) if (p / ".socket.sock").is_socket()] if hypr.is_dir() else []

    def hyprctl(self, *args, sig=None):
        env = {**self.env, "HYPRLAND_INSTANCE_SIGNATURE": sig or self.sig}
        try:
            return subprocess.run(["hyprctl", *args], env=env, capture_output=True, text=True, timeout=4).stdout
        except subprocess.TimeoutExpired:
            return ""

    def locked(self, sig=None):
        said = self.hyprctl("-j", "locked", sig=sig)
        try:
            return json.loads(said)["locked"]
        except (ValueError, KeyError, TypeError):
            return None

    def inner_env(self):
        wd = sorted(p.name for p in RT.glob("wayland-*") if p.is_socket())
        return {**self.env, "HYPRLAND_INSTANCE_SIGNATURE": self.sig, "WAYLAND_DISPLAY": wd[-1] if wd else ""}

    def pids(self, name):
        out = subprocess.run(["pgrep", "-x", name], capture_output=True, text=True).stdout
        return [int(p) for p in out.split() if Path(f"/proc/{p}/stat").read_text().split(") ")[1][0] != "Z"]

    def lock_state(self):
        try:
            return subprocess.run(["qs", "ipc", "-p", f"{REPO}/shell", "call", "lock", "state"], env=self.inner_env(),
                                  capture_output=True, text=True, timeout=4).stdout.strip()
        except subprocess.TimeoutExpired:
            return ""

    def shot(self, name):
        r = subprocess.run(["grim", str(RT / "out" / f"{name}.png")], env=self.inner_env(), capture_output=True, text=True, timeout=8)
        if r.returncode:
            self.note(f"no picture {name}: {r.stderr.strip()[:120]}")

    def keyring_locked(self):
        r = subprocess.run(["busctl", "--address=unix:path=/run/k/bus", "--auto-start=no", "get-property", "org.freedesktop.secrets",
                            "/org/freedesktop/secrets/collection/login", "org.freedesktop.Secret.Collection", "Locked"],
                           env=self.env, capture_output=True, text=True, timeout=5)
        return {"b true": True, "b false": False}.get(r.stdout.strip())

    def prepare(self):
        (RT / "out").mkdir(exist_ok=True)
        self.spawn(["dbus-daemon", "--session", "--nofork", "--address=unix:path=/run/k/bus"], "dbus.log")
        self.until((RT / "bus").exists, 5)
        self.spawn(["python3", "/run/sbx-lib/kuwai_wl_host.py", "/run/k/host-wl", "/dev/dri/renderD128"], "wl-host.log")
        self.until((RT / "host-wl").exists, 5)
        maker = subprocess.Popen(["gnome-keyring-daemon", "--foreground", "--unlock", "--components=secrets"], env=self.env,
                                 stdin=subprocess.PIPE, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, text=True)
        maker.stdin.write(PASSWORD)
        maker.stdin.close()
        self.until(lambda: self.keyring_locked() is False, 5)
        maker.terminate()
        maker.wait(5)
        subprocess.run(["gnome-keyring-daemon", "--start", "--components=secrets"], env=self.env, capture_output=True, timeout=10)
        self.until(lambda: self.keyring_locked() is not None, 5)
        self.note("the keyring starts locked, as after an automatic login", self.keyring_locked() is True)

    def start(self, limit="25"):
        env = {**self.env, "WAYLAND_DISPLAY": "host-wl", "KUWAI_LOCKED_START_LIMIT": limit}
        self.session = self.spawn(["/run/lab/session-start", "--locked"], "session.log", env=env)
        self.t0 = time.monotonic()
        self.note("session-start --locked")
        self.sig = (self.until(self.instances, 15) or [""])[-1]
        first = self.until(lambda: self.locked(), 10, 0.01)
        self.note("Hyprland's first answer is: locked", first is True)
        self.hyprctl("output", "create", "headless", "HEADLESS-1")

    def shell_up(self):
        got = self.until(lambda: self.lock_state() == "locked", 25, 0.1)
        if not got:
            r = subprocess.run(["qs", "ipc", "-p", f"{REPO}/shell", "call", "lock", "status"], env=self.inner_env(), capture_output=True, text=True)
            self.note(f"the shell says: {(r.stdout + r.stderr).strip()[-300:]}")
        return got

    def type(self, text):
        sys.path.insert(0, "/run/sbx-lib")
        import kuwai_vinput as vinput
        if not hasattr(self, "keys"):
            self.keys = vinput.SeatKeyboard(str(RT / self.inner_env()["WAYLAND_DISPLAY"]), timeout=3.0)
            self.keys.plug()
            time.sleep(0.4)
        subprocess.run(["wtype", text, "-k", "Return"], env=self.inner_env(), timeout=10)

    def bank(self):
        r = subprocess.run(["gdbus", "call", "--address", "unix:path=/run/k/bus", "--dest", "org.freedesktop.Notifications",
                            "--object-path", "/org/freedesktop/Notifications", "--method", "org.freedesktop.Notifications.Notify",
                            "Bank", "0", "", "Payment to Anna", "900 went out today", "[]", "{'urgency': <byte 2>}", "0"], env=self.env, capture_output=True, text=True, timeout=5)
        self.note(f"a notification arrives: {(r.stdout + r.stderr).strip()[:80]}", r.returncode == 0)

    def after_marks(self):
        return sorted(p.name for p in RT.glob("after-*"))

    def ended(self, seconds):
        try:
            return self.session.wait(timeout=seconds)
        except subprocess.TimeoutExpired:
            return None

    def gone(self):
        self.note("nothing of the session is left (Hyprland, start-hyprland)",
                  self.until(lambda: not (self.pids("Hyprland") or self.pids("start-hyprland")), 3))

    def unlock(self):
        self.note("the shell holds the lock", bool(self.shell_up()))
        self.until(lambda: not self.failed.exists(), 3)
        self.note("a confirmed lock clears the failure note", not self.failed.exists())
        time.sleep(1)
        self.bank()
        time.sleep(1.5)
        self.shot("locked")
        self.note("work kept for after the unlock hasn't started", self.after_marks() == [])
        self.type("not-it")
        time.sleep(2.5)
        self.note("a wrong password leaves it locked", self.locked() is True and self.lock_state() == "locked")
        self.note("a wrong password leaves the keyring locked", self.keyring_locked() is True)
        self.type(PASSWORD)
        t = time.monotonic()
        self.note("the password opens the session", self.until(lambda: self.locked() is False, 10) is True)
        self.note(f"unlock took {time.monotonic() - t:.2f} s")
        self.note("and the login keyring with it", self.until(lambda: self.keyring_locked() is False, 3) is True)
        self.note("work kept for after the unlock runs", bool(self.until(self.after_marks, 6)))
        time.sleep(1)
        self.shot("unlocked")

    def scenario_unlock(self):
        self.start()
        self.unlock()
        self.hyprctl("dispatch", "hl.dsp.exit()")
        self.note("logging out ends the start with status 0", self.ended(10) == 0)
        self.note("and leaves no failure note", not self.failed.exists())
        self.gone()

    def scenario_locker_crash(self):
        self.start()
        self.note("the shell holds the lock", bool(self.shell_up()))
        self.until(lambda: not self.failed.exists(), 3)
        for p in self.pids("qs") + self.pids("quickshell"):
            os.kill(p, signal.SIGKILL)
        seen = [self.locked() for _ in range(40) if not time.sleep(0.05)]
        self.note(f"two seconds without a lock screen, asked {len(seen)} times: always locked", set(seen) == {True})
        self.shot("locker-dead")
        self.note("the session is still there to be recovered", self.session.poll() is None)
        self.spawn([f"{REPO}/bin/kuwai-shell"], "shell-again.log", env=self.inner_env())
        self.note("a restarted shell takes the lock back", bool(self.shell_up()) and self.locked() is True)
        time.sleep(1.5)
        self.shot("locker-back")
        self.type(PASSWORD)
        self.note("and the password still opens it", self.until(lambda: self.locked() is False, 10) is True)
        self.hyprctl("dispatch", "hl.dsp.exit()")
        self.note("logging out ends the start with status 0", self.ended(10) == 0)

    def never_unlocked(self, seconds):
        seen, end = [], time.monotonic() + seconds
        while self.session.poll() is None and time.monotonic() < end:
            seen += [(sig, state) for sig in self.instances() if (state := self.locked(sig)) is not None]
            time.sleep(0.02)
        self.note(f"until the end: {len(seen)} answers from {len({s for s, _ in seen})} Hyprland(s), none unlocked",
                  bool(seen) and all(state is True for _, state in seen))

    def fails_to_the_login_screen(self, why, seconds):
        self.never_unlocked(seconds)
        self.note("greetd gets status 0, which brings its login screen", self.ended(5) == 0)
        said = self.failed.read_text().strip() if self.failed.exists() else ""
        self.note(f"the note says why: {said}", why in said)
        self.gone()
        again = subprocess.run(["/run/lab/session-start", "--locked"], env=self.env, capture_output=True, text=True, timeout=10)
        self.note("the next one doesn't start a session at all", again.returncode == 0 and "skipped" in again.stderr and not self.pids("Hyprland"))

    def scenario_no_locker(self):
        self.start(limit="8")
        time.sleep(2)
        self.shot("no-locker")
        self.fails_to_the_login_screen("no lock screen after 8 seconds", 25)

    def scenario_broken_shell(self):
        self.start(limit="40")
        self.fails_to_the_login_screen("couldn't be kept up", 60)

    def scenario_compositor_crash(self):
        self.start()
        self.note("the shell holds the lock", bool(self.shell_up()))
        self.until(lambda: not self.failed.exists(), 3)
        for p in self.pids("Hyprland"):
            os.kill(p, signal.SIGSEGV)
        self.fails_to_the_login_screen("Hyprland stopped behind the lock", 20)

    def scenario_later_crash(self):
        self.start()
        self.note("the shell holds the lock", bool(self.shell_up()))
        time.sleep(1)
        self.type(PASSWORD)
        self.note("the password opens the session", self.until(lambda: self.locked() is False, 10) is True)
        time.sleep(1.5)
        for p in self.pids("Hyprland"):
            os.kill(p, signal.SIGSEGV)
        self.until(lambda: not self.pids("Hyprland") or self.locked() is None, 2)
        self.note("a crash while working ends at greetd's login screen", self.ended(15) == 0)
        self.note("which isn't counted against the locked start", not self.failed.exists())
        self.gone()

    def scenario_undone(self):
        self.start()
        self.note("the shell holds the lock", bool(self.shell_up()))
        time.sleep(1)
        Path("/etc/pam.d/kuwai-lock").unlink()
        time.sleep(0.5)
        self.type(PASSWORD)
        self.note("with its PAM file taken away while locked, the password still opens it", self.until(lambda: self.locked() is False, 10) is True)
        subprocess.run(["qs", "ipc", "-p", f"{REPO}/shell", "call", "lock", "lock"], env=self.inner_env(), timeout=5)
        self.note("it locks again", bool(self.shell_up()))
        self.bank()
        time.sleep(1.5)
        self.shot("locked-later")
        self.type(PASSWORD)
        self.note("and opens again", self.until(lambda: self.locked() is False, 10) is True)
        self.hyprctl("dispatch", "hl.dsp.exit()")
        self.note("logging out ends the start with status 0", self.ended(10) == 0)

    def run(self):
        self.prepare()
        try:
            getattr(self, "scenario_" + self.scenario.replace("-", "_"))()
        except Exception as e:
            self.note(f"{type(e).__name__}: {e}", False)
        for log in (*RT.glob("*.log"), *RT.glob("hypr/*/hyprland.log")):
            shutil.copy(log, RT / "out" / (log.name if log.parent == RT else f"{log.parent.name[-6:]}-{log.name}"))
        handoff = Path("/home/sbx/.local/state/kuwai/handoff.log")
        if handoff.exists():
            shutil.copy(handoff, RT / "out")
        for run in RT.glob("quickshell/by-id/*/log.log"):
            shutil.copy(run, RT / "out" / f"shell-{run.parent.name}.log")
        (RT / "out/result.json").write_text(json.dumps(self.steps, indent=1))
        return 0 if all(s["ok"] is not False for s in self.steps) else 1


def outside(scenario, out):
    sys.path.insert(0, str(REPO / "lib"))
    import kuwai_sandbox_session as sbx
    base = sbx.sandbox_base_dir()
    rt = Path(tempfile.mkdtemp(prefix="ls-", dir=base))
    meta = Path(tempfile.mkdtemp(prefix="locked-start-lab."))
    try:
        home = meta / "home"
        sbx.seed_fake_home(home, REPO)
        entry = home / ".config/kuwai/hypr/hyprland.lua"
        entry.parent.mkdir(parents=True)
        entry.write_text(sbx.render_bootstrap_lua(REPO, sbx.parse_monitors_spec("single"))
                         + 'hl.on("hyprland.start", function() require("kuwai.core").after_unlock("touch /run/k/after-user") end)\n')
        (meta / "sbx.lua").write_text("")
        sbx.write_shims(meta / "shims")
        if scenario == "no-locker":
            (meta / "shims/qs").write_text("#!/bin/sh\nexec sleep 300\n")
            (meta / "shims/qs").chmod(0o755)
        sbx.write_synthetic_passwd_group(meta)
        lab = meta / "lab"
        lab.mkdir()
        shutil.copy2(REPO / "greeter/session-start", lab / "session-start")
        shutil.copy2(__file__, lab / "lab.py")
        (lab / "check").write_text(f"#!/bin/sh\nIFS= read -r p\n[ \"$p\" = {PASSWORD} ]\n")
        (lab / "check").chmod(0o755)
        pam = meta / "pam.d"
        pam.mkdir()
        (pam / "login").write_text("auth required pam_exec.so expose_authtok quiet /run/lab/check\n"
                                   "account required pam_permit.so\npassword required pam_deny.so\nsession required pam_permit.so\n")
        real = re.search(r"<<'PAMFILE'\n(.*?)PAMFILE\n", (REPO / "system/locked-start").read_text(), re.S)
        (pam / "kuwai-lock").write_text(real.group(1))
        (pam / "other").write_text("auth required pam_deny.so\naccount required pam_deny.so\n")
        binds = [("--ro-bind", lab, "/run/lab"), ("--bind", pam, "/etc/pam.d")]
        if scenario == "broken-shell":
            broken = meta / "shell.qml"
            broken.write_text("import Quickshell\nShellRoot { nothing: true }\n")
            binds.append(("--ro-bind", broken, REPO / "shell/shell.qml"))
        argv = sbx.build_bwrap_argv(
            sid="lab", worktree=REPO, rt_dir=rt, meta_dir=meta, render_node_path=sbx.find_non_nvidia_render_node()["path"],
            qml_cache=sbx.worktree_qml_cache_dir(REPO), fc_cache=sbx.fontconfig_cache_dir(), mesa_cache=sbx.mesa_cache_dir(),
            binds=binds, inner_cmd=["/usr/bin/python3", "/run/lab/lab.py", "--inside", scenario, "--repo", str(REPO)])
        i = argv.index("KUWAI_SANDBOX_SESSION")
        del argv[i - 1:i + 2]
        r = subprocess.run(["nice", "-n", "10", *argv], capture_output=True, text=True, timeout=170, stdin=subprocess.DEVNULL)
        dest = out / scenario
        shutil.rmtree(dest, ignore_errors=True)
        if (rt / "out").is_dir():
            shutil.copytree(rt / "out", dest)
        return scenario, r.returncode, r.stdout + r.stderr[-1500:]
    finally:
        shutil.rmtree(rt, ignore_errors=True)
        shutil.rmtree(meta, ignore_errors=True)


def main():
    global REPO
    ap = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    ap.add_argument("scenario", nargs="*", metavar="scenario", help=", ".join(SCENARIOS))
    ap.add_argument("--out", type=Path, default=Path(tempfile.gettempdir()) / "kuwai-locked-start")
    ap.add_argument("--jobs", type=int, default=2)
    ap.add_argument("--inside", help=argparse.SUPPRESS)
    ap.add_argument("--repo", type=Path, help=argparse.SUPPRESS)
    a = ap.parse_args()
    if a.inside:
        REPO = a.repo
        return Jail(a.inside).run()
    wrong = [s for s in a.scenario if s not in SCENARIOS]
    if wrong:
        ap.error(f"no scenario {wrong[0]}: {', '.join(SCENARIOS)}")
    a.out.mkdir(parents=True, exist_ok=True)
    with ThreadPoolExecutor(a.jobs) as pool:
        results = list(pool.map(lambda s: outside(s, a.out), a.scenario or SCENARIOS))
    for scenario, code, said in results:
        print(f"== {scenario}: {'ok' if code == 0 else 'FAILED'}\n{said}")
    return 1 if any(code for _, code, _ in results) else 0


if __name__ == "__main__":
    sys.exit(main())
