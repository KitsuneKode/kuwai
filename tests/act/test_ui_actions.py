"""Tests for ui.snapshot, ui.query, ui.set, ui.press catalog policy and desk_ui MCP tool."""
import json
import pytest

from common import act, cat, owner_desk

import kuwai_mcp as mcp


def _call_mcp(srv, name, args=None, mid=1):
    r = srv.handle({"jsonrpc": "2.0", "id": mid, "method": "tools/call", "params": {"name": name, "arguments": args or {}}})
    return r["result"]["structuredContent"], r["result"]["isError"]


def test_ui_actions_catalog_tiers_and_policy(tmp_path):
    hy, ex, _ = owner_desk(tmp_path)
    assert cat.BY_ID["ui.snapshot"]["tier"] == 0
    assert cat.BY_ID["ui.query"]["tier"] == 0
    assert cat.BY_ID["ui.set"]["tier"] == 2
    assert cat.BY_ID["ui.press"]["tier"] == 2

    act.grant_lease(ex.store, "agent:claude", 600, hy.wall_ms())
    for principal in ("owner-key", "owner-voice", "agent:claude"):
        for step in (
            {"action": "ui.set", "args": {"ref": "settings/bar/show-seconds", "value": True}},
            {"action": "ui.press", "args": {"ref": "settings/bar/reset", "action": "press"}},
        ):
            p = ex.plan({"v": 1, "principal": principal, "steps": [step]})
            assert p["tier"] == 2
            assert ex.apply(p["plan_id"])["error"]["code"] == "needs_confirmation"

    with pytest.raises(act.ActError) as exc:
        ex.plan({"v": 1, "principal": "kuu", "steps": [{"action": "ui.set", "args": {"ref": "x", "value": 1}}]})
    assert exc.value.code == "kuu_suggests_only"

    hy.advance(1)
    p = ex.plan({"v": 1, "principal": "agent:claude", "steps": [{"action": "ui.snapshot", "args": {"panel": "settings"}}]})
    assert p["tier"] == 0
    assert p["steps"][0]["resolved"]["format"] == "compact"
    res = ex.apply(p["plan_id"])
    assert res["ok"]

    p2 = ex.plan({"v": 1, "principal": "kuu", "steps": [{"action": "ui.query", "args": {"query": "seconds"}}]})
    assert p2["tier"] == 0


def test_desk_ui_mcp_compact_delta_privacy_and_secret_safety(tmp_path):
    hy, ex, _ = owner_desk(tmp_path)
    hy.ui_controls = [
        {"ref": "settings/bar/show-seconds", "panel": "settings", "role": "switch", "name": "Show seconds", "value": True, "actions": ["toggle", "set"]},
        {"ref": "settings/ai/api-key", "panel": "settings", "role": "field", "name": "API key", "value": "top-secret-99", "secret": True, "actions": ["set", "clear"]},
        {"ref": "notifications/inbox/msg", "panel": "notifications", "role": "button", "name": "Private alert", "untrusted": True, "actions": ["press"]},
    ]
    srv = mcp.Server(ex, hy, mcp.agent_principal("claude"))

    compact, err = _call_mcp(srv, "desk_ui", {"panel": "settings"})
    assert not err
    assert compact["total"] == 2
    assert 'settings/bar/show-seconds [switch] "Show seconds" =true (toggle,set)' in compact["text"]
    assert "top-secret-99" not in json.dumps(compact)
    assert "=***" in compact["text"]

    delta, err = _call_mcp(srv, "desk_ui", {"panel": "settings", "since": compact["etag"]})
    assert not err
    assert delta == {"v": 1, "unchanged": True, "etag": compact["etag"]}

    as_json, err = _call_mcp(srv, "desk_ui", {"panel": "settings", "format": "json"})
    assert not err
    assert len(json.dumps(compact)) < len(json.dumps(as_json))
    assert len(json.dumps(delta)) < len(json.dumps(compact))
    assert all("value" not in c for c in as_json["controls"] if c["secret"])

    hy.sharing = "1"
    redacted, err = _call_mcp(srv, "desk_ui", {"panel": "notifications", "format": "json"})
    assert not err
    assert "Private alert" not in json.dumps(redacted)
    assert redacted["controls"][0]["name"] == {"untrusted": True, "withheld": "privacy"}

    hy.session["locked"] = True
    locked, err = _call_mcp(srv, "desk_ui", {})
    assert not err
    assert locked["locked"] is True and locked["total"] == 0 and locked["text"] == ""

    bad, err = _call_mcp(srv, "desk_ui", {"unknown_param": 1})
    assert err and bad["error"]["code"] == "bad_request"

    actions_doc, err = _call_mcp(srv, "desk_actions")
    assert not err
    action_ids = {a["id"] for a in actions_doc["actions"]}
    assert "ui.snapshot" in action_ids and "ui.query" in action_ids
    assert "ui.set" not in action_ids and "ui.press" not in action_ids
