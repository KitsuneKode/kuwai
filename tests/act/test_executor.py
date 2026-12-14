"""kuwai act against the fake desktop: plans, verified steps, undo, re-planning and faults."""
import copy
import json
import os
import stat

import pytest

from common import DUAL, TRIPLE, OWNER_EXAMPLE, FakeHypr, act, deskmod, dispatches_allowed, owner_desk, valid


def run(ex, request):
    plan = ex.plan(copy.deepcopy(request))
    return plan, ex.apply(plan["plan_id"])


def chrome_windows(hy):
    return [c for c in hy.clients if c["class"] == "google-chrome"]


@pytest.mark.parametrize("delay,reorder,launch", [(0.0, False, 0.35), (0.02, True, 1.2), (0.05, False, 2.5),
                                                  (0.01, True, 0.05), (0.0, True, 4.0)])
def test_owner_example_goes_opens_and_comes_back(tmp_path, delay, reorder, launch):
    hy, ex, here = owner_desk(tmp_path)
    hy.effect_delay = delay
    hy.reorder = reorder
    hy.launch_delay["google-chrome"] = launch
    plan, res = run(ex, OWNER_EXAMPLE)
    valid("plan", plan)
    valid("result", res)
    assert res["ok"], res
    assert [s["ok"] for s in res["steps"]] == [True, True, True]
    assert plan["origin"]["window"] == here and plan["origin"]["monitor"] == "DP-3"
    assert plan["steps"][0]["resolved"] == {"monitor": "eDP-1", "n": 1, "id": 1}
    chrome = chrome_windows(hy)
    assert len(chrome) == 1 and chrome[0]["workspace"] == 1
    assert hy.active == here
    assert hy.focused_mon()["name"] == "DP-3" and hy.shown["DP-3"] == 12
    assert hy.shown["eDP-1"] == 1
    assert dispatches_allowed(hy)
    assert ("apps", "open", "google-chrome") in hy.ipc_log


def test_pass_five_in_a_row_on_one_desk(tmp_path):
    hy, ex, here = owner_desk(tmp_path)
    for i in range(5):
        hy.launch_delay["google-chrome"] = 0.2 + 0.4 * i
        plan, res = run(ex, OWNER_EXAMPLE)
        assert res["ok"], (i, res)
        assert hy.active == here
    assert len(chrome_windows(hy)) == 5
    assert all(c["workspace"] == 1 for c in chrome_windows(hy))


def test_origin_is_where_the_owner_was_when_they_spoke(tmp_path):
    hy, ex, here = owner_desk(tmp_path)
    origin = deskmod.origin(ex.desk())
    hy.steal_focus(hy.clients[0]["address"])
    req = dict(OWNER_EXAMPLE, origin=origin)
    plan, res = run(ex, req)
    assert res["ok"], res
    assert plan["origin"]["given"] is True
    assert hy.active == here


def test_launch_failure_puts_the_desktop_back(tmp_path):
    hy, ex, here = owner_desk(tmp_path)
    hy.launch_fail.add("google-chrome")
    plan, res = run(ex, OWNER_EXAMPLE)
    valid("result", res)
    assert not res["ok"] and res["status"] == "failed"
    assert res["error"]["code"] == "post_failed" and res["error"]["step"] == 1
    assert res["undone"]["ok"] and res["undone"]["focus_back"]
    assert hy.active == here and hy.focused_mon()["name"] == "DP-3"
    assert res["steps"][1]["ms"] >= 8000
    assert ex.store.load_plan(plan["plan_id"])["status"] == "undone_after_failure"


def test_hot_unplug_before_apply_reads_differently(tmp_path):
    hy, ex, here = owner_desk(tmp_path, monitors=TRIPLE)
    plan = ex.plan(copy.deepcopy(OWNER_EXAMPLE))
    hy.unplug("eDP-1")
    res = ex.apply(plan["plan_id"])
    assert res["changed"] is True and res["status"] == "changed" and not res["ok"]
    assert res["plan"]["steps"][0]["resolved"]["monitor"] == "DP-3"
    assert not chrome_windows(hy)
    assert ex.store.load_plan(plan["plan_id"])["status"] == "replaced"
    res2 = ex.apply(res["plan"]["plan_id"])
    assert res2["ok"], res2


def test_hot_unplug_mid_plan_still_comes_back(tmp_path):
    hy, ex, here = owner_desk(tmp_path, monitors=TRIPLE)
    hy.launch_delay["google-chrome"] = 0.4
    hy.unplug("eDP-1", at=0.2)
    plan, res = run(ex, OWNER_EXAMPLE)
    assert res["steps"][2]["ok"]
    assert hy.active == here


