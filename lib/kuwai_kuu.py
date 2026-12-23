"""One foreground conversation, independent watches, and one verified focus writer."""
import asyncio
import re
import threading
from concurrent.futures import ThreadPoolExecutor
from dataclasses import dataclass

import kuwai_act as act
import kuwai_kuu_controls as controls
import kuwai_desk as deskmod

PRINCIPAL = "agent:kuu-session"
MAX_WATCHES = 8
ORDINALS = ("first", "second", "third", "fourth", "fifth")
POINT = re.compile(r"(?:point (?:at|to)|find|show me|where is) ([a-z0-9._+ -]{1,80})")
SWITCH = re.compile(r"(?:switch to|take me to|focus) (?!it$)([a-z0-9._+ -]{1,80})")
BACK = ("switch back", "go back to the previous window")
WATCH = re.compile(r"(?:watch for|wait for|tell me when) ([a-z0-9._+ -]{1,80}?)(?: opens)?")
HELP = "Try “point at Kitty”, “watch for Firefox”, “status” or “stop everything”."


def available(desk):
    flags = desk["privacy"]
    return flags["locked"] is False and flags["share_active"] is False and bool(desk["monitors"])


def session_lease(executor):
    active = act.live_lease(executor.store, PRINCIPAL, executor.b.wall_ms())
    if active and active.get("paused") is False and isinstance(active.get("id"), str):
        return active["id"] or None
    return None


@dataclass(frozen=True)
class Target:
    address: str
    pid: int
    app: str
    monitor: str
    workspace: int

    @property
    def label(self):
        return f"{self.app} on {self.monitor}, workspace {self.workspace}"


def targets(desk, query):
    name = deskmod.norm(query)
    found = []
    for window in desk["clients"]:
        app = window["app_id"]
        if not deskmod.DESKTOP_ID.fullmatch(app) or deskmod.norm(app) != name:
            continue
        if (window["mapped"] and not window["hidden"] and window["pid"] > 0
                and window["monitor"] and window["workspace"] > 0):
            found.append(Target(window["address"], window["pid"], app, window["monitor"], window["workspace"]))
    return sorted(found, key=lambda t: (t.monitor, t.workspace, t.address))


def focus(ex, target, origin, revoked):
    """Restrict even the executor's failure recovery to a single authorized dispatch."""
    sent = False

    def gate(aid, desk):
        nonlocal sent
        if (sent or aid != "window.focus" or origin != desk["focus"]
                or target not in targets(desk, target.app) or revoked.is_set()):
            raise act.Denied("changed")
        sent = True

    try:
        writer = act.Executor(ex.b, ex.store, confirm=False, before_dispatch=gate)
        plan = writer.plan({"principal": PRINCIPAL, "steps": [
            {"action": "window.focus", "args": {"window": target.address}}]})
        result = writer.apply(plan["plan_id"])
        return result.get("status", "failed"), (result.get("error") or {}).get("code"), sent
    except act.ActError as error:
        return "refused", error.code, sent


