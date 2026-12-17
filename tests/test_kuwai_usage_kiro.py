import json
import os
import select
import shutil
import sqlite3
import subprocess
import threading
import time
from contextlib import closing
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import parse_qs, urlsplit

import pytest

USAGE = Path(__file__).resolve().parents[1] / "bin/kuwai-usage"


def profile(root, name, expires=4102444800, fallback=False):
    file = root / "kiro-cli/data.sqlite3"
    file.parent.mkdir(parents=True, exist_ok=True)
    token = dict(access_token=name, refresh_token=name, expires_at=expires)
    if not fallback:
        token["profile_arn"] = "profile/" + name
    with closing(sqlite3.connect(file)) as db:
        db.execute("CREATE TABLE auth_kv (key TEXT, value TEXT)")
        db.execute("CREATE TABLE state (key TEXT, value TEXT)")
        key = "kirocli:odic:token" if fallback else "kirocli:social:token"
        db.execute("INSERT INTO auth_kv VALUES (?, ?)", (key, json.dumps(token)))
        db.execute("INSERT INTO state VALUES (?, ?)", ("api.codewhisperer.profile", json.dumps({"arn": "profile/" + name})))
        db.commit()
    return file


@pytest.fixture
def server(tmp_path):
    calls = []
    release = threading.Event()

    class Handler(BaseHTTPRequestHandler):
        def log_message(self, *args):
            pass

        def reply(self, code, body=None):
            data = json.dumps(body).encode()
            self.send_response(code)
            self.send_header("Content-Type", "application/json")
            self.send_header("Content-Length", str(len(data)))
            self.end_headers()
            self.wfile.write(data)

        def do_POST(self):
            body = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
            if self.path.endswith("/GetUserStatus"):
                release.wait(5)
                return self.reply(200, {"userStatus": {"planStatus": {"weeklyQuotaRemainingPercent": 75}}})
            if self.path != "/refreshToken" or self.headers.get_content_type() != "application/json":
                return self.reply(400)
            name = body["refreshToken"]
            calls.append(("refresh", name))
            field = "access_token" if name == "expired" else "accessToken"
            self.reply(200, {field: "new-" + name})

        def do_GET(self):
            url = urlsplit(self.path)
            name = self.headers["Authorization"].removeprefix("Bearer ")
            calls.append(("usage", name))
            expected = dict(isEmailRequired=["false"], origin=["AI_EDITOR"], resourceType=["AGENTIC_REQUEST"],
                            profileArn=["profile/" + name.removeprefix("new-")])
            if (url.path != "/getUsageLimits" or parse_qs(url.query) != expected or self.headers["User-Agent"] != "KiroCLI"
                    or self.headers["Accept"] != "application/json"):
                return self.reply(400)
            if name in ("401", "403"):
                return self.reply(int(name))
            if name.endswith("denied"):
                return self.reply(401)
            self.reply(200, {"subscriptionInfo": {"subscriptionTitle": "KIRO PRO+"},
                             "usageBreakdownList": [{"resourceType": "CREDIT", "usageLimit": 50, "currentUsage": 10}]})

    with ThreadingHTTPServer(("127.0.0.1", 0), Handler) as srv:
        threading.Thread(target=srv.serve_forever, daemon=True).start()
        url = f"http://127.0.0.1:{srv.server_port}"
        env = dict(PATH=os.environ["PATH"], HOME=str(tmp_path), XDG_DATA_HOME=str(tmp_path / "data"),
                   XDG_STATE_HOME=str(tmp_path / "state"), T3CODE_HOME=str(tmp_path / "t3"), KUWAI_T3_TOKEN="unused",
                   KUWAI_KIRO_AUTH_URL=url + "/refreshToken", KUWAI_KIRO_API_URL=url)
        try:
            yield env, calls, release
        finally:
            release.set()
            srv.shutdown()


def snapshot(env, runtime="node"):
    run = subprocess.run([runtime, USAGE], env=env, capture_output=True, text=True, check=True, timeout=15)
    return json.loads(run.stdout)


@pytest.mark.parametrize("runtime", ["node", pytest.param("bun", marks=pytest.mark.skipif(not shutil.which("bun"), reason="optional runtime"))])
def test_profile_discovery_and_realpath_deduplication(tmp_path, server, runtime):
    env, calls, _ = server
    data = tmp_path / "data"
    first = profile(data, "main")
    profile(tmp_path / ".kiro2/data", "second", fallback=True)
    profile(data / "work", "third")
    alias = tmp_path / ".kiro/data/kiro-cli/data.sqlite3"
    alias.parent.mkdir(parents=True)
    alias.symlink_to(first)
    out = snapshot(env, runtime)
    assert sorted(calls) == [("usage", n) for n in ("main", "second", "third")]
    provider, = out["providers"]
    assert (provider["label"], provider["driver"], provider["color"]) == ("Kiro", "kiro", "#9046ff")
    accounts = provider["accounts"]
    assert [a["name"] for a in accounts] == ["Kiro", "Kiro-2", "Kiro-3"]
    assert len({a["key"] for a in accounts}) == 3
    assert all(a["plan"] == "Pro+" and a["windows"][0]["used"] == 20 and a["direct"] for a in accounts)
    assert "profile/" not in json.dumps(out)