def test_stale_window_between_steps_stops_and_says_so(tmp_path):
    hy, ex, here = owner_desk(tmp_path)
    req = {"v": 1, "principal": "owner-key", "steps": [
        {"action": "window.move_to_workspace", "args": {"window": here, "workspace": 3}},
        {"action": "window.float", "args": {"window": here, "state": "on"}},
    ]}
    plan = ex.plan(req)
    moved = hy._move

    def move_then_close(addr, wid):
        moved(addr, wid)
        hy.later(0.0015, lambda: hy.close(here))
    hy._move = move_then_close
    hy.effect_delay = 0.04
    res = ex.apply(plan["plan_id"])
    assert res["status"] == "stopped" and res["error"]["code"] == "pre_failed" and res["error"]["step"] == 1
    assert res["steps"][0]["ok"] and not res["steps"][1]["pre"]
    assert ex.store.load_plan(plan["plan_id"])["status"] == "stopped"


def test_window_gone_mid_step_fails_and_undoes(tmp_path):
    hy, ex, here = owner_desk(tmp_path)
    other = hy.clients[0]["address"]
    req = {"v": 1, "principal": "owner-key", "steps": [
        {"action": "window.move_to_workspace", "args": {"window": other, "workspace": 3}},
        {"action": "window.float", "args": {"window": other, "state": "on"}},
    ]}
    plan = ex.plan(req)
    hy.effect_delay = 0.04
    hy.later(0.06, lambda: hy.close(other))
    res = ex.apply(plan["plan_id"])
    assert res["status"] == "failed" and res["error"]["code"] == "post_failed"
    assert res["undone"]["ok"] and hy.active == here


def test_replans_once_onto_another_window_of_the_app(tmp_path):
    hy, ex, here = owner_desk(tmp_path)
    first = hy.add_window("kitty", wid=12, title="a", focus=False)
    req = {"v": 1, "principal": "owner-key", "steps": [
        {"action": "window.focus", "args": {"window": {"app": "kitty"}}},
    ]}
    plan = ex.plan(req)
    target = plan["steps"][0]["resolved"]["window"]
    res = None
    hy.close(target)
    desk_now = ex.desk()
    assert deskmod.client(desk_now, target) is None
    res = ex.apply(plan["plan_id"])
    assert res["changed"] is True
    res = ex.apply(res["plan"]["plan_id"])
    assert res["ok"]
    assert hy.active in (first, hy.clients[0]["address"]) and hy.active != target


def test_replan_during_run(tmp_path):
    hy, ex, here = owner_desk(tmp_path)
    other = hy.add_window("kitty", wid=13, title="b", focus=False)
    req = {"v": 1, "principal": "owner-key", "steps": [
        {"action": "workspace.go", "args": {"workspace": 4}},
        {"action": "window.focus", "args": {"window": {"app": "kitty"}}},
    ]}
    plan = ex.plan(req)
    first = plan["steps"][1]["resolved"]["window"]
    hy.effect_delay = 0.03
    hy.later(0.035, lambda: hy.close(first))
    res = ex.apply(plan["plan_id"])
    assert res["ok"], res
    assert res["steps"][1].get("replanned") is True
    assert hy.active in {c["address"] for c in hy.clients if c["class"] == "kitty"}


def test_focus_theft_after_focus_fails_the_post_and_undoes(tmp_path):
    hy, ex, here = owner_desk(tmp_path)
    target = hy.clients[0]["address"]
    thief = hy.add_window("firefox", wid=11, focus=False)
    req = {"v": 1, "principal": "owner-key", "steps": [
        {"action": "monitor.focus", "args": {"monitor": "laptop"}},
        {"action": "window.focus", "args": {"window": target}},
    ]}
    plan = ex.plan(req)
    hy.effect_delay = 0.05
    hy.later(0.12, lambda: hy.steal_focus(thief))
    hy.later(0.125, lambda: hy.steal_focus(thief))
    res = ex.apply(plan["plan_id"])
    if res["ok"]:
        assert hy.active in (target, thief)
    else:
        assert res["error"]["code"] == "post_failed"
        assert res["undone"]["focus_back"] is True
        assert hy.active == here


def test_focus_theft_mid_plan_is_corrected_by_coming_back(tmp_path):
    hy, ex, here = owner_desk(tmp_path)
    thief = hy.add_window("firefox", wid=11, focus=False)
    hy.launch_delay["google-chrome"] = 0.5
    hy.later(0.7, lambda: hy.steal_focus(thief))
    plan, res = run(ex, OWNER_EXAMPLE)
    assert res["ok"], res
    assert hy.active == here


