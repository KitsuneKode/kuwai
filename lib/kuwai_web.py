"""The browser on a private desktop, read as text over the DevTools protocol and changed only by approved steps.

It talks to the browser through a pipe, so no port is open that a page or another program could reach. A page is told in
reading order as rows like the ones lib/kuwai_elements.py makes, so both are shown, approved and checked the same way.
A row is tied to its document: after a page loads anew none of the old ones fit. Password fields are left out.
"""
import json
import os
import select
import subprocess
import threading
import time
from urllib.parse import urlsplit

from kuwai_elements import MAX_STEPS, Stop, stamp

BROWSERS = ("google-chrome-stable", "google-chrome", "chromium", "brave", "microsoft-edge-stable")
FLAGS = ("--remote-debugging-pipe", "--no-first-run", "--no-default-browser-check", "--password-store=basic", "--disable-sync")
PREFERENCES = {"credentials_enable_service": False, "profile": {"password_manager_enabled": False}, "translate": {"enabled": False}}
SCHEMES = ("http", "https", "file")
ASK_S = 6.0
LOAD_S = 12.0
STEP_S = 2.0
BATCH_S = 25.0
MAX_ROWS = 1500
TEXT_CHARS = 400
VALUE_CHARS = 80
MAX_OPTIONS = 12
MAX_TROUBLE = 20
KINDS = {
    "button": ("button", "press"), "link": ("link", "press"), "tab": ("tab", "press"), "menuitem": ("menuitem", "press"), "DisclosureTriangle": ("button", "press"),
    "checkbox": ("check", "check"), "switch": ("switch", "check"), "radio": ("radio", "check"), "menuitemcheckbox": ("menucheck", "check"),
    "menuitemradio": ("menucheck", "check"), "textbox": ("entry", "fill"), "searchbox": ("entry", "fill"), "spinbutton": ("entry", "fill"),
    "combobox": ("choice", "fill"), "listbox": ("choice", "fill"),
}
INLINE = {"StaticText", "strong", "emphasis", "code", "mark", "subscript", "superscript", "time", "none", "generic", "insertion", "deletion", "LabelText", "abbr"}
SKIPPED = {"InlineTextBox", "MenuListPopup", "option", "ListMarker"}
CHOOSE = """function(want) {
  const found = [...this.options].filter(o => !o.disabled && o.label.trim() === want);
  if (found.length !== 1) return false;
  found[0].selected = true;
  this.dispatchEvent(new Event("input", {bubbles: true}));
  this.dispatchEvent(new Event("change", {bubbles: true}));
  return true;
}"""


class Gone(Exception):
    """The browser ended or doesn't answer."""


class Refused(Exception):
    """The browser said no to one request."""


def allowed(url):
    if url == "about:blank":
        return True
    try:
        parts = urlsplit(url)
        return parts.scheme in SCHEMES and bool(parts.hostname or parts.scheme == "file") and url.isprintable() and len(url) <= 2048
    except ValueError:
        return False


def worth(node, key):
    return (node.get(key) or {}).get("value")


