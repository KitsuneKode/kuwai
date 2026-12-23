"""The read-only AT-SPI probe against fake accessibility trees: no bus, no display, no actions."""
import io
import json
import subprocess
import sys
import time
from pathlib import Path
from types import SimpleNamespace

import pytest

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "lib"))

import kuwai_kuu_atspi as probe  # noqa: E402

ROLE_NAMES = (
    "PUSH_BUTTON TOGGLE_BUTTON CHECK_BOX RADIO_BUTTON MENU_ITEM CHECK_MENU_ITEM RADIO_MENU_ITEM "
    "MENU LINK PAGE_TAB COMBO_BOX SPIN_BUTTON SLIDER LIST_ITEM ENTRY TEXT PASSWORD_TEXT TERMINAL "
    "LABEL STATIC HEADING PARAGRAPH CAPTION STATUS_BAR NOTIFICATION ALERT FRAME APPLICATION "
    "DESKTOP_FRAME PANEL FILLER DOCUMENT_WEB"
).split()
STATE_NAMES = "ACTIVE FOCUSED SHOWING EDITABLE DEFUNCT".split()
FORBIDDEN = []
READS = []


def namespace(names):
    return SimpleNamespace(**{n: f"{n}" for n in names})


def fake_atspi(desktop):
    return SimpleNamespace(
        Role=namespace(ROLE_NAMES),
        StateType=namespace(STATE_NAMES),
        CoordType=SimpleNamespace(SCREEN="SCREEN", WINDOW="WINDOW"),
        CollectionMatchType=SimpleNamespace(ALL="ALL"),
        CollectionSortOrder=SimpleNamespace(CANONICAL="CANONICAL"),
        StateSet=SimpleNamespace(new=lambda states: list(states)),
        MatchRule=SimpleNamespace(new=lambda *args: ("rule", args)),
        get_desktop=lambda index: desktop,
    )


class States:
    def __init__(self, names):
        self.names = set(names)

    def contains(self, value):
        return value in self.names


class Collection:
    def __init__(self, found):
        self.found = found

    def get_matches(self, rule, order, count, traverse):
        assert rule[1][0] == ["FOCUSED"]
        return self.found[:count]


class Acc:
    def __init__(self, role, name="", states=("SHOWING",), rect=None, children=(), text=None,
                 pid=None, attrs=None, desc="", collection=None, broken=False):
        self._role = role
        self._name = name
        self._states = set(states)
        self._rect = rect
        self._children = list(children)
        self._text = text
        self._pid = pid
        self._attrs = attrs or {}
        self._desc = desc
        self._collection = collection
        self._broken = broken
        self._parent = None
        for child in self._children:
            child._parent = self

    def __getattr__(self, name):
        if not name.startswith("_"):
            FORBIDDEN.append(name)
        raise AttributeError(name)

    def get_state_set(self):
        if self._broken:
            raise RuntimeError("org.freedesktop.DBus.Error.NoReply")
        return States(self._states)

    def get_role(self):
        if self._broken:
            raise RuntimeError("org.freedesktop.DBus.Error.NoReply")
        return self._role

    def get_name(self):
        return self._name

    def get_description(self):
        return self._desc

    def get_attributes(self):
        return dict(self._attrs)

    def get_child_count(self):
        return len(self._children)

    def get_child_at_index(self, i):
        return self._children[i]

    def get_parent(self):
        return self._parent

    def get_process_id(self):
        return self._pid

    def get_component_iface(self):
        return self if self._rect is not None else None

    def get_extents(self, coord):
        assert coord == "WINDOW"
        x, y, w, h = self._rect
        return SimpleNamespace(x=x, y=y, width=w, height=h)

    def get_text_iface(self):
        return self if self._text is not None else None

    def get_character_count(self):
        return len(self._text)

    def get_text(self, start, end):
        READS.append((self._role, self._name))
        return self._text[start:end]

    def get_collection_iface(self):
        return self._collection


@pytest.fixture(autouse=True)
def no_actions():
    FORBIDDEN.clear()
    READS.clear()
    yield
    assert FORBIDDEN == []


