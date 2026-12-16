import json

import pytest

from common import act, cat, owner_desk, valid
import kuwai_mcp as mcp

AGENT = "agent:editor"
SET = {"ref": "clock/seconds", "action": "set", "value": True}
PRESS = {"ref": "clock/reset", "action": "press"}


def setup(tmp_path, decision="approved"):
    hy, ex, _ = owner_desk(tmp_path)
    hy.ui_controls = [
        {"ref": SET["ref"], "name": "Seconds", "actions": ["set"], "value": False},
        {"ref": PRESS["ref"], "name": "Reset", "actions": ["press"]},
    ]
    act.grant_lease(ex.store, AGENT, 60, hy.wall_ms())
    ipc = hy.ipc
    calls = []
    pending = {}

    def broker(target, method, arg):
        if target != "actConfirm":
            return ipc(target, method, arg)
        calls.append(method)
        if method == "submit":
            pending.update(json.loads(arg))
            assert pending["principal"] == AGENT
            assert "approved" not in pending
            return True, '{"ok":true,"id":"n1"}'
        assert arg == "n1"
        if method == "poll":
            if decision == "unavailable":
                return False, ""
            if decision == "revoke":
                act.revoke_leases(ex.store, hy.wall_ms())
            if decision == "lock_after_approval":
                hy.session["locked"] = True
            if decision in ("denied", "timeout", "locked", "away"):
                return True, json.dumps({"status": "denied", "error": decision})
            if decision == "pending":
                return True, '{"status":"pending"}'
            return True, '{"status":"approved"}'
        assert method == "execute" and decision == "approved"
        steps = pending.pop("steps")
        results = []
        changed = []
        for step in steps:
            if step["action"] == "set":
                hy.ui_controls[0]["value"] = step["value"]
                changed.append({"ref": step["ref"], "value": step["value"]})
            results.append({"ref": step["ref"], "action": step["action"]})
        return True, json.dumps({"ok": True, "results": results, "done": len(steps),
                                 "changed": changed, "etag": hy._ui_snapshot("{}")["etag"]})

    hy.ipc = broker
    return hy, ex, mcp.Server(ex, hy, AGENT), calls


def apply(ex, action, args):
    plan = ex.plan({"principal": AGENT, "steps": [{"action": action, "args": args}]})
    out = ex.apply(plan["plan_id"])
    valid("result", out)
    return out


def call(server, name, args):
    r = server.handle({"jsonrpc": "2.0", "id": 1, "method": "tools/call",
                       "params": {"name": name, "arguments": args}})
    return r["result"]["structuredContent"]


@pytest.mark.parametrize("action,args,done", [
    ("ui.set", {"ref": SET["ref"], "value": True}, 1),
    ("ui.press", {"ref": PRESS["ref"]}, 1),
    ("ui.act", {"steps": [SET, PRESS]}, 2),
])
def test_apply_bound_approval_and_audit(tmp_path, action, args, done):
    hy, ex, _, calls = setup(tmp_path)
    result = apply(ex, action, args)
    assert result["ok"] and calls == ["submit", "poll", "execute"]
    assert result["steps"][0]["ui"]["done"] == done
    assert hy.ui_controls[0]["value"] == (action != "ui.press")
    audit = json.loads(ex.store.audit_path.read_text().splitlines()[-1])
    assert audit["action"] == action and audit["ok"] and audit["args_hash"] == act.digest(args)
    assert "args" not in audit
    with pytest.raises(act.ActError, match="already_applied"):
        ex.apply(result["plan_id"])


def test_reads_never_prompt_and_mcp_gets_only_delta(tmp_path):
    hy, ex, srv, calls = setup(tmp_path)
    assert apply(ex, "ui.snapshot", {})["steps"][0]["ui"]["total"] == 2
    assert apply(ex, "ui.query", {"query": "seconds"})["steps"][0]["ui"]["total"] == 1
    hy.advance(1)
    before = call(srv, "desk_ui", {})
    assert not calls
    delta = call(srv, "desk_ui_act", {"steps": [SET, PRESS]})
    assert calls == ["submit", "poll", "execute"]
    assert delta["ok"] and delta["done"] == 2 and delta["etag"] != before["etag"]
    assert delta["changed"] == [{"ref": SET["ref"], "value": True}]
    assert call(srv, "desk_ui", {"since": delta["etag"]})["unchanged"]


@pytest.mark.parametrize("decision,code", [
    ("denied", "denied"), ("timeout", "needs_confirmation"), ("unavailable", "needs_confirmation"),
    ("locked", "locked"), ("away", "locked"), ("lock_after_approval", "locked"), ("revoke", "lease_required"),
])
def test_no_execution_after_refusal(tmp_path, decision, code):
    hy, ex, srv, calls = setup(tmp_path, decision)
    result = call(srv, "desk_ui_act", {"steps": [SET]})
    assert result["error"]["code"] == code
    assert calls == ["submit", "poll"] and not hy.ui_controls[0]["value"]
    receipt = json.loads(ex.store.audit_path.read_text().splitlines()[-1])
    assert not receipt["ok"] and receipt["why"] == code


def test_deadline_and_noninteractive(tmp_path, monkeypatch):
    hy, ex, srv, calls = setup(tmp_path, "pending")
    monkeypatch.setitem(cat.BY_ID["ui.act"], "timeout_ms", 1)
    assert call(srv, "desk_ui_act", {"steps": [SET]})["error"]["code"] == "needs_confirmation"
    assert "execute" not in calls
    calls.clear()
    ex.confirm = False
    assert call(srv, "desk_ui_act", {"steps": [SET]})["error"]["code"] == "needs_confirmation"
    hy.session["locked"] = True
    assert call(srv, "desk_ui_act", {"steps": [SET]})["error"]["code"] == "locked"
    assert not calls


@pytest.mark.parametrize("args", [{"steps": [SET], "approved": True}, {"steps": [dict(SET, approved=True)]},
                                  {"steps": []}, {"steps": [PRESS] * 13}, {"steps": [{"action": "set", "ref": "x"}]}])
def test_bad_batches_never_prompt(tmp_path, args):
    _, _, srv, calls = setup(tmp_path)
    assert call(srv, "desk_ui_act", args)["error"]["code"] == "bad_args"
    assert not calls


def test_ui_values_stay_out_of_printed_plans_and_denial_receipts(tmp_path):
    _, ex, _, _ = setup(tmp_path, "denied")
    request = {"principal": AGENT, "steps": [{"action": "ui.act", "args": {"steps": [dict(SET, value="private-input")]}}]}
    plan = ex.plan(request)
    assert "private-input" not in json.dumps([plan, ex.check(request)])
    result = ex.apply(plan["plan_id"])
    assert result["error"]["code"] == "denied"
    assert "private-input" not in json.dumps([result, ex.store.load_plan(plan["plan_id"])])
    assert "private-input" not in ex.store.audit_path.read_text()
