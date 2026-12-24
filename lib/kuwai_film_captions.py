"""Press the subtitles button of the page a film plays on, through accessibility.

Run isolated: python -I kuwai_film_captions.py PID TITLE
Finds the one window of PID called TITLE, then the one subtitles switch on its page, and presses it.
No key is sent and no focus moves. Prints on, off or pressed.
Exit 3: the browser shows no page to other programs. Exit 4: no subtitles switch there.
Exit 5: the site has a subtitles menu, not a switch. Exit 6: more than one window or switch fits.
"""
import re
import sys
import time

BLIND, MISSING, MENU, UNSURE = 3, 4, 5, 6
MAX_CHILDREN = 200
MAX_MATCHES = 400
MAX_NODES = 1500
SECONDS = 5.0
WAKE_SECONDS = 2.5
SETTLE_SECONDS = 0.6
KNOWN = {"ytp-subtitles-button"}
WORDS = r"(?:subtitles|closed captions|captions|cc)"
SWITCH = re.compile(rf"^(?:(?:turn|switch|toggle|show|hide)\s+(?:on\s+|off\s+)?)?{WORDS}"
                    rf"(?:\s*/\s*{WORDS})?(?:\s+(?:on|off))?(?:\s+keyboard shortcut \w)?(?:\s*\(\w\))?$", re.I)
NONE_HERE = re.compile(r"unavailable|not available", re.I)
MENU_NAME = re.compile(r"\b(?:subtitles|captions)\b", re.I)


class Stop(Exception):
    def __init__(self, code):
        super().__init__(code)
        self.code = code


def load_atspi():
    import gi

    gi.require_version("Atspi", "2.0")
    from gi.repository import Atspi

    Atspi.set_timeout(800, 1500)
    Atspi.init()
    return Atspi


class Page:
    def __init__(self, atspi, clock=time.monotonic):
        self.a = atspi
        self.clock = clock
        self.deadline = clock() + SECONDS
        self.buttons = [getattr(atspi.Role, n) for n in ("PUSH_BUTTON", "TOGGLE_BUTTON")]

    def children(self, node):
        for i in range(min(node.get_child_count(), MAX_CHILDREN)):
            child = node.get_child_at_index(i)
            if child is not None:
                yield child

    def has(self, node, *states):
        got = node.get_state_set()
        return all(got.contains(getattr(self.a.StateType, s)) for s in states)

    def window(self, pid, title):
        found = []
        for app in self.children(self.a.get_desktop(0)):
            try:
                if app.get_process_id() != pid:
                    continue
                found += [w for w in self.children(app) if (w.get_name() or "").strip() == title]
            except Exception:
                continue
        if len(found) > 1:
            raise Stop(UNSURE)
        if not found:
            raise Stop(BLIND)
        return found[0]

    def walk(self, node, wanted, state="VISIBLE", into=lambda role: True):
        todo, seen = [node], 0
        while todo:
            node = todo.pop()
            seen += 1
            if seen > MAX_NODES or self.clock() > self.deadline:
                return
            try:
                role = node.get_role()
                if role in wanted:
                    yield node
                if into(role) and self.has(node, state):
                    todo += reversed(list(self.children(node)))
            except Exception:
                continue

    def document(self, window, sleep=time.sleep):
        web = self.a.Role.DOCUMENT_WEB
        wait_until = self.clock() + WAKE_SECONDS
        while True:
            window.get_attributes()
            shown = [d for d in self.walk(window, [web], "SHOWING", lambda role: role != web) if self.has(d, "SHOWING")]
            if shown:
                break
            if self.clock() > wait_until:
                raise Stop(BLIND)
            sleep(0.25)
            window.clear_cache()
        if len(shown) > 1:
            raise Stop(UNSURE)
        return shown[0]

    def every_button(self, doc):
        try:
            kind = self.a.CollectionMatchType
            rule = self.a.MatchRule.new(self.a.StateSet.new([]), kind.ALL, None, kind.ALL,
                                        self.buttons, kind.ANY, None, kind.ALL, False)
            found = doc.get_collection_iface().get_matches(rule, self.a.CollectionSortOrder.CANONICAL, MAX_MATCHES, True)
        except Exception:
            found = None
        return found or list(self.walk(doc, self.buttons))

    def switch(self, doc):
        known, named, menus = [], [], False
        for button in self.every_button(doc):
            if self.clock() > self.deadline:
                break
            try:
                name = " ".join((button.get_name() or "").split())
                classes = set((button.get_attributes() or {}).get("class", "").split())
                ours = bool(classes & KNOWN)
                if not ours and not MENU_NAME.search(name) and not SWITCH.match(name):
                    continue
                if NONE_HERE.search(name) or not self.has(button, "VISIBLE", "ENABLED", "SENSITIVE"):
                    continue
                if self.has(button, "HAS_POPUP") or not (ours or SWITCH.match(name)):
                    menus = True
                else:
                    (known if ours else named).append(button)
            except Exception:
                continue
        found = known or named
        if len(found) > 1:
            raise Stop(UNSURE)
        if not found:
            raise Stop(MENU if menus else MISSING)
        return found[0]

    def press(self, button, sleep=time.sleep):
        before = self.has(button, "PRESSED")
        action = button.get_action_iface()
        if action is None or action.get_n_actions() < 1 or not action.do_action(0):
            raise Stop(MISSING)
        sleep(SETTLE_SECONDS)
        try:
            button.clear_cache()
            after = self.has(button, "PRESSED")
        except Exception:
            return "pressed"
        return "pressed" if after == before else "on" if after else "off"


def main(argv):
    if len(argv) != 2 or not argv[0].isdigit() or not argv[1].strip():
        return 64
    try:
        page = Page(load_atspi())
        print(page.press(page.switch(page.document(page.window(int(argv[0]), argv[1].strip())))))
        return 0
    except Stop as stop:
        return stop.code
    except Exception:
        return BLIND


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
