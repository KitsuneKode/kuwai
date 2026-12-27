"""kuwai mcp over stdio against the fake desktop: tools, annotations, a fixed principal, two-step apply."""
import io
import json

from common import act, heard, owner_desk

import kuwai_mcp as mcp


def session(tmp_path, name="claude"):
    hy, ex, here = owner_desk(tmp_path)
    return hy, ex, here, mcp.Server(ex, hy, mcp.agent_principal(name))


def call(srv, name, args=None, mid=1):
    r = srv.handle({"jsonrpc": "2.0", "id": mid, "method": "tools/call", "params": {"name": name, "arguments": args or {}}})
    return heard(r["result"]), r["result"]["isError"]


def test_handshake_and_tool_annotations(tmp_path):
    hy, ex, here, srv = session(tmp_path)
    lines = [json.dumps({"jsonrpc": "2.0", "id": 1, "method": "initialize", "params": {"protocolVersion": "2025-06-18", "capabilities": {}, "clientInfo": {"name": "t"}}}),
             json.dumps({"jsonrpc": "2.0", "method": "notifications/initialized"}),
             json.dumps({"jsonrpc": "2.0", "id": 2, "method": "tools/list"}),
             "not json",
             json.dumps({"jsonrpc": "2.0", "id": 3, "method": "resources/list"})]
    out = io.StringIO()
    mcp.serve(srv, io.StringIO("\n".join(lines) + "\n"), out)
    replies = [json.loads(l) for l in out.getvalue().splitlines()]
    assert len(replies) == 4
    assert replies[0]["result"]["protocolVersion"] == "2025-06-18"
    tools = {t["name"]: t for t in replies[1]["result"]["tools"]}
    assert set(tools) == {"buckets", "bucket_done", "desk_state", "desk_ui", "desk_ui_act", "desk_actions", "desk_plan", "desk_apply", "desk_undo",
                          "desktop_start", "desktop_find", "desktop_web", "desktop_film", "desktop_hand", "desktop_change", "desktop_look", "desktop_input", "desktop_run", "desktop_status", "desktop_stop"}
    assert tools["desk_state"]["annotations"]["readOnlyHint"] is True
    assert tools["desk_ui"]["annotations"]["readOnlyHint"] is True
    assert tools["desk_apply"]["annotations"]["readOnlyHint"] is False
    assert {n for n, t in tools.items() if t["annotations"]["openWorldHint"]} == {"desktop_run", "desktop_input", "desktop_change", "desktop_web"}
    assert replies[2]["error"]["code"] == -32700 and replies[3]["error"]["code"] == -32601


def test_agent_drives_only_with_a_lease_and_only_navigation(tmp_path):
    hy, ex, here, srv = session(tmp_path)
    st, err = call(srv, "desk_state")
    assert not err and all("text" not in c["title"] for c in st["clients"])
    ids = {line.split()[0] for line in call(srv, "desk_actions")[0].splitlines()}
    assert "workspace.go" in ids and not any(i.startswith("panel.") for i in ids) and "session.lock" not in ids
    hy.sharing = None
    act.grant_lease(ex.store, "agent:claude", 600, hy.wall_ms())
    res, err = call(srv, "desk_plan", {"steps": [{"action": "workspace.go", "args": {"workspace": 1, "monitor": 1}}]})
    assert err and res["error"]["code"] == "privacy_sharing"
    act.revoke_leases(ex.store, hy.wall_ms())
    hy.sharing = "0"
    res, err = call(srv, "desk_plan", {"steps": [{"action": "workspace.go", "args": {"workspace": 1, "monitor": 1}}]})
    assert err and res["error"]["code"] == "lease_required"
    act.grant_lease(ex.store, "agent:claude", 600, hy.wall_ms())
    res, err = call(srv, "desk_plan", {"steps": [{"action": "workspace.go", "args": {"workspace": 1, "monitor": 1}}, {"action": "origin.return"}]})
    assert not err, res
    pid = res["plan_id"]
    res, err = call(srv, "desk_apply", {"plan_id": pid})
    assert not err and res["ok"] and hy.active == here
    res, err = call(srv, "desk_plan", {"steps": [{"action": "panel.open", "args": {"panel": "launcher"}}]})
    assert err and res["error"]["code"] == "principal_not_allowed"
    res, err = call(srv, "desk_plan", {"steps": [{"action": "workspace.go", "args": {"workspace": 1}}], "principal": "owner-key"})
    assert err and res["error"]["code"] == "bad_request"


def test_an_agent_cannot_apply_or_undo_someone_elses_plan(tmp_path):
    hy, ex, here, srv = session(tmp_path)
    owner_plan = ex.plan({"v": 1, "principal": "owner-key", "steps": [{"action": "workspace.go", "args": {"workspace": 4}}]})
    res, err = call(srv, "desk_apply", {"plan_id": owner_plan["plan_id"]})
    assert err and res["error"]["code"] == "no_such_plan"
    assert hy.log == []
    ex.apply(owner_plan["plan_id"])
    res, err = call(srv, "desk_undo")
    assert err and res["error"]["code"] == "nothing_to_undo"


