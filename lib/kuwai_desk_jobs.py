"""The programs an agent starts on its private desktop: what each one said, whether it ended, and how to end it.

A program keeps a short name (j1) for as long as the desktop runs. Only the end of what it printed is kept, in memory.
Each one is offered to the kernel first when the desktop runs out of memory, so the screen itself survives.
"""
import codecs
import os
import shutil
import signal
import subprocess
import threading
import time

KEEP = 256 * 1024
TOLD = 4000
BESIDE_WINDOW = 400
MAX_JOBS = 64
LAUNCHER_S = .4
STOP_S = 2.0
FIRST_TO_GO = "500"


CHROMIUM = ("--no-first-run", "--no-default-browser-check", "--password-store=basic", "--force-renderer-accessibility")
FLAG_FILES = {"chrome-flags.conf": CHROMIUM, "chromium-flags.conf": CHROMIUM, "electron-flags.conf": CHROMIUM[2:]}
TALK = ["/usr/bin/dbus-send", "--session", "--print-reply", "--reply-timeout=3000", "--dest=org.a11y.Bus", "/org/a11y/bus"]


def speak_up(env, home):
    """Browsers and Electron describe what they show only when asked by a flag, with the accessibility bus already up as they start."""
    config = os.path.join(home, ".config")
    os.makedirs(config, exist_ok=True)
    for name, flags in FLAG_FILES.items():
        with open(os.path.join(config, name), "w", encoding="utf-8") as f:
            f.write("\n".join(flags) + "\n")
    for ask in (["org.a11y.Bus.GetAddress"], ["org.freedesktop.DBus.Properties.Set", "string:org.a11y.Status", "string:IsEnabled", "variant:boolean:true"]):
        try:
            subprocess.run([*TALK, *ask], env=env, stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=4)
        except (OSError, subprocess.TimeoutExpired):
            return


class Job:
    def __init__(self, name, argv, env, cwd=None, whole=False):
        self.name = name
        self.whole = whole
        self.told = self.size = 0
        self.kept = bytearray()
        self.decode = codecs.getincrementaldecoder("utf-8")("replace").decode
        self.room = threading.Condition()
        self.proc = subprocess.Popen(["/usr/bin/choom", "-n", FIRST_TO_GO, "--", *argv], env=env, cwd=cwd, stdin=subprocess.DEVNULL,
                                     stdout=subprocess.PIPE, stderr=subprocess.STDOUT, start_new_session=True)
        self.reader = threading.Thread(target=self._read, daemon=True)
        self.reader.start()

    def _read(self):
        """Keeps the end of the output, or all of it for somebody who follows it: then the program waits for them."""
        while chunk := os.read(self.proc.stdout.fileno(), 65536):
            with self.room:
                if self.whole:
                    self.room.wait_for(lambda: len(self.kept) < KEEP or not self.whole)
                self.kept += chunk
                self.size += len(chunk)
                if not self.whole:
                    del self.kept[:-KEEP]

    @property
    def unread(self):
        return self.size - self.told

    def news(self, limit=TOLD):
        """What it printed since the last time anybody asked: the end of that, or the next part for a follower."""
        if self.proc.poll() is not None:
            self.reader.join(.2)
        with self.room:
            fresh = min(self.unread, len(self.kept))
            part = bytes(self.kept[len(self.kept) - fresh:])
            if self.whole:
                part = part[:limit]
                del self.kept[:len(part)]
                self.told += len(part)
                self.room.notify_all()
                return self.decode(part, final=self.proc.poll() is not None and not self.unread), False
            missed, self.told = self.unread > limit, self.size
        return part[-limit:].decode(errors="replace"), missed

    def stop(self):
        for sig in (signal.SIGTERM, signal.SIGKILL):
            try:
                os.killpg(self.proc.pid, sig)
            except ProcessLookupError:
                break
            end = time.monotonic() + STOP_S
            while time.monotonic() < end and self._group_lives():
                self.proc.poll()
                time.sleep(.03)
        self.proc.poll()

    def _group_lives(self):
        try:
            os.killpg(self.proc.pid, 0)
            return True
        except ProcessLookupError:
            return False


def folder(cwd, home):
    """Where a program starts: the folder asked for when it is on this desktop, else the shared one."""
    return cwd if cwd and os.path.isdir(cwd) else home


class Jobs:
    def __init__(self, env, clients, match):
        self.env = env
        self.clients = clients
        self.match = match
        self.all = {}
        self.count = 0
        self.lock = threading.Lock()

    def answer(self, req, interrupted, stopping):
        """One request: start argv, or hear from (or end) the job it names. Waits for a window, the end, or the time given."""
        seconds = min(120.0, max(0.0, float(req.get("timeout", 5.0))))
        limit = min(KEEP, max(200, int(req.get("limit", TOLD))))
        if "job" in req:
            job = self.all.get(req["job"])
            if job is None:
                return {"ok": False, "code": "no_such_job", "message": "no program has that name"}
            if req.get("stop"):
                with job.room:
                    job.whole = False
                    job.room.notify_all()
                job.stop()
            return self._tell(job, self._wait(job, seconds, interrupted, stopping, said=True), limit)
        argv = [str(a) for a in req.get("argv") or []]
        cwd = folder(req.get("cwd"), os.getcwd())
        found = shutil.which(argv[0] if not argv[0].startswith("./") else os.path.join(cwd, argv[0]), path=self.env.get("PATH")) if argv else None
        if not found:
            return {"ok": False, "code": "no_such_program", "message": "it isn't in /usr, /opt or the shared folder"}
        before = {c.get("address") for c in self.clients()}
        with self.lock:
            if sum(j.proc.poll() is None for j in self.all.values()) >= MAX_JOBS:
                return {"ok": False, "code": "too_many_jobs", "message": "too many programs are running"}
            if interrupted():
                return {"ok": False, "code": "person_has_it", "message": "the person took over"}
            self.count += 1
            try:
                job = Job(f"j{self.count}", argv, {**self.env, "PWD": cwd}, cwd, bool(req.get("whole")))
            except OSError as exc:
                return {"ok": False, "code": "launch_failed", "message": str(exc)}
            self.all[job.name] = job
        if job.whole:
            return self._tell(job, self._wait(job, seconds, interrupted, stopping, said=True), limit)
        return self._tell(job, self._wait(job, seconds, interrupted, stopping, before), limit)

    def _wait(self, job, seconds, interrupted, stopping, before=None, said=False):
        end, ended = time.monotonic() + seconds, None
        while True:
            if before is not None:
                window = self.match(self.clients(), before, job.proc.pid, app_exited_zero=job.proc.poll() == 0)
                if window:
                    return window
            code = job.proc.poll()
            if code is not None:
                ended = ended or time.monotonic()
                if code or before is None or time.monotonic() - ended > LAUNCHER_S:
                    return None
            if said and job.unread or time.monotonic() >= end or stopping() or interrupted():
                return None
            time.sleep(.05)

    def _tell(self, job, window, limit):
        text, missed = job.news(min(limit, BESIDE_WINDOW) if window else limit)
        reply = {"ok": True, "job": job.name, "exit": None if job.whole and job.unread else job.proc.poll(), "said_untrusted": text, "cut": missed}
        if window:
            reply["window"] = {k: window.get(k) for k in ("class", "title", "at", "size")}
        return reply
