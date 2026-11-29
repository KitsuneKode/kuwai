"""bin/kuwai-agents: the agents shuush's voice commands reach (shuush docs/VOICE-FIRST.md, phase 3).

A private kittymux state (agents.json, an asks/ hook file), a fake kuwai-t3 and kuwai-t3-answer,
a fake kittymux and kitten that only write down what they were asked: every answer is checked
against the request's own id before it is given, and nothing is answered on a mismatch.
"""
import hashlib
import json
import os
import stat
import subprocess
import time
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[1]
BIN = ROOT / "bin" / "kuwai-agents"

RECORD = """#!/bin/sh
printf '%s\\n' "$(basename "$0") $*" >> "$FAKE_LOG"
if [ "$(basename "$0")" = kitten ]; then cat > "$FAKE_LOG.stdin.$$"; fi
case "$(basename "$0") $1" in
  "kuwai-t3 "*) cat "$FAKE_T3" ;;
  "kuwai-t3-answer "*) cat "$FAKE_T3_ANSWER" ;;
  "kittymux answer") exit "${FAKE_MUX_ANSWER:-0}" ;;
esac
exit 0
"""


def tool(d, name):
    p = d / name
    p.write_text(RECORD)
    p.chmod(p.stat().st_mode | stat.S_IXUSR)
    return p


@pytest.fixture
def world(tmp_path):
    state = tmp_path / "state"
    mux = state / "kittymux"
    (mux / "asks").mkdir(parents=True)
    bins = tmp_path / "bin"
    bins.mkdir()
    for n in ("kuwai-t3", "kuwai-t3-answer", "kittymux", "kitten", "kuwai-agent-hook", "qs", "hyprctl"):
        tool(bins, n)
    now = time.time()
    rows = [
        {"key": "w100.1", "kitty_pid": 100, "window_id": 1, "agent": "claude", "state": "waiting", "since": now - 60,
         "title": "Fix the island", "project": "kuwai", "question": None, "action": {"op": "jump", "pid": 100, "w": "1"},
         "published_at": now},
        {"key": "w100.2", "kitty_pid": 100, "window_id": 2, "agent": "codex", "state": "waiting", "since": now - 30,
         "title": "Grammar", "project": "shuush", "question": "Allow running cargo test?",
         "action": {"op": "jump", "pid": 100, "w": "2"}, "published_at": now},
        {"key": "w100.3", "kitty_pid": 100, "window_id": 3, "agent": "kiro", "state": "working", "since": now - 10,
         "title": "Docs", "project": "rice", "question": None, "action": {"op": "jump", "pid": 100, "w": "3"},
         "published_at": now},
        {"key": "w200.9", "kitty_pid": 200, "window_id": 9, "agent": "claude", "state": "working", "since": now - 5,
         "title": "Stale", "project": "gone", "question": None, "published_at": now - 120},
    ]
    (mux / "agents.json").write_text(json.dumps({"version": 1, "agents": rows}))
    (mux / "asks" / "w100.1.json").write_text(json.dumps(
        {"version": 2, "id": "0123456789abcdef", "key": "w100.1", "agent": "claude", "tool": "Bash",
         "what": "Run: npm test", "at": int(now), "until": int(now) + 45}))
    t3 = tmp_path / "t3.json"
    t3.write_text(json.dumps({"alive": True, "items": [
        {"status": "waiting", "ask": "approval", "request": {"id": "req-1", "kind": "command", "prompt": "pnpm build"},
         "provider": "claudeAgent", "title": "Hooks review", "thread": "thr-1", "at": "2099-01-01T00:00:00Z", "project": "kittymux"},
        {"status": "running", "provider": "codex", "title": "Port it", "thread": "thr-2", "at": "2099-01-01T00:00:00Z", "project": "rice"},
    ]}))
    answer = tmp_path / "t3-answer.json"
    answer.write_text(json.dumps({"ok": True}))
    log = tmp_path / "calls.log"
    env = {"PATH": f"{bins}:/usr/bin:/bin", "HOME": str(tmp_path), "XDG_STATE_HOME": str(state),
           "XDG_RUNTIME_DIR": str(tmp_path / "run"), "KUWAI_T3_BIN": str(bins / "kuwai-t3"),
           "KUWAI_T3_ANSWER_BIN": str(bins / "kuwai-t3-answer"), "KUWAI_AGENT_HOOK_BIN": str(bins / "kuwai-agent-hook"),
           "FAKE_LOG": str(log), "FAKE_T3": str(t3), "FAKE_T3_ANSWER": str(answer)}

    class W:
        asks = mux / "asks"

        def run(self, *args, stdin=None, **extra):
            p = subprocess.run([str(BIN), *args], input=stdin, capture_output=True, text=True, timeout=20,
                               env={**env, **extra})
            return p.returncode, json.loads(p.stdout.strip().splitlines()[-1])

        def calls(self):
            return [l for l in log.read_text().splitlines() if not l.startswith(("kuwai-t3 ", "kuwai-agent-hook "))] \
                if log.exists() else []

        def stdin(self):
            return [p.read_text() for p in sorted(tmp_path.glob("calls.log.stdin.*"))]

        def t3_answer(self, doc):
            answer.write_text(json.dumps(doc))

    return W()


