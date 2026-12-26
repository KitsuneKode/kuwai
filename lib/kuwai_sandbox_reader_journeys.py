"""Ten everyday journeys and the lock, by keyboard and with Orca listening (scenario `reader`).

    python -I tests/reader/fetch.py DIR
    KUWAI_READER_DIR=DIR kuwai-sandbox-session scenario reader [--id ID]

Every step presses real keys and waits for what Orca says. A step fails when the words don't come, when something is
said twice, when focus is on nothing visible, or when Escape doesn't go back. KUWAI_READER_JOURNEYS=launcher,lock runs some.
"""
import json
import os
import re
import time

import kuwai_sandbox_reader as reader
from kuwai_sandbox_session import slowness

QUIET_S = 0.5
PATIENCE_S = 14.0
LONG_ENOUGH_TO_NOTICE = 14
PRETEND_MODEL = """
import sys
sys.path.insert(0, sys.argv[1])
from fake_ollama import FakeOllama
words = "The tallest mountain is **Everest**. It is 8,849 metres high.".split(" ")
answer = [{"_sleep": 0.3}, *({"message": {"content": w + " "}} for w in words), {"done": True}]
fake = FakeOllama([answer] * 20, {"staged:8b": ["completion"]})
type(fake.server)(("127.0.0.1", 11434), fake.server.RequestHandlerClass).serve_forever()
"""


class Ear:
    def __init__(self, sb, folder, fail):
        self.sb = sb
        self.folder = folder
        self.fail = fail
        self.slow = slowness(os.getloadavg()[0], os.cpu_count() or 1)

    def said(self, since, kinds=("say",)):
        return [next(line[k] for k in kinds if k in line) for line in reader.heard(self.folder, since) if any(k in line for k in kinds)]

    def settle(self, since, quiet=QUIET_S, most=4.0):
        end, count, still = time.monotonic() + most, -1, time.monotonic()
        while time.monotonic() < end and time.monotonic() - still < quiet:
            now = len(reader.heard(self.folder, since))
            if now != count:
                count, still = now, time.monotonic()
            time.sleep(0.05)

    def do(self, *acts, hears=(), never=(), patience=PATIENCE_S):
        since = time.time()
        for act in acts:
            if callable(act):
                act()
            elif act.startswith("type:"):
                self.sb.input("text", act[5:])
            else:
                self.sb.input("key", act)
        missing = list(hears)
        end = time.monotonic() + patience * self.slow
        while missing and time.monotonic() < end:
            said = " ¶ ".join(self.said(since))
            missing = [m for m in hears if not re.search(m, said, re.I)]
            time.sleep(0.08)
        self.settle(since)
        said = self.said(since)
        if missing:
            raise self.fail(f"after {acts_named(acts)} Orca never said {missing}; it said {said}")
        for word in never:
            if re.search(word, " ¶ ".join(self.said(since, ("say", "char", "key"))), re.I):
                raise self.fail(f"after {acts_named(acts)} Orca said {word!r}: {said}")
        twice = repeated(said)
        if twice:
            raise self.fail(f"after {acts_named(acts)} Orca repeated {twice}: {said}")
        return {"said": said}


def acts_named(acts):
    return ", ".join(getattr(a, "__name__", "a step") if callable(a) else a for a in acts)


def repeated(said):
    seen, twice = set(), []
    for line in said:
        if len(line) >= LONG_ENOUGH_TO_NOTICE and line in seen:
            twice.append(line)
        seen.add(line)
    return twice