def test_undo_puts_windows_and_focus_back(tmp_path):
    hy, ex, here = owner_desk(tmp_path)
    req = {"v": 1, "principal": "owner-key", "steps": [
        {"action": "window.move_to_workspace", "args": {"window": here, "workspace": 5, "follow": True}},
        {"action": "window.float", "args": {"window": here, "state": "on"}},
        {"action": "window.center", "args": {"window": here}},
    ]}
    before = copy.deepcopy(deskmod.client(ex.desk(), here))
    plan, res = run(ex, req)
    assert res["ok"], res
    c = hy.client(here)
    assert c["workspace"] == 15 and c["floating"]
    u = ex.undo()
    valid("result", u)
    assert u["ok"] and u["status"] == "undone", u
    c = hy.client(here)
    assert c["workspace"] == before["workspace"] and not c["floating"] and c["at"] == before["at"]
    assert hy.active == here and hy.shown["DP-3"] == 12
    with pytest.raises(act.ActError) as e:
        ex.undo(plan["plan_id"])
    assert e.value.code == "nothing_to_undo"


def test_window_fullscreen_is_set_not_flipped(tmp_path):
    hy, ex, here = owner_desk(tmp_path)
    hy.client(here)["fullscreen"] = 2
    plan, res = run(ex, {"v": 1, "principal": "owner-key", "steps": [
        {"action": "window.fullscreen", "args": {"window": here, "state": "on"}}]})
    assert res["ok"] and hy.client(here)["fullscreen"] == 2
    assert not any("fullscreen" in l for l in hy.log)
    plan, res = run(ex, {"v": 1, "principal": "owner-key", "steps": [
        {"action": "window.fullscreen", "args": {"window": "focused", "state": "off"}}]})
    assert res["ok"] and hy.client(here)["fullscreen"] == 0


def test_window_to_monitor_and_back(tmp_path):
    hy, ex, here = owner_desk(tmp_path)
    plan, res = run(ex, {"v": 1, "principal": "owner-voice", "steps": [
        {"action": "window.move_to_monitor", "args": {"window": "focused", "monitor": "left"}}]})
    assert res["ok"] and hy.client(here)["workspace"] == 1
    u = ex.undo(plan["plan_id"])
    assert u["ok"] and hy.client(here)["workspace"] == 12


def test_workspace_back_and_monitor_words(tmp_path):
    hy, ex, here = owner_desk(tmp_path)
    plan, res = run(ex, {"v": 1, "principal": "owner-voice", "steps": [
        {"action": "workspace.go", "args": {"workspace": 3}},
        {"action": "workspace.back"}]})
    assert res["ok"], res
    assert hy.shown["DP-3"] == 12
    plan, res = run(ex, {"v": 1, "principal": "owner-voice", "steps": [{"action": "monitor.focus", "args": {"monitor": "laptop"}}]})
    assert res["ok"] and hy.focused_mon()["name"] == "eDP-1"
    plan, res = run(ex, {"v": 1, "principal": "owner-voice", "steps": [{"action": "monitor.focus", "args": {"monitor": "right"}}]})
    assert res["ok"] and hy.focused_mon()["name"] == "DP-3"


def test_focus_or_open_focuses_an_open_window_instead_of_launching(tmp_path):
    hy, ex, here = owner_desk(tmp_path)
    kitty = hy.clients[0]["address"]
    plan, res = run(ex, {"v": 1, "principal": "owner-voice", "steps": [{"action": "app.focus_or_open", "args": {"app": "kitty"}}]})
    assert res["ok"] and hy.active == kitty
    assert not any(c[:2] == ("apps", "open") for c in hy.ipc_log)
    plan, res = run(ex, {"v": 1, "principal": "owner-voice", "steps": [{"action": "app.focus_or_open", "args": {"app": "firefox"}}]})
    assert res["ok"] and hy.client(hy.active)["class"] == "firefox"


def test_last_window_follows_the_app_this_plan_opened(tmp_path):
    hy, ex, here = owner_desk(tmp_path)
    plan, res = run(ex, {"v": 1, "principal": "owner-voice", "steps": [
        {"action": "app.open", "args": {"app": "firefox"}},
        {"action": "window.move_to_workspace", "args": {"window": "$last.window", "workspace": 7}},
        {"action": "origin.return"}]})
    assert res["ok"], res
    ff = next(c for c in hy.clients if c["class"] == "firefox")
    assert ff["workspace"] == 17 and hy.active == here


def test_desktops_and_global_models(tmp_path):
    hy, ex, here = owner_desk(tmp_path / "d", model="desktops")
    plan, res = run(ex, {"v": 1, "principal": "owner-voice", "steps": [{"action": "workspace.go", "args": {"workspace": 2, "monitor": 1}}]})
    assert res["ok"] and hy.shown == {"eDP-1": 2, "DP-3": 12}
    hy = FakeHypr(monitors=DUAL, model="global")
    hy.kuwai_lua = False
    ex = act.Executor(hy, act.Store(tmp_path / "g"))
    plan, res = run(ex, {"v": 1, "principal": "owner-voice", "steps": [{"action": "workspace.go", "args": {"workspace": 5}}]})
    assert res["ok"], res
    assert hy.focused_mon()["name"] in ("eDP-1", "DP-3") and 5 in hy.shown.values()
    assert dispatches_allowed(hy)


