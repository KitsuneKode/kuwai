"""Kuu as part of the desktop: ordinary words in, one checked action, one short answer.

Session (kuwai_kuu) keeps the turns, the watches and the reading of windows. This adds what the owner's day
needs: the intent layer, a question that waits for its answer, kuwai act for every change, undo by Kuu's own
plans, and facts. Only words the owner said reach it; text read from a window is never read as a command.
"""
import asyncio
import re
import threading
import time

import kuwai_act as act
import kuwai_act_catalog as cat
import kuwai_kuu as kuu
import kuwai_kuu_facts as facts
import kuwai_kuu_intent as intent
import kuwai_kuu_click as click
import kuwai_sight as sight

OPEN_S = 30
AGAIN_S = 300
SLOW_S = 0.3
MOVED = "Things moved. Say it again."
OLD_WORDS = re.compile(
    r"(?:watch for|wait for|tell me when|cancel (?:watch|job)|change watch) .+|(?:show|discard) (?:the|my) draft|(?:draft|prepare) a fix request(?: for this error)?"
    r"|(?:t3 status|how is t3 doing|check t3|what is t3 doing|stop watching .+)|(?:point again|read it|the other one|other one)"
    r"|(?:quiet|stop talking|shut up|be quiet)|(?:watch my (?:tests|build)|how did the tests go|(?:build|test) status)")
QUIET = ("shut up", "be quiet")
APPROVAL = {"denied": "Left alone.", "needs_confirmation": "No answer, so I left it.", "changed": "The window changed, so I left it.",
            "no_such_button": "I can't find one button called that.", "privacy_sharing": "Not while your screen is shared.", "locked": "Not while it's locked."}


class Question:
    def __init__(self, ident, options, query):
        self.id, self.options, self.query = ident, options, query
        self.until = time.monotonic() + OPEN_S


