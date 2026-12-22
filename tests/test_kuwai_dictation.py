"""bin/kuwai-dictation, against fake voxtype, shuush and systemctl on PATH: what Settings → Dictation reads,
the only choices it may change, and a restart that never cuts a take short."""
import json
import os
import shutil
import subprocess
import sys
import time
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[1]
HELPER = ROOT / "bin" / "kuwai-dictation"

STATUS = {"alt": "idle", "model": "/home/x/.local/share/voxtype/models/parakeet-unified-en-0.6b-fp16/", "backend": "GPU (Vulkan)"}
CONFIG = {"engine": "parakeet", "audio.warm_mic_secs": 3, "audio.release_tail_ms": 400, "audio.queue_dictations": True,
          "output.preedit": True, "parakeet.idle_unload_secs": 120, "parakeet.on_demand_loading": False}
DOCTOR = {"checks": [{"id": "llm_ready", "status": "ok"}]}
LEARN = {"total_rules": 43, "by_source": {"seed": 32, "user fix": 4, "edit-watch": 0, "accepted hint": 1, "auto": 6, "junk": 9},
         "pending_fixes": 6, "pending_vocab": 1, "vocab": {"global": 55}}
LATENCY = {"overall": {"metrics": {"release_to_done_ms": {"n": 12, "p50": 610, "p90": 1180, "p95": 1400}}}}


def fake(path, name, body):
    p = path / name
    p.write_text("#!/bin/sh\n" + body)
    p.chmod(0o755)


def answers(path, name, table):
    """A fake whose answer to `NAME ARGS…` is table[ARGS joined by space], else exit 2; every call is logged."""
    data = path / (name + ".json")
    data.write_text(json.dumps(table))
    fake(path, name, f'echo "$*" >> "{path}/{name}.calls"\n'
                     f'exec python3 -c \'import json,sys; t=json.load(open(sys.argv[1])); k=" ".join(sys.argv[2:]); '
                     f'v=t.get(k); sys.exit(2) if v is None else print(v if isinstance(v,str) else json.dumps(v))\' "{data}" "$@"\n')


@pytest.fixture
def env(tmp_path):
    bin_ = tmp_path / "bin"
    bin_.mkdir()
    run = tmp_path / "run"
    (run / "voxtype").mkdir(parents=True)
    (run / "voxtype" / "state").write_text("idle\n")
    cfg = tmp_path / "config"
    (cfg / "voxtype").mkdir(parents=True)
    tools = tmp_path / "tools"
    tools.mkdir()
    (tools / "python3").symlink_to(shutil.which("python3") or sys.executable)
    fake(bin_, "systemctl", f'echo "$*" >> "{bin_}/systemctl.calls"\n')
    e = {"PATH": f"{bin_}:{tools}", "HOME": str(tmp_path), "XDG_RUNTIME_DIR": str(run), "XDG_CONFIG_HOME": str(cfg),
         "SHUUSH_LOCAL_URL": "http://127.0.0.1:9"}
    return {"bin": bin_, "run": run, "cfg": cfg, "env": e}


def voxtype(env, status=STATUS, config=CONFIG, sets=("ok",)):
    table = {"status --format json --extended": status, "config get --json": config}
    for key, values in {"audio.warm_mic_secs": ("0", "3", "5"), "audio.release_tail_ms": ("0", "200", "400", "600"),
                        "audio.queue_dictations": ("true", "false"), "output.preedit": ("true", "false")}.items():
        for v in values:
            table[f"config set {key} {v}"] = "ok"
    answers(env["bin"], "voxtype", table)


def shuush(env, doctor=DOCTOR, learn=LEARN, latency=LATENCY, reliability=None):
    table = {"doctor --json": doctor, "learn stats --json": learn, "stats latency --json": latency}
    if reliability is not None:
        table["stats reliability --json"] = reliability
    answers(env["bin"], "shuush", table)


def run(env, *args):
    out = subprocess.run([str(HELPER), *args], env=env["env"], capture_output=True, text=True, timeout=30)
    return out.returncode, json.loads(out.stdout) if out.stdout.strip() else None


def calls(env, name):
    p = env["bin"] / (name + ".calls")
    return p.read_text().splitlines() if p.exists() else []