class Session:
    def __init__(self, executor, emit, navigate=False, watch_seconds=600, t3=None, sight=None,
                 settings=False, retry=None, build=None, read_aloud=False):
        self.read_aloud = read_aloud
        self.build = build
        self.retry = retry
        self.retry_lease = None
        self.settings = settings
        self.sight = sight
        self.ex = executor
        self.emit = emit
        self.navigate = navigate
        self.watch_seconds = watch_seconds
        self.t3 = t3
        self.tracker = None
        self.condition = None
        self.turn = 0
        self.listening = False
        self.muted = False
        self.revoked = threading.Event()
        self.pool = ThreadPoolExecutor(max_workers=1, thread_name_prefix="kuu-desktop")
        self.writes = ThreadPoolExecutor(max_workers=1, thread_name_prefix="kuu-focus")
        self.foreground = None
        self.writer = None
        self.options = []
        self.selected = None
        self.previous = None
        self.watches = {}
        self.checking = None
        self.dirty = False
        self.serial = 0
        self.closed = False

    def send(self, kind, line="", **data):
        if data.get("untrusted") and (not self.read_aloud or self.muted):
            data["speak"] = False
        self.emit(dict(event=kind, turn=self.turn, line=line, **data))

    def reply(self, line):
        self.send("reply", line, speak=not self.muted)

    def interrupt(self):
        self.revoked.set()
        if self.foreground:
            self.foreground.cancel()
            self.foreground = None
        self.send("silence")

    def stop(self):
        self.interrupt()
        self.listening = False
        self.options = []
        self.selected = None
        self.previous = None
        for _, timer in self.watches.values():
            timer.cancel()
        self.watches.clear()
        if self.build:
            self.build.stop()
        if self.retry:
            self.retry.cancel()
            self.retry_lease = None
        if self.sight:
            self.sight.stop()
        self.cancel_tracker()
        if self.checking and self.checking is not asyncio.current_task():
            self.checking.cancel()
        self.checking = None
        if not self.closed:
            self.send("stopped", "Stopped. Checking the pending change." if self.writer else "Stopped.")

    async def close(self):
        self.closed = True
        tasks = [t for t in (self.tracker, self.checking, self.foreground) if t]
        if self.build and self.build.task:
            tasks.append(self.build.task)
        if self.retry and self.retry.task:
            tasks.append(self.retry.task)
        if self.sight:
            tasks.extend(t for t in (self.sight.pin, self.sight.watch) if t)
        self.stop()
        await asyncio.gather(*tasks, return_exceptions=True)
        if self.writer:
            await self.writer
        self.pool.shutdown(wait=False, cancel_futures=True)
        self.writes.shutdown(wait=False, cancel_futures=True)

    def start(self, turn):
        if type(turn) is not int or not self.turn < turn < 2**53 or self.closed:
            return False
        self.turn = turn
        self.interrupt()
        self.revoked = threading.Event()
        self.listening = True
        if self.retry:
            self.retry_lease = self.retry.lease()
        if self.sight:
            self.sight.start(self.read)
        self.send("listening")
        return True

    def transcript(self, turn, text, final=True):
        if (not self.listening or type(turn) is not int or turn != self.turn
                or not isinstance(text, str) or len(text) > 256):
            return False
        words = " ".join(text.lower().split()).strip(" .?!")
        if not final:
            self.send("partial", words)
            return True
        self.listening = False
        original = words
        words = re.sub(r"^(?:no|actually|wait(?! for\b))[, ]+", "", words)
        if self.retry and words != original and self.retry.accepts(words):
            self.reply("Ask directly to retry the build.")
            return True
        words = re.sub(r"^((?:change|cancel) watch) (one|two|three|four|five|six|seven|eight)\b",
                       lambda m: m[1] + " " + str("one two three four five six seven eight".split().index(m[2]) + 1), words)
        words = re.sub(r"\bt(?: three| 3|3)(?: code)?\b", "t3", words)
        if words in ("stop", "stop everything", "cancel everything"):
            self.stop()
        elif words in ("mute", "unmute"):
            self.muted = words == "mute"
            self.reply("Muted." if self.muted else "Voice on.")
        elif words in ("quiet", "stop talking", "wait"):
            self.send("quiet", "Quiet. Watches are still running.")
        elif self.build and words in ("watch my tests", "watch my build", "watch the tests", "tell me when the tests finish"):
            self.build.start(self)
        elif self.build and words in ("stop watching my tests", "stop watching my build"):
            self.build.stop()
            self.reply("Stopped watching the test log.")
        elif self.build and words in ("how did the tests go", "build status", "test status"):
            self.reply(self.build.status() or "No recent test report.")
        elif self.t3 and words in ("t3 status", "how is t3 doing", "check t3", "what is t3 doing"):
            self.foreground = asyncio.create_task(self.track(None, turn))
        elif self.t3 and words in ("tell me when t3 needs me", "tell me when t3 finishes"):
            self.cancel_tracker()
            self.condition = "needs me" if words.endswith("needs me") else "finishes"
            self.tracker = asyncio.create_task(self.track(self.condition, turn))
            self.send("watching", "Watching for when T3 " + self.condition + ".")
        elif self.t3 and words == "stop watching t3":
            self.cancel_tracker()
            self.reply("Stopped watching T3.")
        elif words in ("status", "where were we", "what are you doing"):
            items = [f"{n}. Watching for {name}." for n, (name, _) in self.watches.items()]
            if self.build and (report := self.build.status()):
                items.append(report)
            if self.retry and self.retry.last:
                items.append(self.retry.last)
            if self.sight and self.sight.watch:
                items.append("Watching this window.")
            if self.sight and self.sight.draft:
                items.append("A fix request is ready for review.")
            if self.condition:
                items.append("Watching for when T3 " + self.condition + ".")
            if self.writer:
                items.append("Checking the last change.")
            if self.selected:
                items.append("Last target was " + self.selected.label + ".")
            self.reply(" ".join(items) or "Nothing pending.")
        elif match := re.fullmatch(r"cancel (?:watch |job )?(\d+)", words):
            job = self.watches.pop(int(match[1]), None)
            if job:
                job[1].cancel()
            self.reply("Watch cancelled." if job else "That watch isn't running.")
        elif self.sight and words.startswith(("watch for ", "tell me when ")) and words.endswith((" appears", " shows up", " on screen")):
            self.foreground = asyncio.create_task(self.resolve(words, turn))
        elif match := WATCH.fullmatch(words):
            self.watch("t3code" if match[1] == "t3" else match[1])
        elif match := re.fullmatch(r"change watch (\d+) to ([a-z0-9._+ -]{1,80})", words):
            number = int(match[1])
            if number in self.watches:
                self.watch("t3code" if match[2] == "t3" else match[2], number)
            else:
                self.reply("That watch isn't running.")
        else:
            if POINT.fullmatch(words) or SWITCH.fullmatch(words) or words in BACK:
                self.options = []
                self.selected = None
            self.foreground = asyncio.create_task(self.resolve(words, turn))
        return True

    def say(self, words):
        if self.start(self.turn + 1):
            self.transcript(self.turn, words)

    def cancel_tracker(self):
        if self.tracker and self.tracker is not asyncio.current_task():
            self.tracker.cancel()
        self.tracker = self.condition = None

    async def track(self, condition, turn):
        def report(line):
            if condition and self.tracker is asyncio.current_task():
                self.send("task", line)
            elif not condition and self.turn == turn:
                self.reply(line)

        try:
            async with asyncio.timeout(self.watch_seconds):
                while True:
                    if not available(await self.read()):
                        self.stop()
                        return
                    counts = await self.t3()
                    if not available(await self.read()):
                        self.stop()
                        return
                    if counts is None:
                        report("T3 status unavailable.")
                        return
                    running, waiting, finished = counts
                    if not condition:
                        report(f"T3 has {running} running, {waiting} waiting for you and {finished} finished.")
                        return
                    if waiting:
                        report(f"T3 needs you. {waiting} waiting.")
                        return
                    if condition == "finishes" and not running:
                        report("T3 has no running tasks.")
                        return
                    await asyncio.sleep(3)
        except TimeoutError:
            report("T3 watch timed out.")
        except (OSError, ValueError, TypeError):
            report("T3 status unavailable.")
        finally:
            if self.tracker is asyncio.current_task():
                self.cancel_tracker()

    async def read(self):
        loop = asyncio.get_running_loop()
        try:
            return await loop.run_in_executor(self.pool, self.ex.desk)
        except OSError:
            await asyncio.sleep(0.06)
            return await loop.run_in_executor(self.pool, self.ex.desk)

    def observe(self, desk):
        if not available(desk):
            self.stop()
            self.send("unavailable", "Desktop unavailable.")
            return False
        for number, (name, timer) in list(self.watches.items()):
            found = targets(desk, name)
            if found:
                timer.cancel()
                del self.watches[number]
                self.send("found", f"Watch {number} found {found[0].label}.", job=number)
        return True

    def expire(self, number):
        if self.watches.pop(number, None):
            self.send("expired", f"Watch {number} timed out.", job=number)

    def watch(self, name, number=None):
        if not deskmod.norm(name) or (number is None and len(self.watches) >= MAX_WATCHES):
            self.reply("Use an app name and keep up to eight watches.")
            return
        if number is None:
            self.serial += 1
            number = self.serial
        else:
            self.watches[number][1].cancel()
        timer = asyncio.get_running_loop().call_later(self.watch_seconds, self.expire, number)
        self.watches[number] = (name, timer)
        self.send("watching", f"Watch {number} is looking for {name}.", job=number)
        self.refresh()

    def refresh(self):
        if not self.checking or self.checking.done():
            self.checking = asyncio.create_task(self.update())
        else:
            self.dirty = True

    async def update(self):
        while True:
            self.dirty = False
            try:
                desk = await self.read()
            except (OSError, ValueError, TypeError):
                self.stop()
                self.send("unavailable", "Couldn't check the desktop.")
                return
            if not self.dirty:
                self.observe(desk)
                return

    async def resolve(self, words, turn):
        try:
            desk = await self.read()
        except (OSError, ValueError, TypeError):
            self.stop()
            self.send("unavailable", "Couldn't check the desktop.")
            return
        if turn != self.turn or self.closed:
            return
        if not available(desk):
            self.stop()
            self.send("unavailable", "Desktop unavailable.")
            return
        if self.retry and self.sight and self.retry.accepts(words):
            self.options = []
            self.selected = self.sight.selection = None
            await self.retry.begin(self, turn)
            return
        if self.settings and (request := controls.command(words)):
            if self.sight:
                self.sight.selection = None
            await controls.respond(self, PRINCIPAL, request, desk, turn)
            return
        if self.sight:
            spec = self.sight.command(words, desk)
            if spec:
                self.options = []
                self.selected = None
                await self.sight.respond(self, desk, words, spec, turn)
                return
            self.sight.selection = None
        if words in ("what can you see", "which apps are open", "what's open", "what is open"):
            visible = sorted({w["app_id"] for w in desk["clients"] if w["mapped"] and not w["hidden"]
                              and deskmod.DESKTOP_ID.fullmatch(w["app_id"])})
            self.reply("Open apps include " + ", ".join(visible[:10]) + "." if visible else "No apps found.")
            return
        direct = SWITCH.fullmatch(words)
        if words in BACK:
            if not self.previous or self.previous[0].address != desk["focus"]["window"] or (
                    self.previous[0] not in targets(desk, self.previous[0].app)):
                self.reply("The current window changed. Choose a window first.")
                return
            choice = self.previous[1]
        elif match := POINT.fullmatch(words) or direct:
            query = "t3code" if match[1] == "t3" else match[1]
            self.options = targets(desk, query)
            self.selected = None
            if not self.options:
                self.reply("I couldn't find that app.")
                return
            if len(self.options) > 1:
                labels = [f"{i}. {t.label}" for i, t in enumerate(self.options[:5], 1)]
                self.reply("Which window? " + ". ".join(labels))
                return
            choice = self.options[0]
        elif words in ("focus it", "switch to it", "go there", "point again"):
            choice = self.selected
        elif words in ("the other one", "other one") and len(self.options) == 2 and self.selected:
            choice = next(t for t in self.options if t != self.selected)
        elif match := re.fullmatch(r"(?:the )?(first|second|third|fourth|fifth|[1-5])(?: one)?", words):
            index = int(match[1]) - 1 if match[1].isdigit() else ORDINALS.index(match[1])
            choice = self.options[index] if index < len(self.options) else None
        else:
            self.selected = None
            self.options = []
            self.reply(HELP)
            return
        if not choice or choice not in targets(desk, choice.app):
            self.selected = None
            self.reply("Point at a window first.")
            return
        self.selected = choice
        if not direct and words not in BACK and words not in ("focus it", "switch to it", "go there"):
            self.send("point", choice.label, address=choice.address, pid=choice.pid,
                      monitor=choice.monitor, workspace=choice.workspace, speak=not self.muted)
        elif not self.navigate:
            self.reply("This session can only point.")
        elif self.writer:
            self.reply("Still checking the last focus request.")
        else:
            address = desk["focus"]["window"]
            app = next((c["app_id"] for c in desk["clients"] if c["address"] == address), "")
            source = next((t for t in targets(desk, app) if t.address == address), None)
            self.writer = asyncio.create_task(self.apply(choice, desk["focus"], turn, self.revoked, source))

    async def apply(self, choice, origin, turn, revoked, source):
        try:
            status, error, sent = await asyncio.get_running_loop().run_in_executor(
                self.writes, focus, self.ex, choice, origin, revoked)
        except Exception:
            status, error, sent = "unknown", "unavailable", None
        finally:
            self.writer = None
        if status == "done" and not revoked.is_set() and source and source != choice:
            self.previous = (choice, source)
        line = "Focused " + choice.label if status == "done" else "Focus wasn't confirmed."
        self.send("receipt", line, request_turn=turn, status=status, error=error,
                  dispatched=sent, speak=not self.muted and not revoked.is_set())