def test_panels_volume_and_media(tmp_path):
    hy, ex, here = owner_desk(tmp_path)
    plan, res = run(ex, {"v": 1, "principal": "owner-key", "steps": [{"action": "panel.open", "args": {"panel": "launcher"}}]})
    assert res["ok"] and hy.session["open_panel"] == "launcher"
    plan, res = run(ex, {"v": 1, "principal": "owner-key", "steps": [{"action": "panel.close"}]})
    assert res["ok"] and hy.session["open_panel"] == ""
    plan, res = run(ex, {"v": 1, "principal": "owner-key", "steps": [{"action": "panel.toggle", "args": {"panel": "clipboard"}}]})
    assert res["ok"] and hy.session["open_panel"] == "clipboard"
    plan, res = run(ex, {"v": 1, "principal": "owner-key", "steps": [{"action": "panel.open", "args": {"panel": "controls"}}]})
    assert res["ok"] and hy.session["open_panel"] == "controls"
    plan, res = run(ex, {"v": 1, "principal": "owner-voice", "steps": [
        {"action": "volume.set", "args": {"level": 70}}, {"action": "volume.step", "args": {"delta": -15}},
        {"action": "media.control", "args": {"command": "play"}}]})
    assert res["ok"], res
    assert hy.volume_state["level"] == 55 and hy.player["status"] == "Playing"
    u = ex.undo(plan["plan_id"])
    assert u["ok"] and hy.volume_state["level"] == 40 and hy.player["status"] == "Paused"
    hy.audio = False
    plan = None
    with pytest.raises(act.ActError):
        ex.plan({"v": 1, "principal": "owner-voice", "steps": [{"action": "nope.nope"}]})
    plan, res = run(ex, {"v": 1, "principal": "owner-voice", "steps": [{"action": "volume.set", "args": {"level": 10}}]})
    assert res["status"] == "stopped" and res["error"]["code"] == "pre_failed"


def test_session_lock_then_nothing_runs(tmp_path):
    hy, ex, here = owner_desk(tmp_path)
    plan, res = run(ex, {"v": 1, "principal": "owner-key", "steps": [{"action": "session.lock"}]})
    assert res["ok"], res
    assert hy.session["locked"] is True
    with pytest.raises(act.ActError) as e:
        ex.plan(copy.deepcopy(OWNER_EXAMPLE))
    assert e.value.code == "privacy_locked"


def test_state_files_are_private_and_hold_no_text(tmp_path):
    hy, ex, here = owner_desk(tmp_path)
    hy.client(here)["title"] = "secret-title-xyzzy"
    plan, res = run(ex, OWNER_EXAMPLE)
    st = tmp_path / "state"
    for f in [st / "act-audit.jsonl", st / "act-journal.jsonl"] + list((st / "act" / "plans").glob("*.json")):
        assert stat.S_IMODE(os.stat(f).st_mode) == 0o600, f
    assert stat.S_IMODE(os.stat(st / "act").st_mode) == 0o700
    audit = (st / "act-audit.jsonl").read_text()
    assert "xyzzy" not in audit and "google-chrome" not in audit
    for line in audit.splitlines():
        json.loads(line)
    assert "xyzzy" not in "".join(p.read_text() for p in (st / "act" / "plans").glob("*.json"))
    j = ex.journal()
    assert j["plans"][0]["plan_id"] == plan["plan_id"] and j["plans"][0]["status"] == "done"


def test_plan_ids_and_apply_once(tmp_path):
    hy, ex, here = owner_desk(tmp_path)
    plan, res = run(ex, {"v": 1, "principal": "owner-key", "steps": [{"action": "monitor.focus", "args": {"monitor": 1}}]})
    with pytest.raises(act.ActError) as e:
        ex.apply(plan["plan_id"])
    assert e.value.code == "already_applied"
    with pytest.raises(act.ActError) as e:
        ex.apply("../../etc/passwd")
    assert e.value.code == "no_such_plan"
    p2 = ex.plan({"v": 1, "principal": "owner-key", "steps": [{"action": "monitor.focus", "args": {"monitor": 1}}]})
    hy.t += act.PLAN_TTL_MS / 1000 + 1
    with pytest.raises(act.ActError) as e:
        ex.apply(p2["plan_id"])
    assert e.value.code == "expired"
