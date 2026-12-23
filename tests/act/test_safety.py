"""No guessing and no authority carried over from a previous effect."""
import json
import runpy

import pytest

from common import ROOT, TRIPLE, act, cat, owner_desk, valid

AGENT = "agent:test"
GO = {"action": "workspace.go", "args": {"workspace": 3}}
NEXT = {"action": "workspace.go", "args": {"workspace": 4}}
KITTY = {"action": "window.focus", "args": {"window": {"app": "kitty"}}}
BRING = {"action": "app.focus_or_open", "args": {"app": "kitty"}}
RUN_OP = runpy.run_path(str(ROOT / "bin/kuwai-act"))["run_op"]


def leased(ex, *steps):
    act.grant_lease(ex.store, AGENT, 60, ex.b.wall_ms())
    return ex.plan({"principal": AGENT, "steps": list(steps)})["plan_id"]


def after_first(hy, change):
    dispatch = hy.dispatch

    def run(lua):
        ok = dispatch(lua)
        if len(hy.log) == 1:
            change()
        return ok

    hy.dispatch = run


@pytest.mark.parametrize("step", [KITTY, BRING])
@pytest.mark.parametrize("op", ["check", "plan", "apply"])
def test_ambiguous_window_never_picks_the_most_recent(tmp_path, step, op):
    hy, ex, here = owner_desk(tmp_path)
    act.grant_lease(ex.store, AGENT, 60, hy.wall_ms())
    req = {"principal": AGENT, "steps": [GO, step]}
    args = {"plan_id": ex.plan(req)["plan_id"]} if op == "apply" else {"request": req}
    second = hy.add_window("kitty", wid=12, title="private title", focus=False)
    res = RUN_OP(ex, hy, op, args)
    assert not res["ok"] and res["status"] == "ask"
    valid("result", res)
    err = res["error"]
    assert (err["code"], err["step"], err["field"]) == ("ask", 1, "window")
    assert {c["id"] for c in err["candidates"]} == {hy.clients[0]["address"], second}
    assert all("kitty" in c["label"] and c["monitor"] in c["label"] for c in err["candidates"])
    assert "private title" not in json.dumps(res)
    assert hy.active == here and not hy.log and not hy.ipc_log
    if op != "apply":
        assert not ex.store.recent_plans()
    chosen = {"action": "window.focus", "args": {"window": second}}
    pid = ex.plan({"principal": AGENT, "steps": [chosen]})["plan_id"]
    assert ex.apply(pid)["ok"] and hy.active == second


@pytest.mark.parametrize("args,field,ids", [
    ({"monitor": "external"}, "monitor", {"DP-3", "HDMI-A-1"}),
    ({"workspace": 1}, "workspace", {1, 21}),
])
def test_ambiguous_screen_or_workspace(tmp_path, args, field, ids):
    hy, ex, here = owner_desk(tmp_path, monitors=TRIPLE)
    step = {"action": "monitor.focus" if field == "monitor" else "workspace.go", "args": args}
    req = {"principal": "owner-voice", "steps": [step]}
    res = RUN_OP(ex, hy, "plan", {"request": req})
    assert res["status"] == "ask" and res["error"]["field"] == field
    assert {c["id"] for c in res["error"]["candidates"]} == ids
    assert not hy.log and not hy.ipc_log
    step["args"] = dict(args, monitor="HDMI-A-1")
    assert ex.apply(ex.plan(req)["plan_id"])["ok"]


def test_ambiguity_does_not_expose_choices_without_authority(tmp_path):
    hy, ex, _ = owner_desk(tmp_path)
    hy.add_window("kitty")
    res = RUN_OP(ex, hy, "plan", {"request": {"principal": AGENT, "steps": [BRING]}})
    assert res["error"]["code"] == "lease_required" and "candidates" not in res["error"]


def test_wake_is_an_explicit_subset(tmp_path):
    hy, ex, _ = owner_desk(tmp_path)
    allowed = {"workspace.go", "workspace.back", "monitor.focus", "window.focus", "app.open", "app.focus_or_open",
               "origin.return", "media.control", "volume.set", "volume.step", "volume.mute"}
    assert {a["id"] for a in cat.ACTIONS if act.policy(a, "owner-voice", ex.desk(), wake=True) is None} == allowed
    for step in [{"action": "session.lock"}, {"action": "panel.close"},
                 {"action": "panel.open", "args": {"panel": "launcher"}},
                 {"action": "window.float", "args": {"window": "focused"}}]:
        req = {"principal": "owner-voice", "wake": True, "steps": [GO, step]}
        for op in ("check", "plan"):
            res = RUN_OP(ex, hy, op, {"request": req})
            assert res["error"]["code"] == "wake_capped" and res["error"]["step"] == 1
    assert not hy.log and not hy.ipc_log and not ex.store.recent_plans()


