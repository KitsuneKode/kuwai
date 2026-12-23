"""The actions the owner's day needs beside windows: each does one thing, is checked, and goes back."""
import json

import pytest

from common import act, cat, owner_desk

KUU = "agent:kuu-session"


@pytest.fixture
def desk(tmp_path):
    hy, ex, _ = owner_desk(tmp_path)
    act.grant_lease(ex.store, KUU, 60, hy.wall_ms())
    return hy, ex


def run(ex, action, principal=KUU, **args):
    plan = ex.plan({"principal": principal, "steps": [{"action": action, "args": args}]})
    return plan, ex.apply(plan["plan_id"])


@pytest.mark.parametrize("action,args,read,after", [
    ("notify.hold", {"state": "on"}, lambda h: h.held["dnd"], True),
    ("awake.hold", {"state": "on"}, lambda h: h.held["awake"], True),
    ("look.appearance", {"mode": "light"}, lambda h: h.look, "light"),
    ("timer.start", {"seconds": 300}, lambda h: [t["seconds"] for t in h.timer_list], [300]),
])
def test_done_checked_and_undone(desk, action, args, read, after):
    hy, ex = desk
    before = read(hy)
    plan, res = run(ex, action, **args)
    assert res["status"] == "done" and read(hy) == after
    assert ex.undo(plan["plan_id"])["ok"] and read(hy) == before


def test_undo_of_a_quiet_change_leaves_you_where_you_are(desk):
    hy, ex = desk
    plan, _ = run(ex, "notify.hold", state="on")
    run(ex, "workspace.go", workspace=5)
    where = ex.desk()["focus"]
    assert ex.undo(plan["plan_id"])["ok"]
    assert ex.desk()["focus"] == where


def test_undo_takes_only_its_own_timer(desk):
    hy, ex = desk
    hy.start_timer(60)
    plan, _ = run(ex, "timer.start", seconds=300)
    ex.undo(plan["plan_id"])
    assert [t["seconds"] for t in hy.timer_list] == [60]


def test_the_waiting_agent_is_the_owners_to_visit(desk):
    hy, ex = desk
    with pytest.raises(act.ActError):
        run(ex, "agent.go")
    _, res = run(ex, "agent.go", "owner-voice")
    assert res["status"] == "stopped"
    hy.agents_waiting = True
    _, res = run(ex, "agent.go", "owner-voice")
    assert res["status"] == "done"


class Island:
    """The approval card: what it was asked, and what the owner answered."""
    def __init__(self, hy, answer):
        self.asked, self.answer, self.ipc = [], answer, hy.ipc
        hy.ipc = self.call

    def call(self, target, fn, *args):
        if target != "actConfirm":
            return self.ipc(target, fn, *args)
        if fn == "submit":
            self.asked.append(json.loads(args[0]))
            return True, json.dumps({"ok": True, "id": "n1"})
        if fn == "poll":
            return True, json.dumps({"status": "approved"} if self.answer else {"status": "denied", "error": "denied"})
        return True, json.dumps({"ok": self.answer})


@pytest.mark.parametrize("answer", [True, False])
def test_a_button_is_pressed_only_after_the_card(desk, answer):
    hy, ex = desk
    hy.buttons = ("Run backup",)
    island = Island(hy, answer)
    _, res = run(ex, "app.press", window="focused", label="Run backup")
    assert island.asked[0]["steps"][0]["label"] == "Run backup"
    assert [p[1] for p in hy.pressed] == (["Run backup"] if answer else [])
    assert (res["status"] == "done") is answer


def test_no_card_for_a_button_that_is_not_there_or_a_window_behind(desk):
    hy, ex = desk
    hy.buttons = ("Run backup",)
    island = Island(hy, True)
    _, res = run(ex, "app.press", window="focused", label="Delete all")
    assert res["status"] == "refused" and res["error"]["code"] == "no_such_button"
    front = ex.desk()["focus"]["window"]
    behind = next(c["address"] for c in ex.desk()["clients"] if c["address"] != front)
    _, res = run(ex, "app.press", window=behind, label="Run backup")
    assert res["status"] == "refused" and not island.asked and not hy.pressed


@pytest.mark.parametrize("who", ["agent:claude", "agent:mcp", "owner-voice", "kuu"])
def test_only_kuus_own_session_may_ask_for_a_press(desk, who):
    hy, ex = desk
    hy.buttons = ("Run backup",)
    if who.startswith("agent:"):
        act.grant_lease(ex.store, who, 60, hy.wall_ms())
    with pytest.raises(act.ActError):
        run(ex, "app.press", who, window="focused", label="Run backup")
    assert not cat.principal_allowed(cat.BY_ID["app.press"], who)


def test_a_button_that_is_only_marked_sensitive_can_be_pressed_and_a_greyed_one_cannot():
    from types import SimpleNamespace
    import kuwai_kuu_click as click

    kinds = SimpleNamespace(**{n: n for n in ("ENABLED", "SENSITIVE", "SHOWING", "DEFUNCT", "EDITABLE")})
    finder = SimpleNamespace(a=SimpleNamespace(StateType=kinds), local=lambda acc: [1, 1, 9, 9])

    def usable(*states):
        have = SimpleNamespace(contains=lambda k: k in states)
        return click.Finder.usable(finder, SimpleNamespace(get_state_set=lambda: have))

    assert usable("SENSITIVE", "SHOWING")
    assert usable("ENABLED", "SENSITIVE", "SHOWING")
    assert not usable("ENABLED", "SHOWING")
    assert not usable("SENSITIVE")
    assert not usable("SENSITIVE", "SHOWING", "DEFUNCT")