def test_the_list_numbers_agents_as_the_panel_does_with_each_ask(world):
    code, doc = world.run("list")
    assert code == 0
    agents = doc["agents"]
    assert [(a["n"], a["src"], a["key"]) for a in agents] == [
        (1, "kitty", "w100.1"), (2, "kitty", "w100.2"), (3, "t3", "thr-1"), (4, "kitty", "w100.3"), (5, "t3", "thr-2")]
    hook, screen, t3 = agents[0]["ask"], agents[1]["ask"], agents[2]["ask"]
    assert hook == {"id": "0123456789abcdef", "via": "hook", "kind": "approval", "tool": "Bash", "what": "Run: npm test",
                    "readable": True, "can": ["allow", "deny"]}
    assert screen["via"] == "screen" and screen["what"] == "Allow running cargo test?" and screen["can"] == ["allow", "deny"]
    assert screen["id"] == hashlib.sha256(b"screen\0w100.2\0Allow running cargo test?").hexdigest()[:16]
    assert t3 == {"id": "req-1", "via": "t3", "kind": "approval", "tool": "Run", "what": "pnpm build", "readable": True,
                  "can": ["allow", "deny", "always"]}
    assert (agents[0]["name"], agents[0]["project"], agents[0]["pid"], agents[0]["w"]) == ("Claude", "kuwai", 100, "1")
    assert agents[2]["name"] == "Claude" and agents[2]["project"] == "kittymux"
    assert not any(a["key"] == "w200.9" for a in agents)


def test_a_hook_ask_is_answered_by_its_own_id_and_only_that(world):
    code, doc = world.run("answer", "kitty", "w100.1", "0123456789abcdef", "allow")
    assert (code, doc) == (0, {"ok": True, "via": "hook"})
    f = world.asks / "w100.1.answer"
    assert f.read_text() == "allow 0123456789abcdef" and oct(f.stat().st_mode & 0o777) == "0o600"
    f.unlink()
    code, doc = world.run("answer", "kitty", "w100.1", "fedcba9876543210", "allow")
    assert (code, doc) == (3, {"ok": False, "why": "changed"}) and not f.exists()


def test_a_screen_prompt_is_answered_only_while_that_prompt_is_on_screen(world):
    sid = hashlib.sha256(b"screen\0w100.2\0Allow running cargo test?").hexdigest()[:16]
    code, doc = world.run("answer", "kitty", "w100.2", sid, "deny")
    assert code == 0 and world.calls() == ["kittymux answer w100.2 deny --expect Allow running cargo test?"]
    code, doc = world.run("answer", "kitty", "w100.2", "0" * 16, "allow")
    assert doc["why"] == "changed" and len(world.calls()) == 1
    code, doc = world.run("answer", "kitty", "w100.2", sid, "allow", FAKE_MUX_ANSWER="3")
    assert (code, doc["why"]) == (3, "changed")


def test_a_t3_approval_goes_through_kuwai_t3_answer(world):
    code, doc = world.run("answer", "t3", "thr-1", "req-1", "always")
    assert code == 0 and world.calls() == ["kuwai-t3-answer thr-1 req-1 acceptForSession"]
    world.t3_answer({"ok": False, "why": "gone"})
    code, doc = world.run("answer", "t3", "thr-1", "req-1", "allow")
    assert (code, doc["why"]) == (3, "gone")
    code, doc = world.run("answer", "t3", "thr-1", "req-0", "allow")
    assert doc["why"] == "changed" and len(world.calls()) == 2


def test_what_an_agent_does_not_offer_or_does_not_ask_is_refused(world):
    assert world.run("answer", "kitty", "w100.1", "0123456789abcdef", "always")[1]["why"] == "unsupported"
    assert world.run("answer", "kitty", "w100.3", "0123456789abcdef", "allow")[1]["why"] == "gone"
    assert world.run("answer", "kitty", "w999.1", "0123456789abcdef", "allow")[1]["why"] == "gone"
    assert world.run("answer", "kitty", "w100.1;rm", "0123456789abcdef", "allow") == (2, {"ok": False, "why": "usage"})
    assert world.run("answer", "kitty", "w100.1", "0123456789abcdef", "yes")[0] == 2
    assert world.calls() == [] and not (world.asks / "w100.1.answer").exists()


def test_tell_types_into_that_pane_by_its_window_and_sends(world):
    code, doc = world.run("tell", "kitty", "w100.3", stdin="run the tests again\x1b[A")
    assert (code, doc) == (0, {"ok": True, "via": "kitty"})
    calls = world.calls()
    assert calls[0].startswith("kitten @ --to unix:") and calls[0].endswith("/run/mykitty-100 send-text --stdin --bracketed-paste=enable --match id:3")
    assert calls[1].endswith("send-key enter --match id:3")
    assert "run the tests again [A" in world.stdin()


def test_tell_refuses_an_agent_that_is_asking_and_what_is_not_a_pane(world):
    assert world.run("tell", "kitty", "w100.1", stdin="yes")[1]["why"] == "asking"
    assert world.run("tell", "t3", "thr-2", stdin="go on")[1]["why"] == "unsupported"
    assert world.run("tell", "kitty", "w100.3", stdin="   ")[1]["why"] == "usage"
    assert world.calls() == []


def test_stop_and_go(world):
    assert world.run("stop", "kitty", "w100.3")[0] == 0
    assert world.calls()[-1].endswith("send-key escape --match id:3")
    assert world.run("go", "kitty", "w100.2")[0] == 0
    assert world.calls()[-1] == 'kittymux act {"op":"jump","pid":100,"w":"2"}'
    assert world.run("stop", "t3", "thr-2")[1]["why"] == "unsupported"