@pytest.mark.parametrize("change,code", [
    ("share", "privacy_sharing"), ("lock", "privacy_locked"), ("expire", "lease_required"),
    ("revoke", "lease_required"), ("replace", "lease_required"), ("pause", "lease_paused"),
    ("tier", "needs_confirmation"),
    ("principal", "principal_not_allowed"),
])
def test_authority_changes_after_one_step(tmp_path, monkeypatch, change, code):
    hy, ex, _ = owner_desk(tmp_path)
    pid = leased(ex, GO, NEXT)

    def interrupt():
        if change == "share":
            hy.sharing = "1"
        elif change == "lock":
            hy.session["locked"] = True
        elif change == "expire":
            hy.advance(60)
        elif change == "revoke":
            act.revoke_leases(ex.store, hy.wall_ms())
        elif change == "replace":
            act.grant_lease(ex.store, AGENT, 60, hy.wall_ms())
        elif change == "pause":
            ex.store.save_leases([dict(ex.store.leases()[0], paused=True)])
        elif change == "tier":
            monkeypatch.setitem(cat.BY_ID["workspace.go"], "tier", 2)
        else:
            monkeypatch.setitem(cat.BY_ID["workspace.go"], "principals", cat.OWNER)

    after_first(hy, interrupt)
    res = ex.apply(pid)
    valid("result", res)
    assert res["status"] == "stopped" and res["error"]["code"] == code and res["error"]["step"] == 1
    assert res["steps"][0]["ok"] and len(hy.log) == 1 and hy.shown["DP-3"] == 13
    assert "undone" not in res and not hy.ipc_log


def test_follow_is_a_separate_effect(tmp_path):
    hy, ex, here = owner_desk(tmp_path)
    pid = leased(ex, {"action": "window.move_to_workspace", "args": {"workspace": 4, "follow": True, "window": here}})
    after_first(hy, lambda: setattr(hy, "sharing", "1"))
    res = ex.apply(pid)
    assert res["status"] == "stopped" and res["error"]["code"] == "privacy_sharing"
    assert len(hy.log) == 1 and hy.client(here)["workspace"] == 14
    assert res["steps"][0]["partial"]
    hy.sharing = "0"
    assert ex.undo(pid)["ok"] and hy.client(here)["workspace"] == 12


def test_revoked_undo_never_moves_focus(tmp_path):
    hy, ex, _ = owner_desk(tmp_path)
    pid = leased(ex, GO)
    assert ex.apply(pid)["ok"]
    act.revoke_leases(ex.store, hy.wall_ms())
    res = ex.undo(pid)
    valid("result", res)
    assert res["status"] == "refused" and res["error"]["code"] == "lease_required"
    assert len(hy.log) == 1 and hy.shown["DP-3"] == 13


def test_undo_checks_each_navigation_dispatch(tmp_path):
    hy, ex, _ = owner_desk(tmp_path)
    pid = leased(ex, GO)
    assert ex.apply(pid)["ok"]
    hy.log.clear()
    after_first(hy, lambda: setattr(hy, "sharing", "1"))
    res = ex.undo(pid)
    valid("result", res)
    assert res["status"] == "undo_partial" and res["error"]["code"] == "privacy_sharing"
    assert len(hy.log) == 1 and not res["focus_back"]


def test_rollback_stops_when_sharing_begins_during_failed_post(tmp_path):
    hy, ex, _ = owner_desk(tmp_path)
    hy.launch_fail.add("firefox")
    pid = leased(ex, GO, {"action": "app.open", "args": {"app": "firefox"}})
    hy.later(1, lambda: setattr(hy, "sharing", "1"))
    res = ex.apply(pid)
    valid("result", res)
    assert not res["undone"]["ok"] and res["undone"]["error"]["code"] == "privacy_sharing"
    assert len(hy.log) == 1 and hy.shown["DP-3"] == 13


def test_authority_is_checked_again_on_retry(tmp_path, monkeypatch):
    hy, ex, _ = owner_desk(tmp_path)
    pid = leased(ex, GO, KITTY)
    target = hy.clients[0]["address"]

    def replace():
        hy.close(target)
        hy.add_window("kitty", wid=13, focus=False)

    after_first(hy, replace)
    run = ex._run_step
    retried = []

    def interrupt_retry(*args, **kwargs):
        if kwargs.get("replanned"):
            retried.append(True)
            act.revoke_leases(ex.store, hy.wall_ms())
        return run(*args, **kwargs)

    monkeypatch.setattr(ex, "_run_step", interrupt_retry)
    res = ex.apply(pid)
    assert retried and res["error"]["code"] == "lease_required"
    assert res["status"] == "stopped" and len(hy.log) == 1


@pytest.mark.parametrize("step", [BRING, KITTY])
def test_second_match_appears_during_plan(tmp_path, step):
    hy, ex, _ = owner_desk(tmp_path)
    pid = leased(ex, GO, step)
    after_first(hy, lambda: hy.add_window("kitty", wid=13, focus=False))
    res = ex.apply(pid)
    valid("result", res)
    assert res["status"] == "stopped" and res["error"]["code"] == "ask"
    assert res["error"]["step"] == 1 and len(res["error"]["candidates"]) == 2
    assert len(hy.log) == 1 and not hy.ipc_log