def outline(nodes, attributes):
    """The rows of one document: what is read as running text in one piece, and each control by itself."""
    by_id = {n["nodeId"]: n for n in nodes}
    rows, words, same = [], [], {}

    def flush():
        text = " ".join("".join(words).split())
        words.clear()
        if text:
            add(dict(name=text[:TEXT_CHARS], role="text"), None, "")

    def add(row, node, full):
        about = (row["role"], row["name"]) if node is None else ("node", node["backendDOMNodeId"])
        same[about] = same.get(about, 0) + 1
        rows.append((row, (*about, same[about]), node and node["backendDOMNodeId"], full))

    def control(node, role, name):
        kind, does = KINDS[role]
        props = {p["name"]: (p.get("value") or {}).get("value") for p in node.get("properties", [])}
        has = attributes(node["backendDOMNodeId"]) if does == "fill" or kind == "button" else {}
        if has.get("type") == "password":
            add(dict(name=name[:120] or "Password", role="password"), node, None)
            return
        row, full = dict(name=name[:120], role=kind), None
        if has.get("type") == "file":
            row["role"], does = "file", "fill"
        if does == "fill":
            full = str(worth(node, "value") or "")
            if kind == "choice":
                if has.get("tag") == "select":
                    row["options"] = [worth(o, "name") or "" for o in below(node) if worth(o, "role") == "option"]
                else:
                    row["role"] = "entry"
        if does == "check":
            row["checked"] = props.get("checked") in ("true", True)
        if props.get("disabled"):
            row["disabled"] = True
        elif not (does == "fill" and props.get("readonly")) and "multiple" not in has:
            row["action"] = does
        add(row, node, full)

    def below(node):
        for child in node.get("childIds", []):
            if child in by_id:
                yield by_id[child]
                yield from below(by_id[child])

    def walk(node):
        role, name = worth(node, "role") or "", str(worth(node, "name") or "")
        if node.get("ignored"):
            role = "none"
        if role in SKIPPED:
            return
        if role == "StaticText":
            words.append(name)
            return
        if role in KINDS and node.get("backendDOMNodeId"):
            flush()
            control(node, role, " ".join(name.split()))
            return
        if role == "heading":
            flush()
            if name.strip():
                add(dict(name=" ".join(name.split())[:TEXT_CHARS], role="heading"), None, "")
            for part in below(node):
                if worth(part, "role") in KINDS and not part.get("ignored"):
                    walk(part)
            words.clear()
            return
        if role == "image" and name.strip():
            words.append(f" [image: {name.strip()}] ")
            return
        apart = role not in INLINE
        if apart and role not in ("cell", "gridcell", "columnheader", "rowheader"):
            flush()
        for child in node.get("childIds", []):
            if child in by_id:
                walk(by_id[child])
        if role in ("cell", "gridcell", "columnheader", "rowheader"):
            words.append(" | ")
        elif apart:
            if role == "row" and words and words[-1] == " | ":
                words.pop()
            flush()
    for node in nodes:
        if not node.get("parentId"):
            walk(node)
    flush()
    labels = {row["name"].casefold() for row, _, node, _ in rows if node}
    return [r for r in rows if r[0]["role"] != "text" or r[0]["name"].rstrip(" :*").casefold() not in labels][:MAX_ROWS]