class Desk(kuu.Session):
    def __init__(self, executor, emit, guess=None, **kw):
        super().__init__(executor, emit, **kw)
        self.guess = guess
        self.question = None
        self.asked = 0
        self.plans = []
        self.words, self.said_at = "", 0
        self.origin = None
        self.lease_id = None
        self.pressing = None

    def start(self, turn):
        self.lease_id = kuu.session_lease(self.ex)
        return super().start(turn)

    def stop(self):
        self.question = None
        if self.pressing:
            self.pressing.set()
        super().stop()

    def missed(self, near=""):
        self.send("reply", "I didn't get that." + (f" Try “{near}”." if near else ""), outcome="miss", speak=not self.muted)

    def answer(self, line, outcome="tell", **data):
        self.send("reply", line, outcome=outcome, speak=not self.muted, **data)

    def ask(self, say, options=(), query=""):
        self.asked += 1
        self.question = Question(f"k{self.turn}q{self.asked}", list(options), query)
        self.send("ask", say, ask=self.question.id, options=[o.words or intent.guess(o) for o in options], speak=not self.muted)

    def transcript(self, turn, text, final=True):
        if not final or not isinstance(text, str) or len(text) > 256 or turn != self.turn or not self.listening:
            return super().transcript(turn, text, final)
        if intent.STOP.fullmatch(intent.plain(text)):
            self.listening = False
            self.stop()
            return True
        words = " ".join(text.lower().split()).strip(" .?!")
        plain = intent.spoken(intent.plain(text))
        if plain in QUIET:
            return super().transcript(turn, "quiet")
        if not self.question and OLD_WORDS.fullmatch(plain) and "agent" not in plain:
            return super().transcript(turn, plain if plain.startswith("stop watching") else words)
        self.listening = False
        self.foreground = asyncio.create_task(self.handle(text, turn))
        return True

    def choose(self, ident, option):
        """An answer by hand: a click on the pill or the notch, or `kuwai kuu answer`."""
        q = self.question
        if not q or q.id != ident or time.monotonic() > q.until or type(option) is not int or not 0 <= option <= len(q.options):
            return False
        self.question = None
        if option == 0:
            self.answer("Left as it was.", "not")
            return True
        self.foreground = asyncio.create_task(self.guarded(self.follow(q.options[option - 1], self.turn)))
        return True

    async def off(self, fn, *args):
        return await asyncio.get_running_loop().run_in_executor(self.pool, fn, *args)

    def look(self):
        self.ex.b._apps = None
        return intent.World(self.ex.desk(), self.ex.apps(), self.ex.b.volume())

    async def handle(self, text, turn):
        await self.guarded(self.understand(text, turn))

    async def guarded(self, work):
        try:
            await work
        except (OSError, ValueError, TypeError, KeyError, act.ActError):
            self.send("error", "That didn't work. Nothing else was changed.")

    async def understand(self, text, turn):
        world = await self.off(self.look)
        if turn != self.turn or self.closed:
            return
        if not kuu.available(world.desk):
            self.stop()
            self.send("unavailable", "Desktop unavailable.")
            return
        q, self.question = self.question, None
        waiting = q if q and time.monotonic() < q.until else None
        if waiting and waiting.options:
            index = intent.pick(text, [o.words or intent.guess(o) for o in waiting.options])
            if index == -1:
                self.answer("Left as it was.", "not")
                return
            if index is not None:
                await self.follow(waiting.options[index], turn)
                return
        if self.pressing and intent.plain(text) in intent.YES:
            self.answer("Allow it on the notch. A spoken yes isn't enough.", "not")
            return
        got = await self.off(intent.read, text, world, waiting.query if waiting else "")
        if got.kind == "none" and got.topic != "talk" and not got.say and self.guess:
            got = await self.guess(text, world) or got
            if turn != self.turn:
                return
        if got.kind == "do":
            self.words, self.said_at = text, time.monotonic()
        await self.follow(got, turn, world)

    async def follow(self, got, turn, world=None):
        kind = got.kind
        if kind == "do":
            await self.act(got.steps, got.say, turn)
        elif kind == "ask":
            self.ask(got.say, got.options, got.query)
        elif kind == "tell":
            await self.tell(got.topic, world)
        elif kind in ("see", "point"):
            await self.see(got, turn)
        elif kind == "press":
            await self.press(got.query, turn)
        elif kind == "watch":
            self.watch_agents(turn)
        elif kind == "undo":
            await self.undo(turn)
        elif kind == "again":
            await self.again(turn)
        elif kind == "back":
            await self.back(turn)
        elif kind == "no":
            self.answer(got.say, "not")
        elif kind == "leave":
            if self.pressing:
                self.pressing.set()
            self.answer("Okay.", "not")
        elif kind == "none" and got.say:
            self.answer(got.say, "miss")
        elif kind == "none" and got.topic != "talk":
            self.missed(got.near)
        else:
            self.send("pass")

    async def tell(self, topic, world):
        if topic == "status":
            parts = [f"Watching for {name}." for name, _ in self.watches.values()] + (["Watching your agents."] if self.tracker else [])
            self.answer(" ".join(parts) or "Listening. Nothing is pending.")
            return
        line = await self.off(facts.tell, topic, self.ex.b, world or await self.off(self.look))
        self.answer(line or "I can't see that right now.", "tell" if line else "failed", untrusted=topic in facts.FROM_OUTSIDE)

    def allowed(self):
        return bool(self.lease_id) and kuu.session_lease(self.ex) == self.lease_id

    def run(self, steps, revoked, origin=None):
        """One plan through kuwai act. The owner's own actions (a panel, the lock) run as the owner, whose words these are."""
        def gate(aid, desk):
            if revoked.is_set() or not self.allowed():
                raise act.Denied("changed")

        mine = all(cat.principal_allowed(cat.BY_ID[s["action"]], kuu.PRINCIPAL) for s in steps)
        writer = act.Executor(self.ex.b, self.ex.store, before_dispatch=gate, cancelled=revoked.is_set)
        plan = writer.plan({"principal": kuu.PRINCIPAL if mine else "owner-voice", "steps": list(steps), **({"origin": origin} if origin else {})})
        return plan["plan_id"], writer.apply(plan["plan_id"])

    async def free(self):
        """Nothing else is being changed. A button still waiting for its card gives way to what the owner says next."""
        if self.pressing:
            self.pressing.set()
            await asyncio.wait([self.writer], timeout=2) if self.writer else None
        if self.writer:
            self.answer("Still on the last one.", "not")
        return not self.writer

    def writing(self, job, done=None):
        self.writer = asyncio.get_running_loop().run_in_executor(self.writes, job)

        def over(future):
            self.writer = None
            if done and not future.cancelled() and not future.exception():
                done(future.result())

        self.writer.add_done_callback(over)
        return asyncio.shield(self.writer)

    async def act(self, steps, say, turn, origin=None):
        if not await self.free():
            return None
        if not self.allowed():
            self.answer("I'm switched off. Turn me on again first.", "not")
            return None
        revoked = self.revoked
        slow = asyncio.get_running_loop().call_later(SLOW_S, lambda: self.send("doing", say))
        before = (await self.read())["focus"] if any(s["action"] not in cat.IN_PLACE for s in steps) else None

        def remember(out):
            if out[0] and out[1].get("status") == "done":
                self.plans = [*self.plans, out[0]][-20:]
                if before and not origin:
                    self.origin = before

        try:
            _, result = await self.writing(lambda: self.attempt(steps, revoked, origin), remember)
        finally:
            slow.cancel()
        status, error = result.get("status", "failed"), (result.get("error") or {}).get("code")
        line = say if status == "done" else MOVED if status == "changed" else result.get("say") or "That didn't work."
        self.send("receipt", line, request_turn=turn, status=status, error=error, outcome="did" if status == "done" else "failed",
                  ceremony=len(steps) > 1, speak=not self.muted and not revoked.is_set())
        return status

    def attempt(self, steps, revoked, origin):
        try:
            return self.run(steps, revoked, origin)
        except act.ActError as error:
            return None, {**error.result(), "status": "refused"}

    async def undo(self, turn):
        if not await self.free():
            return
        if not self.plans:
            self.answer("Nothing to undo.", "not")
            return
        plan, revoked = self.plans.pop(), self.revoked

        def back():
            def gate(aid, desk):
                if revoked.is_set() or not self.allowed():
                    raise act.Denied("changed")
            try:
                return act.Executor(self.ex.b, self.ex.store, before_dispatch=gate).undo(plan)
            except act.ActError as error:
                return {"ok": False, "code": error.code}

        result = await self.writing(back)
        self.words = ""
        kept = bool(result.get("kept"))
        line = "The window it opened stays. Closing is yours." if kept else "Put back." if result.get("ok") else "I couldn't put all of that back."
        self.send("receipt", line, request_turn=turn, status="undone" if result.get("ok") else "failed",
                  outcome="did" if result.get("ok") else "failed", speak=not self.muted)

    async def again(self, turn):
        if not self.words or time.monotonic() - self.said_at > AGAIN_S:
            self.answer("Nothing to repeat yet.", "not")
            return
        world = await self.off(self.look)
        got = await self.off(intent.read, self.words, world)
        if got.kind == "do":
            await self.act(got.steps, got.say, turn)
        else:
            await self.follow(got, turn, world)

    async def back(self, turn):
        origin, self.origin = self.origin, None
        if not origin or not origin.get("monitor"):
            self.answer("I don't know where you were.", "not")
            return
        asked = {k: origin.get(k) for k in ("monitor", "workspace", "window")}
        await self.act([intent.step("origin.return")], "Back where you were.", turn, asked)

    async def see(self, got, turn):
        desk = await self.read()
        if not self.sight:
            self.answer("I can't read windows here.", "not")
            return
        words = got.query
        if got.kind == "point":
            words = await self.control(got.query, turn)
            if turn != self.turn or not words:
                return
        spec = self.sight.command(words, desk) or ("find", words.removeprefix("point at "))
        self.selected, self.options = None, []
        slow = asyncio.get_running_loop().call_later(SLOW_S, lambda: self.send("doing", "Looking…"))
        try:
            await self.sight.respond(self, desk, words, spec, turn)
        finally:
            slow.cancel()

    async def control(self, query, turn):
        """The one control on screen that shares the most words with what the owner wants to do."""
        try:
            token = await self.sight.pin
            if not token:
                raise sight.Unavailable(sight.CHANGED)
            items, _ = await self.sight.scan(self, token, "")
        except sight.Unavailable as error:
            self.answer(str(error), "not")
            return None
        want = {w for w in intent.plain(query).split() if w not in intent.LIGHT}
        scored = []
        for item in items:
            have = set(click.words(item.text).split())
            if item.role in sight.ground.CONTROL and item.rect and want & have:
                scored.append((len(want & have) / len(want | have), item.text))
        scored.sort(reverse=True)
        if not scored or (len(scored) > 1 and scored[0][0] == scored[1][0]):
            self.answer("I can't see a control for that here." if not scored else f"{clip(scored[0][1])} or {clip(scored[1][1])}?", "not")
            return None
        return "point at " + scored[0][1].casefold()

    async def press(self, query, turn):
        if click.APPROVES.search(query):
            self.answer("Only you can approve that.", "not")
            return
        if not await self.free():
            return
        desk = await self.read()
        win = next((c for c in desk["clients"] if c["address"] == desk["focus"]["window"]), None)
        found = await self.off(self.ex.b.find_button, win, query) if win else None
        if turn != self.turn:
            return
        if not found or not self.allowed():
            self.answer(APPROVAL["no_such_button"], "not")
            return
        label = clip(found["label"])
        self.pressing = pressing = threading.Event()
        self.send("approval", f"Press “{label}”? Allow it on the notch.", untrusted=True, speak=False)
        step = intent.step("app.press", window=win["address"], label=found["label"])
        self.writing(lambda: self.attempt([step], pressing, None), lambda out: self.pressed(out[1], label, turn, pressing))

    def pressed(self, result, label, turn, pressing):
        self.pressing = None
        status, error = result.get("status"), (result.get("error") or {}).get("code")
        if self.closed or pressing.is_set():
            return
        line = f"Pressed {label}." if status == "done" else APPROVAL.get(error, "That press didn't go through.")
        self.send("receipt", line, request_turn=turn, status=status, error=error, untrusted=status == "done",
                  outcome="did" if status == "done" else "not" if error in APPROVAL else "failed", speak=not self.muted)

    def watch_agents(self, turn):
        self.cancel_tracker()
        self.tracker = asyncio.create_task(self.agents(turn))
        self.send("watching", "I'll tell you when one is done or needs you.", outcome="tell", speak=not self.muted)

    async def agents(self, turn):
        def read():
            doc = facts.doc(self.ex.b, "agents", "state")
            runs = doc.get("runs") if isinstance(doc, dict) else None
            return runs if isinstance(runs, dict) else None
        try:
            async with asyncio.timeout(self.watch_seconds * 3):
                before, gone = await self.off(read), set()
                while True:
                    await asyncio.sleep(3)
                    now = await self.off(read)
                    if now is None:
                        continue
                    said, gone = agent_news(before or {}, now, gone)
                    if said:
                        self.send("found", said, outcome="tell", speak=not self.muted)
                        return
                    before = {**now, **{k: "working" for k in gone}}
        except TimeoutError:
            self.send("expired", "I stopped watching your agents.")
        finally:
            if self.tracker is asyncio.current_task():
                self.tracker = None


def agent_news(before, now, gone):
    """What to say about runs that moved since the last look, and the ones missing for the first time."""
    if any(state == "needs" and before.get(key) != "needs" for key, state in now.items()):
        return "An agent needs you.", set()
    working = {key for key, state in before.items() if state == "working"}
    if any(now.get(key) == "error" for key in working):
        return "An agent stopped with a problem.", set()
    if any(now.get(key) == "limited" for key in working):
        return "An agent reached its limit.", set()
    missing = {key for key in working if key not in now}
    if any(now.get(key) not in ("working", None) for key in working) or missing & gone:
        return "An agent finished.", set()
    return "", missing


clip = facts.clip