def everyday(sb, scn):
    from kuwai_sandbox_session import load_live_sandbox, sandbox_base_dir
    _meta, folder, state, _ctl = load_live_sandbox(sandbox_base_dir(), sb.sid)
    kuwai = os.path.join(state["worktree"], "bin/kuwai")
    ear = Ear(sb, folder, scn.ScenarioFailed)
    do = ear.do

    def panel(name):
        return lambda: sb.ipc("island", "state").split(" ")[0] == name

    def stands(where, name="island"):
        def there():
            focus, _keys = scn._focus_now(sb, {"name": name})
            return focus if focus.get("name") and focus.get("shown") and focus.get("ring") else None
        try:
            return sb.wait("a focus ring", there, timeout=3.0).get("name")
        except scn.ScenarioFailed:
            scn._good_stop(where, scn._focus_now(sb, {"name": name})[0])
            raise

    def walk(where, keys, name="island"):
        stops = []
        for key in keys:
            since = time.time()
            sb.input("key", key)
            at = stands(f"{where} after {key}", name)
            ear.settle(since)
            stops.append({"key": key, "at": at, "said": ear.said(since)})
            if not [s for s in stops[-1]["said"] if s.lower() not in ("tab", "return", "space")]:
                raise scn.ScenarioFailed(f"{where}: {key} moved to {at!r} and Orca said nothing")
        return {"stops": stops}

    def leaves(check, most=4):
        since = time.time()
        for n in range(1, most + 1):
            sb.input("key", "Escape")
            try:
                sb.wait("Escape to go back", lambda: not check(), timeout=1.5)
                ear.settle(since)
                return {"escapes": n}
            except scn.ScenarioFailed:
                continue
        raise scn.ScenarioFailed("Escape never went back")

    def shell(*argv, timeout=1):
        sb.call("launch", sb.sid, "--timeout", str(timeout), "--", *argv)

    answers = []

    def notify(app, title, body, actions=()):
        import gi
        gi.require_version("Gio", "2.0")
        from gi.repository import Gio, GLib
        bus = Gio.DBusConnection.new_for_address_sync(f"unix:path={folder / 'bus'}",
            Gio.DBusConnectionFlags.AUTHENTICATION_CLIENT | Gio.DBusConnectionFlags.MESSAGE_BUS_CONNECTION, None, None)
        where = "org.freedesktop.Notifications"
        if actions:
            bus.signal_subscribe(None, where, "ActionInvoked", None, None, Gio.DBusSignalFlags.NONE, lambda *got: answers.append(got[5].unpack()[1]))
            kept.append(bus)
        bus.call_sync(where, "/org/freedesktop/Notifications", where, "Notify",
                      GLib.Variant("(susssasa{sv}i)", (app, 0, "", title, body, list(actions), {}, 0 if actions else 9000)), None, Gio.DBusCallFlags.NONE, 5000, None)
        if not actions:
            bus.close_sync(None)
    kept = []

    def answered_with(name):
        from gi.repository import GLib
        while GLib.MainContext.default().iteration(False):
            pass
        return name in answers

    def launcher():
        sb.step("launcher-opens", lambda: do("SUPER+A", hears=[r"Search apps, windows, actions", r"\d+ of \d+"]))
        sb.step("launcher-finds", lambda: do("type:kit", hears=[r"kitty.*1 of \d+"]))
        sb.step("launcher-next-row", lambda: do("Down", hears=[r"2 of \d+"]))
        sb.step("launcher-nothing-here", lambda: do("type:zzqqxx", hears=[r"to install.*1 of \d"]))
        sb.step("launcher-escape-clears", lambda: do("Escape", hears=[r"\d+ of \d+"]))
        sb.step("launcher-escape-closes", lambda: leaves(panel("launcher")))

        def starts():
            sb.input("key", "SUPER+A")
            sb.wait("the launcher", panel("launcher"), timeout=6)
            got = do("type:kitty", hears=[r"kitty.*1 of"])
            sb.input("key", "Return")
            sb.wait("kitty's window", lambda: any(c.get("class") == "kitty" for c in sb.call("hypr", sb.sid, "clients").get("data") or []), timeout=15)
            return got
        sb.step("launcher-starts-an-app", starts)

    def controls():
        def by_keys():
            at = [stands("the slider")]
            for key in ("Right", "Right"):
                sb.input("key", key)
            return {"at": at, **do("Right", hears=[r"\b\d+\b"])}

        def stage():
            sb.ipc("test", "bluetooth", json.dumps(scn.STAGED_BLUETOOTH))
            return do("SUPER+CTRL+space", hears=[r"Controls"])
        sb.step("controls-open", stage)
        sb.step("controls-walk", lambda: walk("controls", ["Tab", "Tab", "Tab", "Tab"]))
        sb.step("controls-change-a-slider", by_keys)
        sb.step("controls-find-bluetooth", lambda: do("CTRL+F", "type:mx", hears=[r"\d results?|No results"]))
        sb.step("controls-escape", lambda: leaves(panel("controls")))

    def notifications():
        sb.step("notification-arrives", lambda: do(lambda: notify("Mail", "Lunch on Friday", "Does one o'clock work?", ("default", "Open", "yes", "Yes")), hears=[r"Mail\. Lunch on Friday\. Does one o'clock work"]))
        sb.step("notifications-open", lambda: do("SUPER+N", hears=[r"Search notifications", r"\d notifications?"]))
        sb.step("notifications-choose", lambda: do("Down", hears=[r"Lunch on Friday.*1 of \d"]))
        sb.step("notifications-walk", lambda: walk("notifications", ["Tab", "Tab"]))
        sb.step("notifications-escape", lambda: leaves(panel("notifications")))

        def read():
            do("SUPER+N", hears=[r"Search notifications", r"\d notifications?"])
            do("Down", hears=[r"Lunch on Friday.*Right for .*Yes"])
            return do("SHIFT+Return", hears=[r"(^|¶ )Does one o'clock work"])
        sb.step("notification-read", read)
        sb.step("notification-read-escape", lambda: do("Escape", hears=[r"Search notifications"]))

        def answered():
            do("Down", hears=[r"Lunch on Friday.*1 of \d"])
            do("Right", hears=[r"Open"])
            do("Right", hears=[r"Read"])
            do("Right", hears=[r"Yes"])
            sb.input("key", "Return")
            sb.wait("Mail to be told", lambda: answered_with("yes"), timeout=8)
            return {"answered": answers[-1]}
        sb.step("notification-answered", answered)

        def cleared():
            sb.ipc("island", "close")
            notify("Mail", "One more thing", "Bring the plans")
            do("SUPER+N", hears=[r"Search notifications", r"\d notifications?"])
            do("Down", hears=[r"1 of \d"])
            return do("Delete", hears=[r"No notifications|all caught up|\d of \d"])
        sb.step("notification-cleared", cleared)
        sb.step("notifications-close", lambda: leaves(panel("notifications")))

    def settings():
        sb.step("settings-open", lambda: do("SUPER+CTRL+I", hears=[r"Search settings"]))
        for word, row in (("increase contrast", "Increase contrast"), ("reduce motion", "Reduce motion"), ("larger controls", "Larger controls")):
            slug = word.replace(" ", "-")
            sb.step(f"settings-find-{slug}", lambda word=word, row=row: do("CTRL+A", "type:" + word, hears=[rf"({row}).*1 of \d+"]))
            sb.step(f"settings-go-to-{slug}", lambda row=row: do("Return", hears=[rf"({row}).*(checked|switch|on|off)"]))
            sb.step(f"settings-change-{slug}", lambda: do("space", hears=[r"checked|pressed"]))
            sb.step(f"settings-back-to-search-{slug}", lambda: do("CTRL+F", hears=[r"Search settings"]))
        sb.step("settings-escape", lambda: leaves(panel("settings"), 4))

    def shelf():
        return bool(json.loads(sb.ipc("clipshelf", "keys")).get("active"))

    def clipboard():
        def stage():
            shell(kuwai, "collect", "clipboard", "on")
            shell("sh", "-c", "for w in 'first thing copied' 'second thing copied' 'third thing copied'; do printf %s \"$w\" | cliphist store; sleep 0.05; done")
            return do("SUPER+V", hears=[r"Search the clipboard", r"third thing copied.*1 of 3"])
        sb.step("clipboard-open", stage)
        sb.step("clipboard-older", lambda: do("Right", hears=[r"second thing copied.*2 of 3"]))
        sb.step("clipboard-search", lambda: do("type:first", hears=[r"first thing copied.*1 of 1"]))
        sb.step("clipboard-nothing", lambda: do("type:zzz", hears=[r"No results"]))
        def pasted():
            shell("kitty", "--title", "paste-here", "sh", "-c", "read -r line; printf %s \"$line\" > \"$XDG_RUNTIME_DIR/pasted\"; sleep 30", timeout=12)
            do("SUPER+V", hears=[r"1 of 3"])
            do("Right", hears=[r"second thing copied.*2 of 3"])
            sb.input("key", "Return")
            sb.wait("the clipboard to go", lambda: not shelf(), timeout=5)
            time.sleep(1.0)
            sb.input("key", "Return")
            sb.wait("the pasted words", lambda: (folder / "pasted").is_file() and (folder / "pasted").read_text() == "second thing copied", timeout=8)
            return {"pasted": "second thing copied"}
        sb.step("clipboard-escape", lambda: leaves(shelf, 3))
        sb.step("clipboard-paste-an-older-one", pasted)

    def assistant():
        def turned_on():
            shell("python3", "-c", PRETEND_MODEL, os.path.join(state["worktree"], "tests/agent"))
            got = do(lambda: sb.ipc("assistant", "open"), hears=[r"Turn on|Ask the assistant"])
            return got if any("Ask the assistant" in s for s in got["said"]) else do("Return", hears=[r"Ask the assistant"])
        sb.step("assistant-opens", turned_on)
        sb.step("assistant-answers", lambda: do("type:How tall is it", "Return", hears=[r"Answer: The tallest mountain is Everest\. It is 8,849 metres high"], patience=25))
        sb.step("assistant-read-back", lambda: do("SHIFT+Tab", hears=[r"Conversation", r"2 of 2\. Answer"]))
        sb.step("assistant-read-older", lambda: do("Up", hears=[r"1 of 2\. You: How tall is it"]))
        sb.step("assistant-escape", lambda: leaves(lambda: sb.ipc("assistant", "state") == "open"))

    def power():
        sb.step("power-opens", lambda: do("SUPER+BACKSPACE", hears=[r"Power", r"Lock, 1 of \d"]))
        sb.step("power-next", lambda: do("Right", hears=[r"2 of \d"]))
        sb.step("power-escape", lambda: leaves(panel("power")))

    def approval():
        ask = json.dumps({"principal": "agent:kuu-session", "action": "app.press", "steps": [{"label": "Send", "app": "Mail"}]})
        sb.step("approval-asks", lambda: do(lambda: sb.ipc("actConfirm", "submit", ask), hears=[r"Allow 1 change", r"Press .Send. in Mail", r"to use the keyboard"]))
        sb.step("approval-keys", lambda: do("SUPER+CTRL+Return", hears=[r"Enter to allow"]))
        sb.step("approval-denied", lambda: do("Escape", hears=[r"Denied"]))

    def screenshot():
        def taken():
            shell("kitty", "--title", "shot-me", "sh", "-c", "sleep 60", timeout=12)
            return do("SUPER+CTRL+ALT+P", hears=[r"Screenshot"])
        sb.step("screenshot-of-the-window", taken)

    def aids():
        def magnified():
            got = do("Right", hears=[r"1\.5"])
            sb.wait("the magnifier", lambda: (sb.call("hypr", sb.sid, "getoption", "cursor:zoom_factor").get("data") or {}).get("float") == 1.5, timeout=5)
            return got
        sb.step("aids-open-settings", lambda: do("SUPER+CTRL+I", hears=[r"Search settings"]))
        sb.step("aids-find-the-magnifier", lambda: do("type:magnifier", hears=[r"Magnifier.*1 of \d"]))
        sb.step("aids-go-to-it", lambda: do("Return", hears=[r"Magnifier", r"Off"]))
        sb.step("aids-magnify", magnified)
        sb.step("aids-back-to-normal", lambda: do("Left", hears=[r"Off"]))
        sb.step("aids-screen-reader", lambda: do("SHIFT+Tab", hears=[r"Screen reader check box checked"]))
        sb.step("aids-escape", lambda: leaves(panel("settings"), 4))

    def setup():
        def opened():
            sb.input("key", "SUPER+A")
            sb.wait("the launcher", panel("launcher"), timeout=6)
            do("type:welcome", hears=[r"Welcome.*1 of"])
            return do("Return", hears=[r"Welcome"])
        sb.step("setup-opens", opened)
        sb.step("setup-walk", lambda: walk("setup", ["Tab", "Tab", "Tab"]))
        sb.step("setup-turn-one-on", lambda: do("space", hears=[r"checked"]))
        sb.step("setup-escape", lambda: leaves(lambda: sb.ipc("island", "state").split(" ")[0] in ("welcome", "launcher")))

    def welcome():
        sb.step("welcome-opens", lambda: do(lambda: sb.ipc("island", "open", "welcome"), hears=[r"Welcome"]))
        sb.step("welcome-walk", lambda: walk("welcome", ["Tab", "Tab", "Tab"]))
        sb.step("welcome-escape", lambda: leaves(panel("welcome")))

    def lock():
        def state():
            return sb.ipc("lock", "state")
        sb.step("lock-says-so", lambda: do(lambda: sb.ipc("lock", "lock"), hears=[r"Locked", r"Enter password"]))
        sb.step("lock-hides-what-is-typed", lambda: do("type:nope", never=[r"\bn\b", r"\bo\b", r"nope"]))
        sb.step("lock-wrong-password", lambda: do("Return", hears=[r"Checking|password", r"wrong|try again|incorrect|not right"]))
        sb.step("lock-is-private", lambda: do(lambda: notify("Mail", "A private subject", "Private words"), never=[r"private"]))

        def opens():
            got = do("type:open", "Return", hears=[r"Unlocked"], never=[r"\bopen\b"])
            if state() != "unlocked":
                raise scn.ScenarioFailed("still locked")
            return got
        sb.step("lock-opens", opens)

    return {f.__name__: f for f in (launcher, controls, notifications, settings, clipboard, assistant, power, approval, screenshot, setup, welcome, aids, lock)}


def scenario_reader(sb):
    """Ten everyday journeys and the lock with a real screen reader: what Orca says, focus, Escape, nothing said twice."""
    import kuwai_sandbox_scenarios as scn
    sb.whole = True
    sb.park()
    todo = everyday(sb, scn)
    only = [w for w in os.environ.get("KUWAI_READER_JOURNEYS", "").split(",") if w]
    failed = []
    for name, journey in todo.items():
        if only and name not in only:
            continue
        try:
            journey()
        except scn.ScenarioFailed as exc:
            failed.append(f"{name}: {exc}")
            sb.ipc("test", "clear")
            sb.ipc("island", "close")
            sb.ipc("assistant", "close")
            if sb.ipc("lock", "state") != "unlocked":
                sb.input("text", "open")
                sb.input("key", "Return")
                sb.wait("the desktop back", lambda: sb.ipc("lock", "state") == "unlocked", timeout=15)
    if failed:
        raise scn.ScenarioFailed("; ".join(failed))