@pytest.mark.parametrize("name,expiry", [("expired", 1), ("unknown", None), ("soon", 30), ("401", "2100-01-01T00:00:00Z"), ("403", 4102444800000)])
def test_refresh_is_in_memory_and_retries_once(tmp_path, server, name, expiry):
    env, calls, _ = server
    file = profile(tmp_path / "custom", name, time.time() + 30 if expiry == 30 else expiry)
    profile(tmp_path / "data", "ignored")
    before = file.read_bytes()
    env["KUWAI_KIRO_DB_PATHS"] = f"{file}:{file}"
    out = snapshot(env)
    assert out["providers"][0]["accounts"][0]["note"] == "40 monthly left"
    initial = [("usage", name)] if name in ("401", "403") else []
    assert calls == initial + [("refresh", name), ("usage", "new-" + name)]
    assert before == file.read_bytes()
    assert "new-" not in json.dumps(out)


def test_broken_locked_and_unauthorized_profiles_are_isolated(tmp_path, server):
    env, calls, _ = server
    bad = tmp_path / "bad"
    bad.write_text("broken")
    locked = profile(tmp_path / "locked", "locked")
    denied = profile(tmp_path / "denied", "denied")
    good = profile(tmp_path / "good", "good")
    env["KUWAI_KIRO_DB_PATHS"] = os.pathsep.join(map(str, (bad, locked, denied, good, tmp_path / "absent")))
    with closing(sqlite3.connect(locked)) as db:
        db.execute("BEGIN EXCLUSIVE")
        out = snapshot(env)
    assert len(out["providers"][0]["accounts"]) == 1
    assert sorted(calls) == sorted([("usage", "denied"), ("refresh", "denied"), ("usage", "new-denied"), ("usage", "good")])


def test_unsafe_endpoint_is_rejected(tmp_path, server):
    env, calls, _ = server
    profile(tmp_path / "data", "expired", 1)
    env["KUWAI_KIRO_API_URL"] = "http://127.0.0.1.example.invalid/getUsageLimits"
    assert snapshot(env)["providers"] == []
    assert not calls


def test_watch_delivers_kiro_while_devin_waits_and_preserves_cache(tmp_path, server):
    env, _, release = server
    profile(tmp_path / "data", "main")
    devin = tmp_path / "data/devin"
    devin.mkdir()
    (devin / "credentials.toml").write_text(f'windsurf_api_key = "test"\napi_server_url = "{env["KUWAI_KIRO_API_URL"]}"\n')
    cache = tmp_path / "state/kuwai/usage-t3.json"
    cache.parent.mkdir(parents=True)
    old = json.dumps(dict(source="t3", cachedAt=time.time() * 1000, providers=[
        dict(driver="codex", accounts=[dict(key="codex:test", driver="codex", windows=[])])]))
    cache.write_text(old)
    with subprocess.Popen(["node", USAGE, "--watch"], env=env, stdout=subprocess.PIPE, bufsize=0) as proc:
        try:
            for _ in range(3):
                assert select.select([proc.stdout], [], [], 3)[0]
                out = json.loads(proc.stdout.readline())
                assert out["source"] == "t3-cached"
                drivers = {p["driver"] for p in out["providers"]}
                if "kiro" in drivers and not release.is_set():
                    assert drivers == {"codex", "kiro"}
                    release.set()
                if "devin" in drivers:
                    break
            assert drivers == {"codex", "kiro", "devin"}
        finally:
            proc.terminate()
    assert {p["driver"] for p in snapshot(env)["providers"]} == drivers
    assert cache.read_text() == old


def test_direct_reading_replaces_only_matching_kittymux_summary(tmp_path, server):
    env, _, _ = server
    profile(tmp_path / "data", "main")
    cache = tmp_path / "state/kittymux/agent-usage.json"
    cache.parent.mkdir(parents=True)
    cache.write_text(json.dumps({"providers": [{"name": name, "rows": [{"label": "mo", "pct": 42}]}
                                               for name in ("kiro", "codex")]}))
    providers = {p["driver"]: p["accounts"] for p in snapshot(env)["providers"]}
    assert len(providers["kiro"]) == 1
    assert providers["kiro"][0]["windows"][0]["used"] == 20
    assert providers["codex"][0]["windows"][0]["used"] == 42