def desk(*windows, pid=42, others=()):
    app = Acc("APPLICATION", "app", pid=pid, children=windows)
    return Acc("DESKTOP_FRAME", "main", children=[*others, app])


def window(*children, size=(800, 600), states=("ACTIVE", "SHOWING"), collection=None):
    return Acc("FRAME", "Editor", states=states, rect=(0, 0, *size), children=children, collection=collection)


def focus_entry(name="Search", text="", **kw):
    return Acc("ENTRY", name, states=("SHOWING", "EDITABLE", "FOCUSED"), rect=(5, 5, 200, 24), text=text, **kw)


def run(tree, width=800, height=600, pid=42, **kw):
    return probe.inspect(pid, width, height, atspi=fake_atspi(tree), **kw)


def test_labels_and_error_text_in_window_coordinates():
    tree = desk(window(
        focus_entry(),
        Acc("PUSH_BUTTON", "Save", rect=(10, 20, 80, 30), children=[Acc("STATIC", "Save", rect=(12, 22, 40, 20))]),
        Acc("LABEL", "Unable to save:\ndisk is full\nfree some space\nfourth line", rect=(10, 60, 300, 40)),
        Acc("LINK", "Help", rect=(700, 580, 200, 40)),
    ))
    result = run(tree)
    assert result["safe"] is True
    assert result["items"] == [
        {"text": "Search", "role": "entry", "rect": [5, 5, 200, 24]},
        {"text": "Save", "role": "button", "rect": [10, 20, 80, 30]},
        {"text": "Unable to save:\ndisk is full\nfree some space", "role": "text", "rect": [10, 60, 300, 40]},
        {"text": "Help", "role": "link", "rect": [700, 580, 100, 20]},
    ]


@pytest.mark.parametrize("focused", [
    Acc("PASSWORD_TEXT", "Password", states=("SHOWING", "EDITABLE", "FOCUSED"), rect=(0, 0, 9, 9), text="hunter2"),
    focus_entry("Password"),
    focus_entry("Enter the 6-digit verification code"),
    focus_entry("Field", attrs={"text-input-type": "password"}),
    focus_entry("Field", attrs={"autocomplete": "one-time-code"}),
    Acc("TERMINAL", "Terminal", states=("SHOWING", "FOCUSED"), rect=(0, 0, 9, 9), text="$ sudo pacman -Syu\n[sudo] password for kit: "),
    Acc("TERMINAL", "Terminal", states=("SHOWING", "FOCUSED"), rect=(0, 0, 9, 9)),
])
def test_protected_focus_is_unsafe_and_empty(focused):
    tree = desk(window(Acc("PUSH_BUTTON", "Save", rect=(10, 20, 80, 30)), focused))
    assert run(tree) == {"safe": False, "items": []}
    assert ("PASSWORD_TEXT", "Password") not in READS


def test_focus_inside_a_protected_field_is_unsafe():
    inner = Acc("TEXT", "", states=("SHOWING", "FOCUSED"), rect=(0, 0, 9, 9))
    field = Acc("PASSWORD_TEXT", "", states=("SHOWING", "EDITABLE"), rect=(0, 0, 9, 9), children=[inner])
    assert run(desk(window(field))) == probe.unsafe()


def test_shell_prompt_terminal_is_safe_and_its_text_is_not_listed():
    term = Acc("TERMINAL", "Terminal", states=("SHOWING", "FOCUSED"), rect=(0, 0, 800, 600), text="token: abc\n$ ")
    result = run(desk(window(term)))
    assert result == {"safe": True, "items": []}


def test_unfocused_password_shows_label_never_value():
    tree = desk(window(
        focus_entry("User name", text="kit"),
        Acc("PASSWORD_TEXT", "Password", states=("SHOWING", "EDITABLE"), rect=(5, 40, 200, 24), text="hunter2",
            children=[Acc("STATIC", "hunter2", rect=(5, 40, 50, 24))]),
        Acc("PASSWORD_TEXT", "hunter2", states=("SHOWING", "EDITABLE"), rect=(5, 80, 200, 24), text="hunter2"),
    ))
    result = run(tree)
    assert result["safe"] is True
    assert {"text": "Password", "role": "password", "rect": [5, 40, 200, 24]} in result["items"]
    assert "hunter2" not in json.dumps(result)
    assert all(role != "PASSWORD_TEXT" for role, _ in READS)