def test_read_reports_engine_choices_last_take_and_shuush(env):
    voxtype(env)
    shuush(env, reliability={"overall": {"delivered": 97, "total": 100}})
    (env["cfg"] / "voxtype" / "postprocess.env").write_text('PP_LOCAL_MODEL="qwen3:4b"\nPP_ORDER="groq groq2 openrouter"\n')
    now = int(time.time() * 1000)
    (env["run"] / "voxtype" / "outcome.json").write_text(json.dumps({"outcome": "ok", "at_ms": now - 30_000, "chars": 157, "limit_reached": False}))
    code, r = run(env, "read")
    assert code == 0
    v = r["voxtype"]
    assert v["installed"] and v["running"] and v["answered"]
    assert (v["engine"], v["model"], v["gpu"], v["state"]) == ("parakeet", "parakeet-unified-en-0.6b-fp16", True, "idle")
    assert (v["model_state"], v["unload_after"]) == ("loaded", 120)
    assert v["config"] == {"warm": 3, "tail": 400, "queue": True, "preedit": True}
    assert r["last"] == {"outcome": "ok", "at": now - 30_000, "chars": 157, "limit": False}
    s = r["shuush"]
    assert s["order"] == ["groq", "groq2", "openrouter"] and s["offline"] is False and s["cleanup_ready"] is True
    assert s["learn"]["by_source"] == {"seed": 32, "auto": 6, "user fix": 4, "accepted hint": 1, "edit-watch": 0}
    assert (s["learn"]["pending_fixes"], s["learn"]["pending_vocab"], s["learn"]["vocab"]) == (6, 1, 55)
    assert s["speed"] == {"n": 12, "p50": 610, "p90": 1180}
    assert s["delivered"] == {"n": 100, "rate": 0.97}


def test_missing_engine_and_cleanup_are_said_not_guessed(env):
    code, r = run(env, "read")
    assert code == 0
    assert r["voxtype"] == {"installed": False} and r["shuush"] == {"installed": False} and r["last"] is None


def test_a_stopped_daemon_and_an_old_take_mean_set_aside(env):
    voxtype(env, status={"alt": "stopped"})
    shuush(env, latency={"overall": {"metrics": {"release_to_done_ms": None}}})
    (env["run"] / "voxtype" / "state").write_text("stopped\n")
    code, r = run(env, "read")
    assert r["voxtype"]["running"] is False and r["voxtype"]["model_state"] == ""
    assert r["shuush"]["speed"] is None and r["shuush"]["delivered"] is None
    voxtype(env)
    (env["run"] / "voxtype" / "state").write_text("idle\n")
    (env["run"] / "voxtype" / "outcome.json").write_text(json.dumps({"outcome": "ok", "at_ms": 1000, "chars": 5}))
    assert run(env, "read")[1]["voxtype"]["model_state"] == "unloaded"


def test_offline_order_and_default_order_come_from_shuushs_env(env):
    voxtype(env)
    shuush(env)
    assert run(env, "read")[1]["shuush"]["order"] == ["local", "groq"]
    (env["cfg"] / "voxtype" / "postprocess.env").write_text("export PP_ORDER='local'  # offline\n")
    s = run(env, "read")[1]["shuush"]
    assert s["order"] == ["local"] and s["offline"] is True


def test_garbage_from_the_tools_is_never_passed_on(env):
    fake(env["bin"], "voxtype", 'echo "not json"\n')
    fake(env["bin"], "shuush", "exit 1\n")
    (env["run"] / "voxtype" / "outcome.json").write_text('{"outcome": "<b>rm -rf</b>", "at_ms": 1}')
    (env["run"] / "voxtype" / "state").write_text("$(reboot)\n")
    (env["cfg"] / "voxtype" / "postprocess.env").write_text('PP_ORDER="groq ../../etc $(x) local"\n')
    code, r = run(env, "read")
    assert code == 0
    assert r["voxtype"]["answered"] is False and r["voxtype"]["state"] == "" and r["last"] is None
    assert r["shuush"]["order"] == ["groq", "local"] and r["shuush"]["learn"] is None


@pytest.mark.parametrize("name,value,key,sent", [
    ("warm", "5", "audio.warm_mic_secs", "5"),
    ("tail", "0", "audio.release_tail_ms", "0"),
    ("queue", "off", "audio.queue_dictations", "false"),
    ("preedit", "on", "output.preedit", "true"),
])
def test_set_passes_one_allowed_key_and_value_as_arguments(env, name, value, key, sent):
    voxtype(env)
    code, r = run(env, "set", name, value)
    assert code == 0 and r["ok"] is True
    assert calls(env, "voxtype") == [f"config set {key} {sent}"]


@pytest.mark.parametrize("name,value", [("warm", "7"), ("tail", "1000"), ("queue", "maybe"), ("engine", "whisper"),
                                         ("hotkey.key", "F1"), ("warm", "3; rm -rf ~"), ("preedit", "")])
