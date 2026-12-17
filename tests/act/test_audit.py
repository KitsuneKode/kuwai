import json
import stat
from concurrent.futures import ThreadPoolExecutor

import pytest

from common import act, cat, owner_desk
from test_cli import run


def test_scopes_are_additive(tmp_path):
    code, (doc,) = run(tmp_path, "verbs", "--json")
    assert code == 0
    scopes = {a["id"]: a["scope"] for a in doc["actions"]}
    assert scopes == {a["id"]: a["scope"] for a in cat.ACTIONS}
    assert set(scopes.values()) == {"read", "ui", "mutate"}
    assert {name for name, scope in scopes.items() if scope == "read"} == {"desk.state", "ui.snapshot", "ui.query"}
    assert all(row["scope"] == scopes[row["action"]] for row in doc["verbs"])
    assert scopes["panel.open"] == "ui" and scopes["session.lock"] == "mutate"


def test_audit_policy_and_execution(tmp_path):
    hy, ex, _ = owner_desk(tmp_path)
    req = {"principal": "agent:helper", "steps": [{"action": "workspace.go", "args": {"workspace": 2}}]}
    with pytest.raises(act.ActError, match="lease_required"):
        ex.plan(req)
    act.grant_lease(ex.store, req["principal"], 60, hy.wall_ms())
    plan = ex.plan(req)
    assert ex.apply(plan["plan_id"])["ok"]
    entries = [r for r in ex.store.audit_entries() if r["verb"] == "workspace.go"]
    assert [(r["outcome"], r["reason"]) for r in entries] == [
        ("denied", "lease_required"), ("requested", None), ("approved", None)]
    assert len({r["caller"] for r in entries}) == 1
    assert all(r["caller"].startswith("agent:") and r["scope"] == "ui" for r in entries)
    hy.advance(1)
    plan = ex.plan(req)
    act.revoke_leases(ex.store, hy.wall_ms())
    assert not ex.apply(plan["plan_id"])["ok"]
    assert ex.store.audit_entries()[-1]["reason"] == "lease_required"


def test_private_rotation_preserves_concurrent_requests_and_old_readers(tmp_path):
    store = act.Store(tmp_path / ".local/state/kuwai")
    store.dir.mkdir(parents=True)
    store.audit_path.write_text("".join(json.dumps({"ts": i, "principal": "kuu", "phase": "plan",
                                                    "actions": ["desk.state"]}) + "\n" for i in range(510)))
    store.audit_path.chmod(0o644)

    def record(i):
        act.Store(store.dir).audit(ts=i, principal="owner-key", verb="ui.snapshot", outcome="approved")

    with store.audit_path.open() as old, ThreadPoolExecutor(max_workers=6) as pool:
        list(pool.map(record, range(510, 530)))
        assert len(old.readlines()) == 510
    assert stat.S_IMODE(store.audit_path.stat().st_mode) == 0o600
    rows = [json.loads(line) for line in store.audit_path.read_text().splitlines()]
    assert len(rows) == 500 and sorted(r["ts"] for r in rows) == list(range(30, 530))
    code, (doc,) = run(tmp_path, "audit", "--limit", "2", "--json")
    assert code == 0 and doc["entries"] == rows[-2:][::-1]


@pytest.mark.parametrize("args", [("--limit",), ("--limit", "bad"), ("--limit", "0"), ("--limit", "501"), ("--bad",)])
def test_invalid_audit_arguments(tmp_path, args):
    code, (doc,) = run(tmp_path, "audit", *args)
    assert code and doc["error"]["code"] == "bad_request"


def test_approval_is_distinct_from_execution(tmp_path):
    from test_agent_ui_e2e import SET, call, setup

    _, ex, srv, _ = setup(tmp_path, "lock_after_approval")
    assert call(srv, "desk_ui_act", {"steps": [SET]})["error"]["code"] == "locked"
    rows = [r for r in ex.store.audit_entries() if r["verb"] == "ui.act"]
    assert [r["outcome"] for r in rows] == ["requested", "approved", "denied"]
    assert rows[-1]["reason"] == "locked"


def test_revoke_waits_for_inflight_result(tmp_path, monkeypatch):
    from threading import Event

    hy, ex, _ = owner_desk(tmp_path)
    now = hy.wall_ms()
    principal = "agent:helper"
    lease = act.grant_lease(ex.store, principal, 60, now)
    other = act.Store(ex.store.dir)
    writing, resume, revoking = Event(), Event(), Event()
    save = ex.store.save_leases

    def pause(leases):
        writing.set()
        assert resume.wait(5)
        save(leases)

    def revoke():
        revoking.set()
        return act.revoke_leases(other, now, lease["id"])

    monkeypatch.setattr(ex.store, "save_leases", pause)
    with ThreadPoolExecutor(2) as pool:
        update = pool.submit(ex._lease_result, principal, lease["id"], False)
        assert writing.wait(5)
        pending = pool.submit(revoke)
        try:
            assert revoking.wait(5)
            with pytest.raises(TimeoutError):
                pending.result(timeout=0.15)
        finally:
            resume.set()
        update.result()
        assert pending.result()["revoked"] == 1
    assert other.leases() == []


@pytest.mark.parametrize("expiry", ["never", None, True, {}, "9999999999999"])
def test_malformed_lease_denied(tmp_path, expiry):
    hy, ex, _ = owner_desk(tmp_path)
    now = hy.wall_ms()
    principal = "agent:helper"
    ex.store.save_leases([dict(principal=principal, scope=["nav"], expires_ms=expiry)])
    assert act.live_lease(ex.store, principal, now) is None
    act.grant_lease(ex.store, principal, 60, now)
    assert len(ex.store.leases()) == 1


def test_parallel_rate_updates_cannot_oversubscribe(tmp_path):
    _, ex, _ = owner_desk(tmp_path)
    with ThreadPoolExecutor(8) as pool:
        results = list(pool.map(lambda _: ex._rate("agent:helper", 1), range(act.AGENT_PER_S * 3)))
    assert results.count(None) == act.AGENT_PER_S
    assert results.count("rate_limited") == act.AGENT_PER_S * 2