def test_entry_named_after_its_contents_is_dropped():
    tree = desk(window(focus_entry("draft reply to Ana", text="draft reply to Ana")))
    assert run(tree) == {"safe": True, "items": []}


@pytest.mark.parametrize("tree", [
    desk(window(focus_entry()), pid=7),
    desk(window(focus_entry(), states=("SHOWING",))),
    desk(window(focus_entry()), window(focus_entry())),
    desk(window(Acc("PUSH_BUTTON", "Save", rect=(1, 1, 9, 9)))),
    desk(window(focus_entry(), states=("ACTIVE", "SHOWING", "DEFUNCT"))),
])
def test_wrong_window_or_unknown_focus_is_unsafe(tree):
    assert run(tree) == probe.unsafe()


def test_matching_pid_beside_other_apps():
    other = Acc("APPLICATION", "other", pid=9, children=[window(Acc("PUSH_BUTTON", "Delete", rect=(1, 1, 9, 9)))])
    result = run(desk(window(focus_entry(), Acc("PUSH_BUTTON", "Open", rect=(1, 1, 9, 9))), others=[other]))
    assert [i["text"] for i in result["items"]] == ["Search", "Open"]


def test_physical_pixel_frames_are_scaled_to_logical():
    tree = desk(window(focus_entry(), Acc("PUSH_BUTTON", "Save", rect=(200, 100, 160, 60)), size=(1600, 1200)))
    assert run(tree)["items"][-1]["rect"] == [100, 50, 80, 30]


def test_client_side_shadow_margins_are_removed():
    tree = desk(window(focus_entry(), Acc("PUSH_BUTTON", "Save", rect=(40, 40, 80, 30)), size=(840, 640)))
    assert run(tree)["items"][-1]["rect"] == [20, 20, 80, 30]


def test_unexplained_frame_keeps_text_without_rects():
    tree = desk(window(
        focus_entry(),
        Acc("PUSH_BUTTON", "Save", rect=(40, 40, 80, 30)),
        Acc("HEADING", "Settings", rect=(0, 0, 100, 20)),
        size=(300, 900),
    ))
    assert run(tree) == {"safe": True, "items": [{"text": "Settings", "role": "heading", "rect": None}]}


def test_offscreen_and_unbounded_elements():
    tree = desk(window(
        focus_entry(),
        Acc("PUSH_BUTTON", "Below", rect=(10, 900, 80, 30), children=[Acc("LABEL", "hidden child", rect=(10, 900, 9, 9))]),
        Acc("PUSH_BUTTON", "Nowhere"),
        Acc("PUSH_BUTTON", "Garbage", rect=(-2**31, -2**31, -1, -1)),
        Acc("LABEL", "Saved", rect=None),
        Acc("PANEL", "", states=(), children=[Acc("PUSH_BUTTON", "Hidden tab", rect=(1, 1, 9, 9))]),
    ))
    result = run(tree)
    assert [i["text"] for i in result["items"]] == ["Search", "Saved"]
    assert result["items"][1]["rect"] is None


def test_dbus_failures_are_skipped_not_fatal():
    tree = desk(window(focus_entry(), Acc("PUSH_BUTTON", "Lost", broken=True), Acc("PUSH_BUTTON", "OK", rect=(1, 1, 9, 9))))
    result = run(tree)
    assert result["safe"] is True
    assert [i["text"] for i in result["items"]] == ["Search", "OK"]


def test_broken_focus_lookup_is_unsafe():
    tree = desk(window(Acc("FILLER", broken=True), Acc("PUSH_BUTTON", "OK", rect=(1, 1, 9, 9))))
    assert run(tree) == probe.unsafe()