def test_set_refuses_anything_else_without_calling_voxtype(env, name, value):
    voxtype(env)
    code, r = run(env, "set", name, value)
    assert code == 1 and r["ok"] is False
    assert calls(env, "voxtype") == []


def test_set_reports_a_refusal_from_voxtype(env):
    fake(env["bin"], "voxtype", "exit 2\n")
    code, r = run(env, "set", "warm", "5")
    assert code == 1 and r == {"ok": False, "why": "failed", "name": "warm", "value": "5"}


def test_restart_only_while_idle(env):
    code, r = run(env, "restart")
    assert code == 0 and r == {"restarted": True, "state": "idle", "why": ""}
    assert calls(env, "systemctl") == ["--user try-restart voxtype.service"]


@pytest.mark.parametrize("state", ["recording", "streaming", "transcribing"])
def test_restart_waits_for_a_take_in_progress(env, state):
    (env["run"] / "voxtype" / "state").write_text(state + "\n")
    code, r = run(env, "restart")
    assert code == 0 and r == {"restarted": False, "state": state}
    assert calls(env, "systemctl") == []


def test_restart_leaves_a_stopped_daemon_alone(env):
    os.remove(env["run"] / "voxtype" / "state")
    assert run(env, "restart")[1] == {"restarted": False, "state": "stopped"}
    (env["run"] / "voxtype" / "state").write_text("stopped")
    assert run(env, "restart")[1] == {"restarted": False, "state": "stopped"}
    assert calls(env, "systemctl") == []


def test_restart_says_when_systemd_refuses(env):
    fake(env["bin"], "systemctl", "exit 5\n")
    code, r = run(env, "restart")
    assert code == 1 and r == {"restarted": False, "state": "idle", "why": "failed"}


def test_unknown_commands_print_the_usage(env):
    out = subprocess.run([str(HELPER), "record"], env=env["env"], capture_output=True, text=True, timeout=10)
    assert out.returncode == 2 and out.stdout == "" and "kuwai-dictation read" in out.stderr


PROVIDERS = [
    {"id": "groq", "label": "Groq", "state": "ready", "in_use": True, "until": 0, "reset": "when secrets.env changes",
     "p50_ms": 320, "left": "~90k tokens left today", "keys": 1},
    {"id": "cloudflare", "label": "Cloudflare", "state": "key refused", "in_use": True, "until": 0, "p50_ms": 0},
    {"id": "local", "label": "Local", "state": "ready", "in_use": True, "until": 0, "p50_ms": 140},
]


def shuush_with_pool(env, rows=PROVIDERS):
    home = env["bin"].parent / "shuush-home"
    (home / "bin").mkdir(parents=True)
    (home / "libexec").mkdir()
    answers(home / "bin", "shuush", {"doctor --json": DOCTOR, "learn stats --json": LEARN, "stats latency --json": LATENCY})
    (env["bin"] / "shuush").symlink_to(home / "bin" / "shuush")
    (home / "libexec" / "shuush_providers.py").write_text(
        "import json, sys\n"
        f"assert sys.argv[1:] == ['status', '--json']\nprint({json.dumps(rows)!r})\n")


def env_file(env):
    return env["cfg"] / "voxtype" / "postprocess.env"


def test_cleanup_settings_read_shuushs_env_with_its_defaults(env):
    shuush(env)
    s = run(env, "read")[1]["shuush"]["settings"]
    assert s == {"local_only": False, "speculative": False, "spoken_send": True}
    env_file(env).write_text('PP_ORDER="local"\nPP_SPECULATIVE=1\nexport PP_SPOKEN_SEND=0\n')
    assert run(env, "read")[1]["shuush"]["settings"] == {"local_only": True, "speculative": True, "spoken_send": False}


def test_local_only_keeps_the_chain_to_come_back_to(env):
    shuush(env)
    env_file(env).write_text('PP_LOCAL_MODEL="qwen3:4b"\nPP_ORDER="groq cloudflare local"\nPP_GATE=1\n')
    env_file(env).chmod(0o600)
    code, r = run(env, "set", "local", "on")
    assert code == 0 and r == {"ok": True, "why": "", "name": "local", "value": "on", "live": True}
    text = env_file(env).read_text()
    assert text == 'PP_LOCAL_MODEL="qwen3:4b"\nPP_ORDER="local"\nPP_GATE=1\nPP_ORDER_PREV="groq cloudflare local"\n'
    assert env_file(env).stat().st_mode & 0o777 == 0o600
    assert run(env, "read")[1]["shuush"]["settings"]["local_only"] is True
    assert run(env, "set", "local", "off")[0] == 0
    assert 'PP_ORDER="groq local"\n' in env_file(env).read_text(), "Cloudflare is gone; the rest comes back in order"
    assert run(env, "read")[1]["shuush"]["order"] == ["groq", "local"]


