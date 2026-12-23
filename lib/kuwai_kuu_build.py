"""Follow an explicitly chosen local test log without reading the terminal or starting a build."""
import asyncio
import os
import re
import stat
import time

ANSI = re.compile(r"\x1b\[[0-9;?]*[A-Za-z]")
RAILS = re.compile(r"(\d+) runs?, \d+ assertions?, (\d+) failures?, (\d+) errors?, \d+ skips?")
RSPEC = re.compile(r"(\d+) examples?, (\d+) failures?(?:, \d+ pending)?")
COUNT = r"[0-9]+ (?:passed|failed|skipped|errors?|warnings?|xfailed|xpassed|deselected)"
PYTEST = re.compile(rf"({COUNT}(?:, {COUNT})*) in \d+(?:\.\d+)?s(?: \([\d:]+\))?")
BUN = re.compile(r"(\d+) (pass|skip|todo|fail)")
LIMIT = 64 * 1024
REPORT_SECONDS = 600


class Summary:
    def __init__(self):
        self.bun = None

    def feed(self, line):
        if len(line) > 512:
            self.bun = None
            return None
        text = ANSI.sub("", line).strip(" =\r\n\t")
        previous, self.bun = self.bun, None
        if m := RAILS.fullmatch(text):
            return "Minitest", int(m[1]), int(m[2])+int(m[3])
        if m := RSPEC.fullmatch(text):
            return "RSpec", int(m[1]), int(m[2])
        if m := PYTEST.fullmatch(text):
            counts = {}
            for pair in m[1].split(", "):
                n, key = pair.split()
                if key in counts:
                    return None
                counts[key] = int(n)
            failed = sum(counts.get(k, 0) for k in ("failed", "error", "errors"))
            ran = sum(counts.get(k, 0) for k in ("passed", "skipped", "xfailed", "xpassed"))
            return "pytest", ran + failed, failed
        if m := BUN.fullmatch(text):
            if m[2] == "pass":
                self.bun = int(m[1])
            elif previous is not None:
                if m[2] == "fail":
                    return "Bun", previous + int(m[1]), int(m[1])
                self.bun = previous + int(m[1])
        return None


class Build:
    def __init__(self, path, allowed, interval=0.5, lease=None):
        self.path = path
        self.allowed = allowed
        self.lease = lease
        self.lease_id = None
        self.interval = interval
        self.task = self.report = self.expiry = None
        self.until = 0

    def permitted(self):
        return (self.allowed() is True
                and (not self.lease or bool(self.lease_id) and self.lease() == self.lease_id))

    def status(self):
        if (self.task or self.report) and not self.permitted():
            self.stop()
        if self.task:
            return "Waiting for the next test summary."
        if self.report and time.monotonic() >= self.until:
            self.stop()
        return self.report

    def stop(self):
        if self.task:
            self.task.cancel()
        if self.expiry:
            self.expiry.cancel()
        self.task = self.report = self.lease_id = self.expiry = None
        self.until = 0

    def start(self, session):
        self.stop()
        self.lease_id = self.lease() if self.lease else None
        if session.closed or not self.permitted():
            self.lease_id = None
            session.reply("Build watch unavailable.")
            return
        try:
            info = os.stat(self.path, follow_symlinks=False)
            if not stat.S_ISREG(info.st_mode) or info.st_uid != os.getuid():
                raise ValueError
        except (OSError, ValueError):
            self.lease_id = None
            session.reply("Choose an existing test log that you own.")
            return
        self.task = asyncio.create_task(self.follow(session, session.turn, info))
        session.send("watching", "Watching for the next test summary.")

    async def follow(self, session, turn, info):
        parser = Summary()
        partial = b""
        offset = info.st_size
        result = None

        def check_file():
            now = os.stat(self.path, follow_symlinks=False)
            if (not os.path.samestat(now, info) or now.st_size < offset
                    or now.st_uid != os.getuid() or not self.permitted()):
                raise ValueError
            return now.st_size

        try:
            check_file()
            fd = os.open(self.path, os.O_RDONLY | os.O_NOFOLLOW | os.O_CLOEXEC | os.O_NONBLOCK)
            try:
                if not os.path.samestat(os.fstat(fd), info):
                    raise ValueError
                incomplete = offset and os.pread(fd, 1, offset - 1) != b"\n"
                async with asyncio.timeout(session.watch_seconds):
                    while True:
                        if check_file() == offset:
                            await asyncio.sleep(self.interval)
                            continue
                        chunk = os.pread(fd, LIMIT, offset)
                        if not chunk:
                            raise ValueError
                        offset += len(chunk)
                        lines = (partial + chunk).split(b"\n")
                        partial = lines.pop()
                        if len(partial) > LIMIT:
                            raise ValueError
                        if incomplete and lines:
                            lines.pop(0)
                            incomplete = False
                        for line in lines:
                            result = parser.feed(line.decode(errors="replace"))
                            if result:
                                break
                        if result:
                            check_file()
                            break
                        await asyncio.sleep(0.01)
            finally:
                os.close(fd)
        except (OSError, ValueError):
            result = None
        finally:
            if self.task is asyncio.current_task() and not session.closed:
                self.task = None
                if result and self.permitted():
                    suite, total, failed = result
                    state = f"{failed} failed" if failed else "no failures" if total else "no tests ran"
                    self.report = f"{suite} reported {total} tests, {state}."
                    self.until = time.monotonic() + REPORT_SECONDS
                    self.expiry = asyncio.get_running_loop().call_later(REPORT_SECONDS, self.stop)
                    session.send("build", self.report, request_turn=turn, speak=False)
                else:
                    self.lease_id = None
                    session.send("expired", "Test watch ended without a result.", request_turn=turn, speak=False)
