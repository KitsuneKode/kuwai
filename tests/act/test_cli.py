"""bin/kuwai-act as a process, with no desktop at all: what it says and that it fails closed."""
import json
import os
import stat
import subprocess

from common import ROOT

ACT = ROOT / "bin" / "kuwai-act"


def env_for(tmp_path):
    rt = tmp_path / "rt"
    rt.mkdir(exist_ok=True)
    return {"HOME": str(tmp_path), "PATH": "/usr/bin:/bin", "XDG_RUNTIME_DIR": str(rt), "XDG_DATA_DIRS": str(tmp_path / "share"),
            "XDG_CACHE_HOME": str(tmp_path / "cache")}


def run(tmp_path, *args, stdin=""):
    r = subprocess.run(["/usr/bin/python3", "-I", str(ACT), *args], env=env_for(tmp_path), input=stdin, capture_output=True, text=True, timeout=20)
    lines = [json.loads(l) for l in r.stdout.splitlines() if l.strip()]
    return r.returncode, lines


def test_no_desktop_means_nothing_runs(tmp_path):
    code, (desk,) = run(tmp_path, "state")
    assert code == 0 and desk["monitors"] == [] and desk["privacy"]["locked"] is None and desk["privacy"]["any"] is True
    code, (doc,) = run(tmp_path, "plan", "-", stdin=json.dumps({"v": 1, "principal": "owner-key", "steps": [{"action": "workspace.go", "args": {"workspace": 1}}]}))
    assert code == 1 and doc["error"]["code"] == "privacy_locked"
    code, (doc,) = run(tmp_path, "plan", "{not json")
    assert code == 1 and doc["error"]["code"] == "bad_request"
    code, (doc,) = run(tmp_path, "apply", "0123456789ab")
    assert code == 1 and doc["error"]["code"] == "no_such_plan"
    code, (doc,) = run(tmp_path, "undo")
    assert code == 1 and doc["error"]["code"] == "nothing_to_undo"
    for line in [json.dumps(doc), json.dumps(desk)]:
        assert "/" not in json.loads(line).get("error", {}).get("say", "")


def test_serve_answers_one_line_per_request(tmp_path):
    reqs = [{"op": "state", "id": 1}, {"op": "catalog", "id": 2}, {"op": "nope", "id": 3}, "x", {"op": "journal", "id": "j"}]
    code, out = run(tmp_path, "serve", stdin="\n".join(json.dumps(r) for r in reqs) + "\nnot json\n")
    assert code == 0 and len(out) == 6
    assert out[0]["id"] == 1 and out[0]["v"] == 1
    assert out[1]["id"] == 2 and any(a["id"] == "origin.return" for a in out[1]["actions"])
    assert out[2]["error"]["code"] == "bad_request" and out[4]["id"] == "j"


def test_verbs_do_and_leases(tmp_path):
    code, (v,) = run(tmp_path, "verbs")
    assert code == 0 and v == json.loads((ROOT / "contracts" / "fixtures" / "verbs.json").read_text())
    r = subprocess.run(["/usr/bin/python3", "-I", str(ACT), "do", "not-a-verb"], env=env_for(tmp_path), capture_output=True, text=True)
    assert r.returncode == 2
    code, (l,) = run(tmp_path, "lease", "grant", "agent:claude", "--ttl", "60")
    assert code == 0 and l["lease"]["principal"] == "agent:claude"
    code, (l,) = run(tmp_path, "lease", "grant", "owner-key")
    assert code == 1 and l["error"]["code"] == "bad_principal"
    code, (ls,) = run(tmp_path, "lease", "list")
    assert [x["principal"] for x in ls["leases"]] == ["agent:claude"]
    f = tmp_path / ".local" / "state" / "kuwai" / "act" / "leases.json"
    assert stat.S_IMODE(os.stat(f).st_mode) == 0o600
    code, (rv,) = run(tmp_path, "lease", "revoke")
    assert rv["revoked"] == 1
    audit = (tmp_path / ".local" / "state" / "kuwai" / "act-audit.jsonl").read_text()
    assert "claude" not in audit


def test_mcp_process_handshake(tmp_path):
    msgs = [{"jsonrpc": "2.0", "id": 1, "method": "initialize", "params": {"protocolVersion": "2025-06-18"}},
            {"jsonrpc": "2.0", "id": 2, "method": "tools/call", "params": {"name": "desk_plan", "arguments": {"steps": [{"action": "workspace.go", "args": {"workspace": 1}}]}}}]
    code, out = run(tmp_path, "mcp", "--agent", "Codex", stdin="\n".join(json.dumps(m) for m in msgs) + "\n")
    assert code == 0 and out[0]["result"]["serverInfo"]["name"] == "kuwai"
    res = out[1]["result"]
    assert res["isError"] is True and res["structuredContent"]["error"]["code"] in ("privacy_locked", "privacy_sharing", "lease_required")