def test_local_only_off_with_nothing_to_come_back_to_uses_the_default_chain(env):
    shuush(env)
    env_file(env).write_text('PP_ORDER="local"\n')
    assert run(env, "set", "local", "off")[0] == 0
    assert env_file(env).read_text() == 'PP_ORDER="local groq"\n'


@pytest.mark.parametrize("name,value,line", [
    ("speculative", "on", "PP_SPECULATIVE=1\n"), ("speculative", "off", "PP_SPECULATIVE=0\n"),
    ("spoken-send", "off", "PP_SPOKEN_SEND=0\n"), ("spoken-send", "on", "PP_SPOKEN_SEND=1\n"),
])
def test_cleanup_switches_are_written_as_shuush_reads_them(env, name, value, line):
    shuush(env)
    env_file(env).write_text("PP_SPECULATIVE=0\nPP_SPOKEN_SEND=1\n")
    code, r = run(env, "set", name, value)
    assert code == 0 and r["live"] is True
    assert line in env_file(env).read_text()
    assert len(env_file(env).read_text().splitlines()) == 2
    assert calls(env, "voxtype") == []


@pytest.mark.parametrize("name,value", [("local", "maybe"), ("speculative", ""), ("spoken-send", "1; rm -rf ~"), ("PP_ORDER", "on")])
def test_cleanup_switches_refuse_anything_else(env, name, value):
    shuush(env)
    env_file(env).write_text("PP_ORDER=\"groq\"\n")
    code, r = run(env, "set", name, value)
    assert code == 1 and r["ok"] is False
    assert env_file(env).read_text() == "PP_ORDER=\"groq\"\n"


def test_cleanup_switches_need_shuush(env):
    code, r = run(env, "set", "local", "on")
    assert code == 1 and r == {"ok": False, "why": "missing"}
    assert not env_file(env).exists()


def test_health_is_groq_and_local_only_in_a_few_words(env):
    shuush_with_pool(env)
    h = run(env, "read")[1]["shuush"]["health"]
    assert h == [
        {"id": "groq", "state": "ready", "in_use": True, "until": 0, "p50": 320},
        {"id": "local", "state": "not running", "in_use": True, "until": 0, "p50": 140},
    ], "Cloudflare is dropped; Local is checked, not assumed"
    assert "secrets.env" not in json.dumps(h)


def test_local_is_ready_when_its_server_answers(env):
    import http.server
    import threading

    class Tags(http.server.BaseHTTPRequestHandler):
        def do_GET(self):
            self.send_response(200 if self.path == "/api/tags" else 404)
            self.end_headers()
            self.wfile.write(b'{"models": []}')

        def log_message(self, *a):
            pass

    server = http.server.HTTPServer(("127.0.0.1", 0), Tags)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    try:
        shuush_with_pool(env)
        env["env"]["SHUUSH_LOCAL_URL"] = f"http://127.0.0.1:{server.server_port}"
        h = run(env, "read")[1]["shuush"]["health"]
        assert [x["state"] for x in h] == ["ready", "ready"]
    finally:
        server.shutdown()


def test_health_drops_states_it_does_not_know(env):
    shuush_with_pool(env, rows=[{"id": "groq", "state": "<b>on fire</b>", "in_use": True},
                                {"id": "local", "state": "busy", "in_use": False, "until": 1900000000, "p50_ms": -5}])
    env["env"]["SHUUSH_LOCAL_URL"] = "http://example.com"
    assert run(env, "read")[1]["shuush"]["health"] == [
        {"id": "local", "state": "busy", "in_use": False, "until": 1900000000, "p50": 0}]


def test_the_score_and_the_mark_are_shuushs_own(env):
    answers(env["bin"], "shuush", {"wrong score --days 14": {"asked": 3}, "wrong": "", "wrong forget 12": ""})
    assert run(env, "score", "--days", "14") == (0, {"asked": 3})
    assert run(env, "wrong")[0] == run(env, "wrong", "forget", "12")[0] == 0
    assert calls(env, "shuush") == ["wrong score --days 14", "wrong", "wrong forget 12"]
    (env["bin"] / "shuush").unlink()
    assert run(env, "score") == (1, None)
