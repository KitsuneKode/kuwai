"""One explicitly delegated build retry, bound to a single running application."""
import asyncio
from pathlib import Path
import re
import sys

import kuwai_sight as sight
from kuwai_kuu_ground import NEGATIVE
from kuwai_duplex import child, reap

LABEL = "Retry build"
FAILURE = re.compile(r"(?:build|tests?) failed[.!]?", re.I)
SUCCESS = re.compile(r"(?:build|tests?) (?:passed|succeeded)[.!]?", re.I)
RUNNING = re.compile(r"\b(?:building|retrying|running|queued|in progress)\b", re.I)
STATUS = {"text", "status", "heading", "alert"}
RETRY = re.compile(r"(?:please )?(?:retry|rerun|re-run) (?:the |this )?build(?: and (?:watch it|check the result|tell me (?:what happens|when it finishes)))?")


def birth(pid):
    return Path(f"/proc/{pid}/stat").read_text().rsplit(")", 1)[1].split()[19]


def passed(items):
    return (any(i.role in STATUS and i.rect and SUCCESS.fullmatch(i.text) for i in items)
            and not any(NEGATIVE.search(i.text) or sight.ERROR.search(i.text) or RUNNING.search(i.text)
                        for i in items))


def candidate(items):
    buttons = [i for i in items if i.role == "button" and i.text == LABEL]
    failures = [i for i in items if i.role in STATUS and i.rect and FAILURE.fullmatch(i.text)]
    if (len(buttons) != 1 or not buttons[0].rect or len(failures) != 1
            or any(SUCCESS.fullmatch(i.text) or RUNNING.search(i.text) for i in items)):
        raise sight.Unavailable("I need a failed build with one visible Retry build button.")
    return buttons[0]


def signature(win, items, lease_id):
    candidate(items)
    return sight.digest(repr((win, items, lease_id))).hex().encode()


class Retry:
    def __init__(self, pid, lease, timeout=20):
        self.pid = pid
        self.created = birth(pid)
        self.lease = lease
        self.timeout = timeout
        self.spent = False
        self.pending = False
        self.task = None
        self.last = None

    def accepts(self, words):
        return RETRY.fullmatch(words) is not None

    def check(self, win, lease_id):
        if (win.pid != self.pid or birth(self.pid) != self.created
                or not lease_id or self.lease() != lease_id):
            raise sight.Unavailable("This build window or its permission changed.")

    def cancel(self):
        if self.task and not self.task.done():
            self.task.cancel()
        self.task = self.last = None

    async def activate(self, win, expected, verify):
        args = [sys.executable, "-I", str(Path(__file__).with_name("kuwai_kuu_press.py")),
                str(win.pid)]
        proc = await child(*args, stdin=asyncio.subprocess.PIPE, stdout=asyncio.subprocess.PIPE)
        try:
            async with asyncio.timeout(7):
                if await proc.stdout.readline() != b"ready " + expected + b"\n":
                    raise sight.Unavailable("The retry control isn't available.")
                await verify()
                self.spent = True
                proc.stdin.write(b"retry\n")
                await proc.stdin.drain()
                if await proc.stdout.readline() != b"sent\n":
                    raise sight.Unavailable("Retry was requested but I couldn't confirm it.")
        finally:
            await reap(proc)

    async def begin(self, session, turn):
        if self.spent or self.pending or session.writer:
            session.reply("A retry is already used or another change is pending.")
            return
        self.pending = True
        revoked = session.revoked
        try:
            token = await session.sight.pin
            if not token:
                raise sight.Unavailable(sight.CHANGED)
            win, generation, screen_lease = token
            lease_id = session.retry_lease
            if session.sight.reader.lease and screen_lease != lease_id:
                raise sight.Unavailable(sight.CHANGED)

            async def check():
                desk = await session.read()
                if (sight.current(desk) != win or session.sight.generation != generation
                        or sight.private_take(session.sight.reader.runtime) or revoked.is_set()
                        or turn != session.turn or session.closed or session.writer):
                    raise sight.Unavailable(sight.CHANGED)
                self.check(win, lease_id)

            await check()
            expected = signature(win, await session.sight.reader.access(win), lease_id)
            await check()

            async def verify():
                await check()
                fresh = await session.sight.reader.access(win)
                await check()
                if signature(win, fresh, lease_id) != expected:
                    raise sight.Unavailable(sight.CHANGED)

            session.send("proposed", "Found one retry control. Checking the build again.", request_turn=turn)
            await self.activate(win, expected, verify)
            if session.closed or revoked.is_set():
                raise asyncio.CancelledError
            self.last = "Retry sent. Checking the result."
            session.send("dispatched", self.last, request_turn=turn)
            self.task = asyncio.create_task(self.follow(session, token, lease_id, turn))
        except asyncio.CancelledError:
            if self.spent and not session.closed and session.retry_lease:
                self.last = "Retry might have reached the app. Check the result before retrying."
                session.send("receipt", self.last, status="unknown", request_turn=turn, speak=False)
            raise
        except (sight.Unavailable, OSError, TypeError, ValueError, IndexError, KeyError) as error:
            if session.closed or revoked.is_set() and not self.spent:
                return
            self.last = str(error) if isinstance(error, sight.Unavailable) else "I couldn't verify the build window."
            session.send("receipt", self.last, status="unknown" if self.spent else "refused",
                         request_turn=turn, speak=False)
        finally:
            self.pending = False

    async def follow(self, session, token, lease_id, turn):
        win, generation, _ = token
        status = "unknown"
        line = "Retry sent. I couldn't verify the outcome."
        try:
            async with asyncio.timeout(self.timeout):
                delay = 0.12
                while True:
                    await asyncio.sleep(delay)
                    delay = min(2, delay * 1.65)
                    for stage in range(2):
                        desk = await session.read()
                        if (sight.current(desk) != win or session.sight.generation != generation
                                or sight.private_take(session.sight.reader.runtime)):
                            raise sight.Unavailable(sight.CHANGED)
                        self.check(win, lease_id)
                        if stage == 0:
                            items = await session.sight.reader.access(win)
                    if passed(items):
                        status, line = "verified", "The build window now reports success."
                        break
        except asyncio.CancelledError:
            return
        except (sight.Unavailable, OSError, ValueError, TypeError, IndexError, KeyError):
            pass
        if self.task is not asyncio.current_task() or session.closed:
            return
        self.task = None
        self.last = line
        session.send("receipt", line, status=status, request_turn=turn, speak=False)