def big_tree(collection_found=None):
    rows = [Acc("LIST_ITEM", f"Row {i}", rect=(0, i % 500, 100, 1)) for i in range(probe.MAX_CHILDREN)]
    panels = [Acc("PANEL", children=list(rows)) for _ in range(8)]
    focused = focus_entry()
    win = window(*panels, focused, collection=Collection([focused] if collection_found else []))
    return desk(win)


def test_huge_trees_are_bounded_and_need_known_focus():
    assert run(big_tree()) == probe.unsafe()
    result = run(big_tree(collection_found=True))
    assert result["safe"] is True
    assert len(result["items"]) == probe.MAX_ITEMS


def test_collection_focus_on_password_is_unsafe():
    hidden = Acc("PASSWORD_TEXT", "", states=("SHOWING", "EDITABLE", "FOCUSED"), rect=(0, 0, 9, 9))
    win = window(Acc("PANEL", states=(), children=[hidden]), collection=Collection([hidden]))
    assert run(desk(win)) == probe.unsafe()


def test_urgent_text_survives_the_item_cap(monkeypatch):
    monkeypatch.setattr(probe, "MAX_ITEMS", 3)
    buttons = [Acc("PUSH_BUTTON", f"B{i}", rect=(i, 1, 9, 9)) for i in range(6)]
    alert = Acc("ALERT", "Upload", rect=(0, 0, 400, 100), children=[Acc("LABEL", "Server said no", rect=(0, 0, 9, 9))])
    result = run(desk(window(focus_entry(), *buttons, alert)))
    assert [i["text"] for i in result["items"]] == ["Search", "Upload", "Server said no"]


def test_slow_bus_is_unsafe():
    ticks = iter(range(0, 1000, 1))
    result = run(desk(window(focus_entry())), clock=lambda: next(ticks), budget=3)
    assert result == probe.unsafe()


def test_missing_atspi_is_unsafe(monkeypatch):
    def boom():
        raise ImportError("no gi")
    monkeypatch.setattr(probe, "load_atspi", boom)
    assert probe.inspect(42, 800, 600) == probe.unsafe()


def test_clean_drops_controls_and_bounds_text():
    assert probe.clean("a\u202eb\x00c\t d\n\n  e  \nf\ng") == "abc d\ne\nf"
    assert len(probe.clean("x" * 1000)) == probe.MAX_CHARS


def test_cli_prints_one_json_line(monkeypatch):
    seen = []
    monkeypatch.setattr(probe, "inspect", lambda *a: seen.append(a) or {"safe": True, "items": []})
    out = io.StringIO()
    assert probe.main(["42", "800", "600.5"], stdout=out) == 0
    assert seen == [(42, 800.0, 600.5)]
    assert json.loads(out.getvalue()) == {"safe": True, "items": []}


@pytest.mark.parametrize("argv", [[], ["x", "1", "1"], ["1", "800", "600"], ["42", "0", "600"], ["42", "nan", "1"], ["42", "1e9", "1"]])
def test_cli_rejects_bad_arguments(argv):
    out = io.StringIO()
    assert probe.main(argv, stdout=out) == 2
    assert json.loads(out.getvalue()) == probe.unsafe()


def test_cli_watchdog_answers_unsafe(monkeypatch):
    monkeypatch.setattr(probe, "HARD_SECONDS", 0.05)
    monkeypatch.setattr(probe, "inspect", lambda *a: time.sleep(0.3) or {"safe": True, "items": []})
    out, exits = io.StringIO(), []
    probe.main(["42", "800", "600"], stdout=out, exit=exits.append)
    assert exits == [0]
    assert out.getvalue().splitlines() == ['{"safe":false,"items":[]}']


def test_isolated_cli_needs_no_bus_for_bad_input():
    run = subprocess.run(
        [sys.executable, "-I", str(ROOT / "lib/kuwai_kuu_atspi.py"), "nope", "1", "1"],
        capture_output=True, text=True, timeout=20, env={"PATH": "/usr/bin:/bin"},
    )
    assert run.returncode == 2
    assert json.loads(run.stdout) == {"safe": False, "items": []}