class Browser:
    def __init__(self, env, home, interrupted):
        self.env = env
        self.home = home
        self.interrupted = interrupted
        self.proc = None
        self.lock = threading.Lock()

    def answer(self, req):
        with self.lock:
            try:
                return dict(ok=True, **self._answer(req))
            except Stop as stop:
                return {"ok": False, "code": str(stop)}
            except Refused as exc:
                return {"ok": False, "code": "page_failed", "message": str(exc)}
            except (Gone, OSError, KeyError, ValueError, TypeError):
                self.close()
                return {"ok": False, "code": "structure_unavailable", "message": "The browser didn't answer. Look before you retry."}

    def _answer(self, req):
        if "steps" in req:
            return self.change(req)
        url = req.get("url")
        if url is not None and not allowed(url):
            raise Stop("bad_url")
        if self.proc is None or self.proc.poll() is not None:
            if url is None:
                raise Stop("no_page")
            self.start()
        if req.get("generation") != self.generation:
            self.generation = req.get("generation")
            self.trouble.clear()
        self.pump(0)
        if req.get("page"):
            self.page = next((t for t in self.pages if t[:8] == req["page"]), None) or self._stop("ambiguous_or_gone")
        if url is not None:
            self.go(url)
        query, end = req.get("query", "").casefold(), time.monotonic() + req.get("wait", 0)
        while True:
            view = self.view()
            if query and not any(query in r["name"].casefold() for r in view["controls"]) and time.monotonic() < end and not self.interrupted(req):
                self.pump(.2)
                continue
            view["trouble"], self.trouble = self.trouble, []
            return view

    @staticmethod
    def _stop(code):
        raise Stop(code)

    def start(self):
        exe = next((p for p in (f"/usr/bin/{name}" for name in BROWSERS) if os.access(p, os.X_OK)), None) or self._stop("no_browser")
        self.close()
        profile = os.path.join(self.home, ".web")
        os.makedirs(os.path.join(profile, "Default"), exist_ok=True)
        prefs = os.path.join(profile, "Default/Preferences")
        if not os.path.exists(prefs):
            with open(prefs, "w", encoding="utf-8") as f:
                json.dump(PREFERENCES, f)
        theirs, self.out = os.pipe()
        self.inp, answers = os.pipe()
        try:
            self.proc = subprocess.Popen(["/usr/bin/bash", "-c", f'exec 3<&{theirs} 4>&{answers}; exec "$@"', "bash", "/usr/bin/choom", "-n", "400", "--",
                                          exe, *FLAGS, "--user-data-dir=" + profile, "about:blank"], env=self.env, pass_fds=(theirs, answers),
                                         stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True)
        finally:
            os.close(theirs)
            os.close(answers)
        self.buffer, self.asked, self.waiting = b"", 0, []
        self.pages, self.page, self.trouble, self.loading, self.dialogs, self.generation = {}, None, [], set(), {}, None
        self.call("Target.setDiscoverTargets", discover=True, timeout=20)
        self.call("Target.setAutoAttach", autoAttach=True, waitForDebuggerOnStart=False, flatten=True)
        end = time.monotonic() + ASK_S
        while not self.pages and time.monotonic() < end:
            self.pump(.1)
        if not self.pages:
            raise Gone

    def close(self):
        if self.proc is None:
            return
        for fd in (self.inp, self.out):
            os.close(fd)
        try:
            self.proc.terminate()
            self.proc.wait(2)
        except subprocess.TimeoutExpired:
            self.proc.kill()
            self.proc.wait()
        self.proc = None

    def _receive(self, seconds):
        while b"\0" not in self.buffer:
            if not select.select([self.inp], [], [], max(0, seconds))[0]:
                return None
            chunk = os.read(self.inp, 1 << 20)
            if not chunk:
                raise Gone
            self.buffer += chunk
        one, _, self.buffer = self.buffer.partition(b"\0")
        return json.loads(one)

    def pump(self, seconds):
        """Hears what the browser has to say for this long."""
        end = time.monotonic() + seconds
        while (heard := self._receive(end - time.monotonic())) is not None:
            self.event(heard)
            if time.monotonic() > end + .5:
                break
        self.settle_in()

    def settle_in(self):
        while self.waiting:
            session = self.waiting.pop(0)
            for domain in ("Page", "Runtime", "Log", "DOM", "Accessibility"):
                self.call(domain + ".enable", session)

    def call(self, method, session=None, timeout=ASK_S, **params):
        self.asked += 1
        mine, doc = self.asked, {"id": self.asked, "method": method, "params": params}
        if session:
            doc["sessionId"] = session
        os.write(self.out, json.dumps(doc).encode() + b"\0")
        end = time.monotonic() + timeout
        while (heard := self._receive(end - time.monotonic())) is not None:
            if heard.get("id") != mine:
                self.event(heard)
                if session in self.dialogs and method != "Page.handleJavaScriptDialog":
                    raise Refused("a dialog is open")
                continue
            if "error" in heard:
                raise Refused(str(heard["error"].get("message"))[:200])
            return heard["result"]
        raise Gone

    def event(self, heard):
        method, p, session = heard.get("method"), heard.get("params", {}), heard.get("sessionId")
        if method == "Target.attachedToTarget":
            info = p["targetInfo"]
            if info["type"] == "page":
                self.pages[info["targetId"]] = dict(session=p["sessionId"], title=info["title"], url=info["url"])
                self.page = info["targetId"]
                self.waiting.append(p["sessionId"])
        elif method == "Target.targetInfoChanged" and p["targetInfo"]["targetId"] in self.pages:
            self.pages[p["targetInfo"]["targetId"]].update(title=p["targetInfo"]["title"], url=p["targetInfo"]["url"])
        elif method == "Target.targetDestroyed" and self.pages.pop(p["targetId"], None):
            if self.page == p["targetId"]:
                self.page = next(reversed(self.pages), None)
        elif method == "Page.frameStartedLoading":
            self.loading.add((session, p["frameId"]))
        elif method in ("Page.frameStoppedLoading", "Page.frameDetached"):
            self.loading.discard((session, p["frameId"]))
        elif method == "Page.javascriptDialogOpening":
            self.dialogs[session] = p
        elif method == "Page.javascriptDialogClosed":
            self.dialogs.pop(session, None)
        elif method == "Runtime.exceptionThrown":
            details = p["exceptionDetails"]
            self.note("error", (details.get("exception") or {}).get("description") or details.get("text"), details.get("url"), details.get("lineNumber"))
        elif method == "Runtime.consoleAPICalled" and p["type"] in ("error", "warning", "assert"):
            self.note(p["type"], " ".join(str(a.get("value", a.get("description", ""))) for a in p["args"]))
        elif method == "Log.entryAdded" and p["entry"]["level"] == "error" and not str(p["entry"].get("url")).endswith("/favicon.ico"):
            self.note("error", p["entry"]["text"], p["entry"].get("url"))

    def note(self, kind, text, url=None, line=None):
        where = f" ({url}{'' if line is None else ':' + str(line + 1)})" if url else ""
        said = {"kind": kind, "text": " ".join(str(text or "").split())[:300] + where[:200]}
        if said not in self.trouble:
            self.trouble = [*self.trouble, said][-MAX_TROUBLE:]

    @property
    def session(self):
        if self.page not in self.pages:
            raise Stop("no_page")
        return self.pages[self.page]["session"]

    def go(self, url):
        session = self.session
        got = self.call("Page.navigate", session, timeout=LOAD_S, url=url)
        if got.get("errorText"):
            raise Refused(got["errorText"])
        if got.get("loaderId"):
            self.loading.add((session, got["frameId"]))
        self.loaded(LOAD_S)

    def loaded(self, seconds):
        """Until the page has stopped loading and drawn what it loaded, or for this long."""
        end = time.monotonic() + seconds
        while time.monotonic() < end:
            self.pump(.06)
            if self.dialogs.get(self.session) or not any(s == self.session for s, _ in self.loading):
                return

    def attributes(self, session):
        def of(node):
            told = self.call("DOM.describeNode", session, backendNodeId=node)["node"]
            pairs = told.get("attributes", [])
            return {**dict(zip(pairs[::2], pairs[1::2])), "tag": told["nodeName"].lower()}
        return of

    def view(self):
        """The page now: its rows for the agent, and beside each the node it stands for."""
        session, info = self.session, self.pages[self.page]
        self.loaded(.5)
        dialog = self.dialogs.get(session)
        if dialog:
            rows = [(dict(name=dialog["message"][:TEXT_CHARS] or "Dialog", role="text"), ("said",), None, "")]
            if dialog["type"] != "alert":
                rows.append((dict(name="Cancel", role="button", action="press"), ("dialog", dialog["message"], False), False, ""))
            rows.append((dict(name="OK", role="button", action="press"), ("dialog", dialog["message"], True), True, ""))
            document = "dialog"
        else:
            tree = self.call("Page.getFrameTree", session)["frameTree"]
            document, rows, title = tree["frame"]["loaderId"], [], ""
            for frame in self.frames(tree):
                try:
                    nodes = self.call("Accessibility.getFullAXTree", session, frameId=frame["id"])["nodes"]
                    title = title or str(worth(nodes[0], "name") or "") if nodes else title
                    rows += [(row, (frame["loaderId"], *key), node, full) for row, key, node, full in outline(nodes, self.attributes(session))]
                except Refused:
                    continue
            info["title"] = title or info["title"]
        return self.told(info, document, rows)

    def frames(self, tree):
        yield tree["frame"]
        for child in tree.get("childFrames", []):
            yield from self.frames(child)

    def told(self, info, document, rows):
        from kuwai_kuu_atspi import SECRET_LABEL
        controls, self.nodes = [], {}
        for row, key, node, full in rows[:MAX_ROWS]:
            row = dict(row, ref=stamp(self.page, *key, row["role"])[:8])
            if row["ref"] in self.nodes:
                continue
            if full and not SECRET_LABEL.search(row["name"]):
                row["value"] = full[:VALUE_CHARS]
            guard = stamp(document, info["url"].partition("#")[0], row, full)
            self.nodes[row["ref"]] = (row, guard, node, full)
            shown = dict(row, guard=guard)
            if len(row.get("options", ())) > MAX_OPTIONS:
                shown["options"] = [*row["options"][:MAX_OPTIONS], "…"]
            controls.append(shown)
        return dict(window="web:" + self.page[:8], title=(info["title"] or info["url"])[:120], url=info["url"][:300], cut=len(rows) > MAX_ROWS, controls=controls,
                    pages=[dict(window="web:" + t[:8], title=(p["title"] or p["url"])[:120]) for t, p in self.pages.items() if t != self.page])

    def change(self, req):
        """The approved steps in order, none of them unless all still are what was approved."""
        if self.proc is None or self.proc.poll() is not None:
            raise Stop("stale_target")
        self.pump(0)
        self.page = next((t for t in self.pages if "web:" + t[:8] == req["window"]), None) or self._stop("ambiguous_or_gone")
        page, steps = self.page, req["steps"]
        first = now = self.view()
        begun = dict(self.nodes)
        if not isinstance(steps, list) or not 1 <= len(steps) <= MAX_STEPS or any(begun.get(s["ref"], (0, 0))[1] != s["guard"] for s in steps):
            raise Stop("stale_target")
        known, end, done, state, touched = set(self.pages), time.monotonic() + BATCH_S, 0, "done", set()
        for step in steps:
            ref = step["ref"]
            if done:
                held, was = self.nodes.get(ref), begun[ref]
                if set(self.pages) != known:
                    state = "windows"
                elif not held or held[0].get("action") != was[0]["action"] or ref not in touched and (held[3], held[0].get("checked")) != (was[3], was[0].get("checked")):
                    state = "stale"
                elif time.monotonic() > end:
                    state = "slow"
                if state != "done":
                    break
            if self.interrupted(req):
                raise Stop("person_has_it")
            before = {k: v[0] for k, v in self.nodes.items()}
            covered = not self.act(self.nodes[ref], step.get("value"))
            touched.add(ref)
            now, sure = self.after(req, page, known, before, ref, step.get("value"), covered)
            if not sure:
                state = "covered" if covered else "unsure"
                break
            done += 1
        if set(self.pages) - known:
            self.pump(.3)
        opened = [dict(id="web:" + t[:8], title=(self.pages[t]["title"] or self.pages[t]["url"] or "new page")[:120]) for t in self.pages if t not in known]
        trouble, self.trouble = self.trouble, []
        return dict(state=state, done=done, before=first["controls"], view=now, opened=opened, trouble=trouble)

    def after(self, req, page, known, before, ref, value, covered):
        end, last = time.monotonic() + (.2 if covered else STEP_S), None
        while True:
            self.pump(.05)
            if self.interrupted(req):
                raise Stop("person_has_it")
            if page not in self.pages:
                return None, True
            self.page = page
            if any(s == self.session for s, _ in self.loading):
                self.loaded(LOAD_S)
            now = self.view()
            shown = {k: v[0] for k, v in self.nodes.items()}
            held = self.nodes.get(ref)
            if value is None:
                sure = shown != before or set(self.pages) != known
            else:
                sure = held is None or (held[0].get("checked") == value if type(value) is bool else self.holds(held, value))
            if time.monotonic() > end or sure and shown == last:
                return now, sure and not covered
            last = shown

    @staticmethod
    def holds(held, value):
        return held[3] == value or held[0]["role"] == "file" and os.path.basename(value) in held[3]

    def act(self, held, value):
        """Does one step as a person would. False when something else lies over the control."""
        row, _, node, _ = held
        session, op = self.session, row.get("action")
        if node in (True, False):
            self.call("Page.handleJavaScriptDialog", session, accept=node)
            return True
        if op == "press" and value is None or op == "check" and type(value) is bool:
            return op == "check" and row["checked"] == value or self.click(session, node)
        if op != "fill" or not isinstance(value, str) or len(value) > 512:
            raise Stop("bad_action")
        if row["role"] == "file":
            if not os.path.isfile(value):
                raise Stop("no_such_file")
            self.call("DOM.setFileInputFiles", session, files=[value], backendNodeId=node)
        elif "options" in row:
            thing = self.call("DOM.resolveNode", session, backendNodeId=node)["object"]["objectId"]
            self.call("Runtime.callFunctionOn", session, functionDeclaration=CHOOSE, objectId=thing, arguments=[{"value": value}], returnByValue=True)
        else:
            self.call("DOM.focus", session, backendNodeId=node)
            for kind in ("rawKeyDown", "keyUp"):
                self.call("Input.dispatchKeyEvent", session, type=kind, key="a", code="KeyA", windowsVirtualKeyCode=65, modifiers=2,
                          **({"commands": ["selectAll"]} if kind == "rawKeyDown" else {}))
            if value:
                self.call("Input.insertText", session, text=value)
            else:
                for kind in ("rawKeyDown", "keyUp"):
                    self.call("Input.dispatchKeyEvent", session, type=kind, key="Backspace", code="Backspace", windowsVirtualKeyCode=8)
        return True

    def click(self, session, node):
        try:
            self.call("DOM.scrollIntoViewIfNeeded", session, backendNodeId=node)
            quad = self.call("DOM.getContentQuads", session, backendNodeId=node)["quads"][0]
        except (Refused, IndexError):
            return False
        x, y = sum(quad[::2]) / 4, sum(quad[1::2]) / 4
        view = self.call("Page.getLayoutMetrics", session)["cssVisualViewport"]
        hit = self.call("DOM.getNodeForLocation", session, x=round(x + view["pageX"]), y=round(y + view["pageY"]), includeUserAgentShadowDOM=False)["backendNodeId"]
        if not self.related(session, node, hit):
            return False
        for kind, down in (("mouseMoved", 0), ("mousePressed", 1), ("mouseReleased", 0)):
            try:
                self.call("Input.dispatchMouseEvent", session, timeout=1.5, type=kind, x=x, y=y, button="left" if kind != "mouseMoved" else "none", buttons=down, clickCount=int(kind != "mouseMoved"))
            except (Gone, Refused):
                if self.proc.poll() is not None:
                    raise Gone from None
                return True
        return True

    def related(self, session, node, hit):
        """Whether a press at that point reaches the control: the same node, one inside it, or its label."""
        one, other = (self.call("DOM.resolveNode", session, backendNodeId=n)["object"]["objectId"] for n in (node, hit))
        said = self.call("Runtime.callFunctionOn", session, objectId=one, arguments=[{"objectId": other}], returnByValue=True,
                         functionDeclaration="function(o) { return this === o || this.contains(o) || [...this.labels || []].some(l => l.contains(o)) }")
        return said["result"].get("value") is True