def test_compound_undo_rechecks_before_mute_and_next_step(tmp_path):
    hy, ex, _ = owner_desk(tmp_path)
    pid = leased(ex, {"action": "media.control", "args": {"command": "play"}},
                 {"action": "volume.mute", "args": {"state": "on"}})
    assert ex.apply(pid)["ok"]
    set_volume = hy.set_volume

    def revoke_after_volume(level):
        act.revoke_leases(ex.store, hy.wall_ms())
        return set_volume(level)

    hy.set_volume = revoke_after_volume
    res = ex.undo(pid)
    valid("result", res)
    assert res["status"] == "undo_partial" and res["error"]["code"] == "lease_required"
    assert hy.volume_state["muted"] and hy.player["status"] == "Playing" and not hy.log


def test_authority_expires_during_preparation(tmp_path):
    hy, ex, _ = owner_desk(tmp_path)
    pid = leased(ex, {"action": "volume.set", "args": {"level": 50}})
    read = hy.volume

    def read_then_lock():
        hy.session["locked"] = True
        return read()

    hy.volume = read_then_lock
    res = ex.apply(pid)
    assert res["status"] == "refused" and res["error"]["code"] == "privacy_locked"
    assert hy.volume_state["level"] == 40 and not hy.log and not hy.ipc_log


def test_rollback_cannot_borrow_a_replacement_lease(tmp_path):
    hy, ex, _ = owner_desk(tmp_path)
    hy.launch_fail.add("firefox")
    pid = leased(ex, GO, {"action": "app.open", "args": {"app": "firefox"}})
    hy.later(1, lambda: act.grant_lease(ex.store, AGENT, 60, hy.wall_ms()))
    res = ex.apply(pid)
    assert res["status"] == "stopped" and res["undone"]["error"]["code"] == "lease_required"
    assert len(hy.log) == 1 and ex.store.leases()[0]["fails"] == 0


def test_duplicate_labels_remain_distinguishable_and_title_free(tmp_path):
    hy, ex, _ = owner_desk(tmp_path)
    hy.add_window("kitty", wid=1, title="private title", focus=False)
    req = {"principal": "owner-voice", "steps": [BRING]}
    res = RUN_OP(ex, hy, "plan", {"request": req})
    assert len({c["label"] for c in res["error"]["candidates"]}) == 2
    assert "private title" not in json.dumps(res)


def test_one_claim_before_first_effect(tmp_path, monkeypatch):
    from concurrent.futures import ThreadPoolExecutor
    from threading import Event

    hy, ex, _ = owner_desk(tmp_path)
    pid = ex.plan({"principal": "owner-key", "steps": [GO]})["plan_id"]
    entered, release = Event(), Event()
    dispatch = hy.dispatch

    def hold(lua):
        entered.set()
        assert release.wait(5)
        return dispatch(lua)

    monkeypatch.setattr(hy, "dispatch", hold)
    other = act.Executor(hy, act.Store(ex.store.dir))
    with ThreadPoolExecutor(1) as pool:
        running = pool.submit(ex.apply, pid)
        try:
            assert entered.wait(5)
            with pytest.raises(act.ActError, match="already_applied"):
                other.apply(pid)
        finally:
            release.set()
        assert running.result()["ok"]
    assert len(hy.log) == 1


def test_plan_cannot_borrow_a_new_grant(tmp_path):
    hy, ex, _ = owner_desk(tmp_path)
    pid = leased(ex, GO)
    act.revoke_leases(ex.store, hy.wall_ms())
    act.grant_lease(ex.store, AGENT, 60, hy.wall_ms())
    assert ex.apply(pid)["error"]["code"] == "lease_required"
    assert not hy.log


def test_clock_before_grant_or_plan_is_not_valid(tmp_path):
    hy, ex, _ = owner_desk(tmp_path)
    pid = leased(ex, GO)
    hy.t -= 5
    with pytest.raises(act.ActError, match="expired"):
        ex.apply(pid)
    assert act.live_lease(ex.store, AGENT, hy.wall_ms()) is None
    assert not hy.log


@pytest.mark.parametrize("damage", ["version", "missing_id", "duration", "counter", "link"])
def test_broken_permission_is_not_authority(tmp_path, damage):
    hy, ex, _ = owner_desk(tmp_path)
    leased(ex, GO)
    path = ex.store.leases_path
    doc = json.loads(path.read_text())
    lease = doc["leases"][0]
    if damage == "version":
        doc["v"] += 1
    elif damage == "missing_id":
        del lease["id"]
    elif damage == "duration":
        lease["expires_ms"] += act.LEASE_MAX_S * 1000
    elif damage == "counter":
        lease["fails"] = "unknown"
    elif damage == "link":
        path.rename(tmp_path / "other")
        path.symlink_to(tmp_path / "other")
    if damage != "link":
        path.write_text(json.dumps(doc))
    assert act.live_lease(ex.store, AGENT, hy.wall_ms()) is None
