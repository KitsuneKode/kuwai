import json
import shutil
import subprocess
import sys
import threading
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "tests/act"))
from common import act, owner_desk
import kuwai_mcp as mcp

TOKEN = "sk-ant-" + "x7Q" * 12
JWT = "eyJhbGciOi" + "JIUzI1NiJ9." + "eyJzdWIiOi" + "J0ZXN0In0.signed"
SECRETS = [TOKEN, JWT, "Bearer bearer-canary", "windsurf_api_key=wind-canary",
           "refresh_token=refresh-canary", "password=pass-canary", "t3token=t3-canary"]


def clean(text):
    assert TOKEN not in text and JWT not in text and "-canary" not in text


def cli(home, *args):
    return subprocess.run([sys.executable, "-I", ROOT / "bin/kuwai-act", *args],
                          env={"HOME": str(home), "PATH": "/usr/bin:/bin", "XDG_RUNTIME_DIR": str(home / "rt"),
                               "XDG_DATA_DIRS": str(home / "share")}, text=True, capture_output=True, timeout=15)


def test_audit_reprojects_legacy_and_untrusted_fields(tmp_path):
    store = act.Store(tmp_path / ".local/state/kuwai")
    store.dir.mkdir(parents=True)
    unsafe = {"ts": 1, "principal": "agent:sk-ant-sample-canary", "action": TOKEN,
              "why": "password=pass-canary", "args": {"clipboard": "clipboard-canary"}}
    store.audit_path.write_text(json.dumps(unsafe) + "\n" + "broken-canary\n")
    for args in ([], ["--json"]):
        r = cli(tmp_path, "audit", *args)
        assert r.returncode == 0 and "unknown" in r.stdout
        clean(r.stdout + r.stderr)
    for i, secret in enumerate(SECRETS):
        store.audit(ts=i, principal="agent:" + secret, verb=secret, reason=secret, outcome=secret,
                    clipboard="clipboard-canary", args={"password": "input-canary"})
    clean(store.audit_path.read_text())
    assert len(store.audit_entries()) == len(SECRETS) + 1
    for args in ([], ["--json"]):
        r = cli(tmp_path, "audit", *args)
        assert r.returncode == 0 and "refused" in r.stdout
        clean(r.stdout + r.stderr)


@pytest.mark.parametrize("secret", SECRETS)
def test_receipts_and_mcp_both_representations(tmp_path, secret):
    hy, ex, _ = owner_desk(tmp_path)
    principal = "agent:test"
    srv = mcp.Server(ex, hy, principal)
    hy.ui_controls = [{"ref": "test", "name": "Result", "value": secret},
                      {"ref": "more", "name": "More", "value": {"windsurf_api_key": "nested-canary",
                                                               "refresh_token": "nested-canary", "password": "nested-canary"}}]

    def call(name, args):
        result = srv.handle({"jsonrpc": "2.0", "id": 1, "method": "tools/call",
                             "params": {"name": name, "arguments": args}})["result"]
        clean(json.dumps(result))
        assert json.loads(result["content"][0]["text"]) == result["structuredContent"]
        return result

    snapshot = call("desk_ui", {"format": "json"})
    assert not snapshot["isError"] and snapshot["structuredContent"]["controls"][0]["value"] == "[secret removed]"
    assert not call("desk_ui", {})["isError"]
    assert call("desk_plan", {"steps": [{"action": secret}]})["isError"]
    assert call("desk_ui_act", {"steps": [{"ref": "test", "action": "set", "value": secret}]})["isError"]
    clean(json.dumps(act.ActError("bad_args", detail=secret).result()))
    clean(json.dumps(act.Ask("window", [{"label": secret}]).result()))
    clean(ex.store.audit_path.read_text())


def test_cli_error_and_audit_hide_invalid_request(tmp_path):
    request = {"principal": "agent:test", "steps": [{"action": TOKEN, "args": {"query": " ".join(SECRETS)}}]}
    r = cli(tmp_path, "plan", json.dumps(request))
    assert r.returncode == 1 and json.loads(r.stdout)["error"]["code"] == "unknown_action"
    clean(r.stdout + r.stderr)
    r = cli(tmp_path, "audit", "--json")
    assert json.loads(r.stdout)["entries"][0]["reason"] == "unknown_action"
    clean(r.stdout + r.stderr)


@pytest.mark.skipif(not shutil.which("node"), reason="kuwai-usage requires Node")
def test_usage_discards_auth_failure_headers_and_body(tmp_path):
    seen = []

    class Deny(BaseHTTPRequestHandler):
        def do_POST(self):
            body = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
            seen.append(body["metadata"]["api_key"])
            self.deny()

        def do_GET(self):
            seen.append(self.headers.get("Authorization"))
            self.deny()

        def deny(self):
            self.send_response(401)
            self.send_header("WWW-Authenticate", "Bearer bearer-canary")
            self.end_headers()
            self.wfile.write(json.dumps({"error": " ".join(SECRETS)}).encode())

        def log_message(self, *args):
            pass

    with ThreadingHTTPServer(("127.0.0.1", 0), Deny) as server:
        userdata = tmp_path / ".t3/userdata"
        userdata.mkdir(parents=True)
        (userdata / "server-runtime.json").write_text(json.dumps({"port": server.server_port}))
        profile = tmp_path / ".local/share/devin"
        profile.mkdir(parents=True)
        (profile / "credentials.toml").write_text(
            f'windsurf_api_key = "{TOKEN}"\napi_server_url = "http://127.0.0.1:{server.server_port}"\n')
        thread = threading.Thread(target=server.serve_forever)
        thread.start()
        try:
            r = subprocess.run([shutil.which("node"), ROOT / "bin/kuwai-usage"],
                               env={"HOME": str(tmp_path), "PATH": "/usr/bin:/bin", "KUWAI_T3_TOKEN": "t3-canary"},
                               text=True, capture_output=True, timeout=15)
        finally:
            server.shutdown()
            thread.join()
    assert set(seen) == {"Bearer t3-canary", TOKEN}
    assert r.returncode == 0 and json.loads(r.stdout)["providers"] == []
    clean(r.stdout + r.stderr)


def test_journal_is_private_bounded_and_scrubs_legacy_rows(tmp_path):
    from concurrent.futures import ThreadPoolExecutor

    store = act.Store(tmp_path)
    store.journal_path.write_text("broken\n" + "".join(
        json.dumps({"i": i, "detail": TOKEN}) + "\n" for i in range(510)))
    store.journal_path.chmod(0o644)
    with ThreadPoolExecutor(4) as pool:
        list(pool.map(lambda secret: store.journal(text=secret, args={"password": "input-canary"},
                                                    nested=[{"secret": True, "value": "text-canary"}]), SECRETS))
    text = store.journal_path.read_text()
    clean(text)
    rows = [json.loads(line) for line in text.splitlines()]
    assert len(rows) == 500 and rows[0]["i"] == 10 + len(SECRETS)
    assert all(row["text"] == "[secret removed]" for row in rows[-len(SECRETS):])
    assert store.journal_path.stat().st_mode & 0o777 == 0o600
