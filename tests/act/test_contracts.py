"""Golden fixtures for actions.v1, desk.v1, plan.v1 and result.v1, checked against their schemas.

KUWAI_UPDATE_GOLDEN=1 rewrites the fixtures from the fake desktop (then read the diff)."""
import copy
import json
import os

import pytest

from common import FIXTURES, OWNER_EXAMPLE, act, cat, deskmod, owner_desk, valid

FIXED_ID = "0123456789ab"
ENUMS = {"monitors": ["eDP-1", "DP-3"], "windows": ["0x5010", "0x5020"], "apps": ["firefox", "google-chrome", "kitty", "org.gnome.Nautilus"]}


def _fix(doc):
    s = json.dumps(doc, sort_keys=True)
    return json.loads(s)


def built(tmp_path):
    hy, ex, here = owner_desk(tmp_path)
    raw = hy.snapshot()
    desk = deskmod.build(raw)
    plan = ex.plan(copy.deepcopy(OWNER_EXAMPLE))
    res = ex.apply(plan["plan_id"])
    for d in (plan, res):
        d["plan_id"] = FIXED_ID
    hy.add_window("kitty", wid=12, focus=False)
    with pytest.raises(act.Ask) as ask:
        ex.check({"principal": "owner-voice", "steps": [{"action": "app.focus_or_open", "args": {"app": "kitty"}}]})
    act.grant_lease(ex.store, "agent:test", 60, hy.wall_ms())
    agent = ex.plan({"principal": "agent:test", "steps": [
        {"action": "workspace.go", "args": {"workspace": n}} for n in (3, 4)]})
    show = hy._show

    def share_after_show(*args, **kwargs):
        show(*args, **kwargs)
        hy.sharing = "1"

    hy._show = share_after_show
    stopped = ex.apply(agent["plan_id"])
    stopped["plan_id"] = FIXED_ID
    return {
        "hypr-raw.dual.json": raw,
        "desk.v1.json": desk,
        "actions.v1.json": cat.catalog_doc(ENUMS),
        "plan.v1.request.json": OWNER_EXAMPLE,
        "plan.v1.json": plan,
        "result.v1.json": res,
        "result.v1.ask.json": ask.value.result(),
        "result.v1.stopped.json": stopped,
        "verbs.json": cat.verbs_doc(),
    }


def test_golden_fixtures(tmp_path):
    docs = built(tmp_path)
    update = os.environ.get("KUWAI_UPDATE_GOLDEN") == "1"
    for name, doc in docs.items():
        path = FIXTURES / name
        text = json.dumps(_fix(doc), indent=2, sort_keys=True, ensure_ascii=False) + "\n"
        if update:
            path.write_text(text)
        assert path.read_text() == text, f"{name} drifted; KUWAI_UPDATE_GOLDEN=1 rewrites it"


@pytest.mark.parametrize("name,kind", [("desk.v1.json", "desk"), ("actions.v1.json", "actions"), ("plan.v1.request.json", "plan"),
                                       ("plan.v1.json", "plan"), ("result.v1.json", "result"), ("session.v1.json", "session"),
                                       ("result.v1.ask.json", "result"), ("result.v1.stopped.json", "result")])
def test_fixtures_match_their_schema(name, kind):
    valid(kind, json.loads((FIXTURES / name).read_text()))


def test_catalog_is_one_table():
    ids = [a["id"] for a in cat.ACTIONS]
    assert len(ids) == len(set(ids))
    for a in cat.ACTIONS:
        assert a["tier"] <= 1 or a["id"] in ("ui.set", "ui.press"), "phase 1 is the navigation tier plus gated ui writes"
        assert not a["reads_screen"] and not a["sinks"]
        assert a["args"]["type"] == "object" and a["args"]["additionalProperties"] is False
        if a["id"].startswith("panel.") or a["id"] == "session.lock":
            assert a["principals"] == list(cat.OWNER)
        assert "kuu" not in a["principals"] or a["tier"] == 0
    for word in ("close", "exec", "eval", "keyword", "type", "shell", "kill"):
        assert not any(word in i.split(".")[-1] for i in ids if i != "panel.close"), word
    legacy = {"open-launcher", "open-settings", "show-shortcuts", "show-system", "show-calendar", "show-displays", "open-controls",
              "show-sound", "open-notifications", "open-clipboard", "open-agents", "open-usage", "open-media", "open-themes",
              "open-updates", "close-panel", "lock-screen"}
    v = cat.verbs_doc()
    assert {x["id"] for x in v["verbs"]} == legacy
    for x in v["verbs"]:
        assert x["action"] in cat.BY_ID
        act._check_args(cat.BY_ID[x["action"]], x["action_args"])
    by = {x["id"]: x for x in v["verbs"]}
    assert (by["open-launcher"]["target"], by["open-launcher"]["args"]) == ("island", ["open", "launcher"])
    assert (by["show-displays"]["target"], by["show-displays"]["args"]) == ("island", ["settings", "displays"])
    assert (by["open-controls"]["target"], by["open-controls"]["args"]) == ("center", ["toggle", "controls", "voice"])
    assert (by["open-clipboard"]["target"], by["open-clipboard"]["args"]) == ("hyprland", ["global", "kuwai:clipboard"])
    assert (by["open-themes"]["target"], by["open-themes"]["args"]) == ("island", ["open", "theme"])
    assert (by["lock-screen"]["target"], by["lock-screen"]["args"]) == ("lock", ["lock"])


def test_panels_match_the_shell():
    src = (FIXTURES.parents[1] / "shell" / "services" / "Island.qml").read_text()
    for p in cat.PANELS_ISLAND:
        assert f"{p}: \"" in src, p
    for p in cat.PANELS:
        call = cat.panel_call("panel.open", {"panel": p})
        assert call[0] in ("ipc", "global")


def test_catalog_filters_by_principal():
    agent = cat.catalog_doc(ENUMS, principal="agent:claude")
    assert not any(a["id"].startswith("panel.") for a in agent["actions"])
    kuu = cat.catalog_doc(ENUMS, principal="kuu")
    assert [a["id"] for a in kuu["actions"]] == ["desk.state", "ui.snapshot", "ui.query"]
    full = cat.catalog_doc(ENUMS)
    go = next(a for a in full["actions"] if a["id"] == "workspace.go")
    assert go["args"]["properties"]["monitor"]["oneOf"][0]["enum"] == ["eDP-1", "DP-3"]