def test_principal_names_are_sanitized():
    assert mcp.agent_principal("Claude Code") == "agent:claude-code"
    assert mcp.agent_principal("owner-key") == "agent:owner-key"
    assert mcp.agent_principal("") == "agent:mcp"
    assert act.valid_principal(mcp.agent_principal("../../x;rm"))


def test_agent_gets_a_title_free_choice(tmp_path):
    hy, ex, _, srv = session(tmp_path)
    act.grant_lease(ex.store, "agent:claude", 60, hy.wall_ms())
    hy.add_window("kitty", title="private title")
    res, err = call(srv, "desk_plan", {"steps": [{"action": "app.focus_or_open", "args": {"app": "kitty"}}]})
    assert err and res["status"] == "ask" and len(res["error"]["candidates"]) == 2
    assert "private title" not in json.dumps(res) and not hy.log and not hy.ipc_log


def test_the_catalog_says_each_thing_once_and_names_apps_when_asked(tmp_path):
    hy, ex, _, srv = session(tmp_path)
    hy.app_list = [dict(hy.app_list[0], id=f"org.example.app{n}") for n in range(200)]
    text, err = call(srv, "desk_actions")
    assert not err and len(text) < 2000 and "200 are installed" in text and "org.example" not in text
    assert "volume.set level=0..100" in text and "workspace.go workspace [monitor]" in text and "eDP-1, DP-3" in text
    assert call(srv, "desk_actions", {"query": "app17"})[0].count("org.example.app17") == 11
    assert call(srv, "desk_actions", {"other": 1})[1] and call(srv, "desk_actions", {"query": 3})[1]


def test_a_model_is_told_the_choices_and_the_server_keeps_the_limits(tmp_path):
    hy, ex, _, srv = session(tmp_path)
    tools = srv.handle({"jsonrpc": "2.0", "id": 1, "method": "tools/list"})["result"]["tools"]
    text = json.dumps([t["inputSchema"] for t in tools])
    assert not any(word in text for word in mcp.SERVER_CHECKS)
    assert '"enum": ["left", "right", "middle"]' in text and '"required": ["plan_id"]' in text
    paid = json.dumps([{k: t[k] for k in ("name", "description", "inputSchema")} for t in tools], ensure_ascii=False, separators=(",", ":"))
    assert len(paid) < 7200


def test_bucket_access(tmp_path, monkeypatch):
    import kuwai_buckets as b
    monkeypatch.setenv("XDG_DATA_HOME", str(tmp_path))
    hy, ex, _, srv = session(tmp_path)
    store = b.Store()
    with store.edit() as s:
        rows = b.add(s, "inbox", [dict(text=str(n)) for n in range(11)], "Phone")
        row = rows[-1]
        row["picture"] = store.save_picture(b"sample")
        row["readable"] = "hidden from list"
    assert call(srv, "buckets")[0]["data"] == {}
    act.grant_lease(ex.store, srv.principal, 600, hy.wall_ms())
    assert call(srv, "buckets")[0]["data"] == {}
    args = {"bucket": "inbox", "item": row["id"]}
    assert call(srv, "buckets", args)[1]
    assert call(srv, "bucket_done", args)[1]
    act.revoke_leases(ex.store, hy.wall_ms())
    with store.edit() as s:
        s["grants"] = ["inbox"]
    plan = {"steps": [{"action": "workspace.go", "args": {"workspace": 1, "monitor": 1}}]}
    assert call(srv, "desk_plan", plan)[0]["error"]["code"] == "lease_required"
    hy.session["locked"] = True
    hy.sharing = "1"
    listing, err = call(srv, "buckets", {"bucket": "inbox"})
    assert not err and "untrusted" in listing and listing["data"]["next"] == 10
    assert "hidden from list" not in str(listing)
    assert call(srv, "buckets", args)[0]["data"]["readable"] == "hidden from list"
    assert call(srv, "buckets", dict(args, bucket="replicate"))[1]
    assert call(srv, "buckets", dict(args, principal="owner-key"))[1]
    assert not call(srv, "bucket_done", args)[1]
    assert store.read()["items"][0]["done"]
    msg = dict(jsonrpc="2.0", id=1, method="tools/call", params=dict(name="buckets", arguments=dict(args, picture=True)))
    assert srv.handle(msg)["result"]["content"][1]["type"] == "image"
    with store.edit() as s:
        s["grants"] = ["*"]
    assert "replicate" in call(srv, "buckets")[0]["data"]
    assert ex.store.audit_entries()[-1]["verb"] == "buckets"
    for bad in ("owner-key", "kuu", "agent:", "agent:bad name", "agent:a\n"):
        srv.principal = bad
        assert call(srv, "buckets")[1] and call(srv, "bucket_done", args)[1]
    srv.principal = "agent:claude"
    original = b.Store.edit
    def revoke_before_write(self):
        with original(self) as s:
            s["grants"] = []
            s["items"][0]["done"] = False
        return original(self)
    monkeypatch.setattr(b.Store, "edit", revoke_before_write)
    assert call(srv, "bucket_done", args)[1]
    assert not store.read()["items"][0]["done"]
    audit = ex.store.audit_entries()[-1]
    assert audit["verb"] == "bucket_done" and audit["outcome"] == "denied"
