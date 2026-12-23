"""An agent turned off in Settings: no helper asks about it, counts it or lists it, unless it's waiting for you."""
import json
import os
import subprocess
import threading
import time
from http.server import BaseHTTPRequestHandler, HTTPServer
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[1]


def env_for(home, **extra):
    return {"PATH": os.environ["PATH"], "HOME": str(home), "XDG_DATA_HOME": str(home / "data"), "XDG_STATE_HOME": str(home / "state"),
            "XDG_CACHE_HOME": str(home / "cache"), "XDG_CONFIG_HOME": str(home / "config"), "T3CODE_HOME": str(home / "t3"), "TZ": "UTC", **extra}


def run(home, name, *args, **extra):
    r = subprocess.run(["node", str(ROOT / "bin" / name), *args], env=env_for(home, **extra), capture_output=True, text=True, timeout=60)
    assert r.returncode == 0, r.stderr
    return json.loads(r.stdout.splitlines()[0])


def turn_off(home, *refs):
    (home / "config/kuwai").mkdir(parents=True, exist_ok=True)
    (home / "config/kuwai/settings.json").write_text(json.dumps({"agentsHidden": list(refs)}))


@pytest.fixture
def devin(tmp_path):
    asked = []

    class Server(BaseHTTPRequestHandler):
        def do_POST(self):
            key = json.loads(self.rfile.read(int(self.headers["Content-Length"])))["metadata"]["api_key"]
            asked.append(key)
            body = json.dumps({"userStatus": {"email": key + "@example.com", "planStatus": {
                "planInfo": {"planName": "Max", "hideDailyQuota": True}, "weeklyQuotaRemainingPercent": 50,
                "weeklyQuotaResetAtUnix": 4102444800}}}).encode()
            self.send_response(200)
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)

        def log_message(self, *a):
            pass

    server = HTTPServer(("127.0.0.1", 0), Server)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    for folder, key in (("devin", "one"), ("devin-personal/devin", "two")):
        d = tmp_path / "data" / folder
        d.mkdir(parents=True)
        (d / "credentials.toml").write_text(f'windsurf_api_key = "{key}"\napi_server_url = "http://127.0.0.1:{server.server_port}"\n')
    yield asked
    server.shutdown()
    server.server_close()


def test_an_off_agents_limits_are_never_asked_for(tmp_path, devin):
    turn_off(tmp_path, "devin")
    assert run(tmp_path, "kuwai-usage")["providers"] == []
    assert devin == []


def test_one_account_off_is_not_asked_for_and_the_other_stays(tmp_path, devin):
    accounts = run(tmp_path, "kuwai-usage", "--off=")["providers"][0]["accounts"]
    refs = {a["email"]: a["refs"] for a in accounts}
    assert len({r[0] for r in refs.values()}) == 2
    assert not any(str(tmp_path) in r[0] for r in refs.values())
    devin.clear()
    left = run(tmp_path, "kuwai-usage", "--off=" + refs["one@example.com"][0])["providers"][0]["accounts"]
    assert [a["email"] for a in left] == ["two@example.com"]
    assert devin == ["two"]


def claude_log(home):
    d = home / ".claude/projects/p"
    d.mkdir(parents=True)
    (d / "s.jsonl").write_text(json.dumps({"type": "assistant", "timestamp": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()), "requestId": "r1",
                                           "message": {"id": "m1", "model": "claude-opus-5-5", "usage": {"input_tokens": 100, "output_tokens": 0}}}) + "\n")


def test_spend_leaves_an_off_agent_out_and_counts_it_once_when_it_returns(tmp_path):
    claude_log(tmp_path)
    assert run(tmp_path, "kuwai-spend", "--off=")["providers"]["claude"]["today"]["tokens"] == 100
    assert "claude" not in run(tmp_path, "kuwai-spend", "--off=claude")["providers"]
    assert run(tmp_path, "kuwai-spend", "--off=")["providers"]["claude"]["today"]["tokens"] == 100


def test_the_spend_report_leaves_an_off_agent_out(tmp_path):
    (tmp_path / "cache/kuwai").mkdir(parents=True)
    day = {"2026-11-22": {"tokens": 300, "cost": 3.0, "unpriced": 0, "models": {"m": 300}}}
    (tmp_path / "cache/kuwai/spend.json").write_text(json.dumps({"version": 1, "files": {}, "days": {"claude": day, "codex": day}}))
    now = {"KUWAI_NOW_MS": "1795348800000"}
    assert {b["provider"] for b in run(tmp_path, "kuwai-spend-report", "7d", **now)["buckets"]} == {"claude", "codex"}
    assert {b["provider"] for b in run(tmp_path, "kuwai-spend-report", "7d", "--off=claude", **now)["buckets"]} == {"codex"}


def test_the_agents_here_are_the_ones_with_a_command(tmp_path):
    for name in ("claude", "agy", "cursor-agent"):
        p = tmp_path / ".local/bin" / name
        p.parent.mkdir(parents=True, exist_ok=True)
        p.write_text("#!/bin/sh\n")
        p.chmod(0o755)
    (tmp_path / ".local/bin/pi").write_text("not a program")
    r = subprocess.run(["/usr/bin/python3", str(ROOT / "bin/kuwai-agents-here")], env={"PATH": str(tmp_path / "none"), "HOME": str(tmp_path)},
                       capture_output=True, text=True, timeout=20)
    assert json.loads(r.stdout) == {"agents": ["claude", "cursor", "antigravity"]}
