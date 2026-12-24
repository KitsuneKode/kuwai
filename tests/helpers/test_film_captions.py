"""The subtitles button of a film's page, pressed on fake accessibility trees: no bus, no browser."""
import subprocess
import sys
from pathlib import Path
from types import SimpleNamespace

import pytest

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "lib"))

import kuwai_film_captions as cc  # noqa: E402

TITLE = "Demo film - YouTube — Zen Browser"
YOUTUBE = {"class": "ytp-subtitles-button ytp-button"}
LIVE = ("SHOWING", "VISIBLE", "ENABLED", "SENSITIVE")


class Names:
    def __getattr__(self, name):
        return name


class Node:
    def __init__(self, role, name="", kids=(), states=LIVE, attrs=None, pid=0, works=True):
        self.role, self.name, self.kids, self.pid = role, name, list(kids), pid
        self.states, self.attrs, self.works, self.pressed = set(states), attrs or {}, works, 0

    def get_child_count(self):
        return len(self.kids)

    def get_child_at_index(self, i):
        return self.kids[i]

    def get_process_id(self):
        return self.pid

    def get_name(self):
        return self.name

    def get_role(self):
        return self.role

    def get_attributes(self):
        return self.attrs

    def get_state_set(self):
        return SimpleNamespace(contains=lambda s: s in self.states)

    def clear_cache(self):
        pass

    def get_collection_iface(self):
        return None

    def get_action_iface(self):
        return SimpleNamespace(get_n_actions=lambda: 1, do_action=self.act)

    def act(self, index):
        self.pressed += 1
        if self.works:
            self.states ^= {"PRESSED"}
        return True


def page(*nodes, title=TITLE, pid=42, windows=1):
    docs = [Node("FRAME", title, [Node("PANEL", kids=[Node("DOCUMENT_WEB", "film", nodes)])]) for _ in range(windows)]
    desktop = Node("DESKTOP_FRAME", kids=[Node("APPLICATION", "other", pid=7), Node("APPLICATION", "Zen", docs, pid=pid)])
    api = SimpleNamespace(Role=Names(), StateType=Names(), get_desktop=lambda i: desktop)
    ticks = iter(x / 100 for x in range(100000))
    return cc.Page(api, clock=lambda: next(ticks))


def run(p, pid=42, title=TITLE):
    return p.press(p.switch(p.document(p.window(pid, title), sleep=lambda s: None)), sleep=lambda s: None)


def button(name="", role="PUSH_BUTTON", **more):
    return Node(role, name, **more)


def code(p, **more):
    with pytest.raises(cc.Stop) as stop:
        run(p, **more)
    return stop.value.code


def test_the_sites_own_switch_is_pressed_in_any_language_and_says_on_then_off():
    b = button("Untertitel (Tastenkürzel c)", attrs=YOUTUBE)
    p = page(button("Like"), b)
    assert run(p) == "on"
    assert run(p) == "off"
    assert b.pressed == 2


@pytest.mark.parametrize("name", ["Subtitles", "Turn on captions", "Closed captions (c)", "CC",
                                  "Subtitles/closed captions keyboard shortcut c", "Captions off"])
def test_a_switch_known_only_by_its_name_counts(name):
    assert run(page(button("Play"), button(name, "TOGGLE_BUTTON"))) == "on"


@pytest.mark.parametrize("name", ["Remove all subtitles from my account", "Buy captions", "Upload subtitles"])
def test_a_button_that_only_mentions_subtitles_is_never_pressed(name):
    b = button(name)
    assert code(page(b)) == cc.MENU and b.pressed == 0


def test_a_menu_a_missing_switch_and_two_switches_each_say_so_and_press_nothing():
    menu = button("Audio & Subtitles", states=(*LIVE, "HAS_POPUP"))
    assert code(page(menu)) == cc.MENU and not menu.pressed
    assert code(page(button("Like"))) == cc.MISSING
    gone = button("Subtitles/closed captions unavailable", attrs=YOUTUBE)
    assert code(page(gone)) == cc.MISSING and not gone.pressed
    two = [button("Subtitles"), button("Captions")]
    assert code(page(*two)) == cc.UNSURE and not any(b.pressed for b in two)


def test_only_the_named_window_of_that_process_is_read():
    b = button("Subtitles")
    assert code(page(b), pid=43) == cc.BLIND
    assert code(page(b), title="Another film") == cc.BLIND
    assert code(page(b, windows=2)) == cc.UNSURE
    assert b.pressed == 0


def test_a_press_that_changes_nothing_visible_is_not_called_on():
    assert run(page(button("Subtitles", works=False))) == "pressed"


@pytest.mark.parametrize("args", [[], ["x", "t"], ["1", ""], ["1"], ["1", "t", "u"]])
def test_wrong_arguments_touch_no_bus(args):
    got = subprocess.run([sys.executable, "-I", ROOT / "lib/kuwai_film_captions.py", *args], capture_output=True, timeout=20)
    assert got.returncode == 64
