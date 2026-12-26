"""kuwai-chat: ChatGPT through codex and OpenCode through ACP, against a stand-in for both (no network, no sign-in)."""
import json
import os
import queue
import subprocess
import sys
import threading
import time
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[2]
sys.path[:0] = [str(ROOT / "lib"), str(ROOT / "bin")]
import kuwai_chat_agents as agents  # noqa: E402

FAKE = Path(__file__).with_name("fake_vendor.py")
RUN = """
import os, sys
sys.path[:0] = [sys.argv[1] + "/lib", sys.argv[1] + "/bin"]
import kuwai_chat_agents as a
a.program_of = lambda _id: os.environ.get("FAKE_PROGRAM", sys.executable)
a.jail = lambda program, args, agent, work, private: [program, sys.argv[2], *args]
found = a.shutil.which
a.shutil.which = lambda name: name if name == "bwrap" else found(name)
a.APPROVE_S, a.IDLE_S = float(os.environ.get("FAKE_APPROVE", 120)), float(os.environ.get("FAKE_IDLE", 60))
sys.exit(a.serve(*sys.argv[3:]))
"""
BOTH = pytest.mark.parametrize("agent", ["codex", "opencode"])


class Chat:
    def __init__(self, tmp, agent, mode="chat", **env):
        self.log = tmp / "log"
        self.log.touch()
        self.messages = []
        for d in ("run", "home"):
            (tmp / d).mkdir(exist_ok=True)
        self.tmp = tmp
        self.proc = subprocess.Popen(
            [sys.executable, "-c", RUN, str(ROOT), str(FAKE), agent, "c1", mode], stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True,
            env={**os.environ, "HOME": str(tmp / "home"), "XDG_RUNTIME_DIR": str(tmp / "run"), "KUWAI_SANDBOX_DIR": str(tmp / "sandbox"),
                 "FAKE_LOG": str(self.log), **env})
        self.events = queue.Queue()
        threading.Thread(target=lambda: [self.events.put(json.loads(line)) for line in self.proc.stdout] + [self.events.put(None)], daemon=True).start()

    def send(self, **msg):
        self.proc.stdin.write(json.dumps(msg) + "\n")
        self.proc.stdin.flush()

    def until(self, *kinds):
        out = []
        while True:
            ev = self.events.get(timeout=20)
            out.append(ev)
            if ev is None or ev["type"] in kinds:
                return out

    def say(self, words, model="", **more):
        self.messages.append({"role": "user", "content": words, **more})
        self.send(type="turn.start", model=model, messages=self.messages)

    def turn(self, words, **more):
        self.say(words, **more)
        evs = self.until("turn.completed")
        self.messages.append({"role": "assistant", "content": text(evs)})
        return evs

    def asked(self, method):
        return [m for m in map(json.loads, self.log.read_text().splitlines()) if m.get("method") == method]

    def close(self):
        self.proc.stdin.close()
        self.proc.wait(10)


def text(evs):
    return "".join(e["text"] for e in evs if e["type"] == "item.delta" and e["id"].startswith("m"))


@pytest.fixture
def chat(tmp_path):
    made = []

    def make(agent, mode="chat", **env):
        made.append(Chat(tmp_path, agent, mode, **env))
        return made[-1]

    yield make
    for c in made:
        if c.proc.poll() is None:
            c.proc.kill()
        c.proc.wait(10)


@BOTH
def test_two_turns_share_one_conversation(chat, agent):
    c = chat(agent)
    ready = c.until("agent.ready", "agent.failed")[-1]
    assert ready["type"] == "agent.ready" and ready["agent"] == agent
    evs = c.turn("hello")
    assert "turn.started" in [e["type"] for e in evs] and text(evs) == "Hello"
    assert evs[-1]["status"] == "completed"
    opened = {e["id"] for e in evs if e["type"] == "item.started"}
    assert opened == {e["id"] for e in evs if e["type"] == "item.completed"}
    c.turn("again")
    assert len(c.asked("thread/start" if agent == "codex" else "session/new")) == 1
    c.close()
    assert c.proc.returncode == 0
    assert list((c.tmp / "run").iterdir()) == []


@BOTH
def test_an_older_chat_is_told_again(chat, agent):
    c = chat(agent)
    c.until("agent.ready")
    c.messages = [{"role": "user", "content": "my cat is Mo"}, {"role": "assistant", "content": "Hi Mo"}]
    c.turn("hello")
    if agent == "codex":
        items = c.asked("thread/inject_items")[0]["params"]["items"]
        assert [(i["role"], i["content"][0]["text"]) for i in items] == [("user", "my cat is Mo"), ("assistant", "Hi Mo")]
    else:
        said = c.asked("session/prompt")[0]["params"]["prompt"][0]["text"]
        assert "Me: my cat is Mo" in said and "You: Hi Mo" in said and said.endswith("hello")


def test_models(chat):
    c = chat("codex")
    evs = c.until("agent.ready")
    assert evs[-1]["models"] == [{"id": "gpt-a", "name": "GPT A", "via": "", "free": False, "images": True}]
    limits = next(e for e in evs + c.turn("limit") if e["type"] == "agent.limits")
    assert limits["limits"] == [{"used": 40, "resetsAt": 5000}]
    o = chat("opencode")
    ready = o.until("agent.ready")[-1]
    assert ready["model"] == "opencode/hy4.1-flash-free", "a paid model is never the first choice"
    assert ready["models"][1]["name"] == "Hy4.1 flash" and ready["models"][1]["free"]
    assert o.turn("hi")[0]["model"] == ready["model"]
    o.turn("hi", model="openrouter/big")
    assert [m["params"]["value"] for m in o.asked("session/set_config_option")] == [ready["model"], "openrouter/big"]


@BOTH
@pytest.mark.parametrize("decision", ["accept", "decline"])
def test_a_file_change_waits_for_a_yes(chat, agent, decision):
    c = chat(agent, "agent")
    c.until("agent.ready")
    c.say("write")
    ask = c.until("request.opened")[-1]
    assert ask["kind"] == "write" and "a.txt" in ask["detail"]
    assert c.events.empty()
    c.send(type="request.resolve", id="someone-else", decision="accept")
    c.send(type="request.resolve", id=ask["id"], decision=decision)
    evs = c.until("turn.completed")
    assert evs[0] == {**evs[0], "type": "request.resolved", "id": ask["id"], "decision": decision}
    done = next(e for e in evs if e["type"] == "item.completed" and e["id"] == ask["itemId"])
    assert done["status"] == ("completed" if decision == "accept" else "declined" if agent == "codex" else "failed")


def test_a_command_shows_as_the_person_would_type_it(chat):
    c = chat("codex", "agent")
    c.until("agent.ready")
    c.say("ask")
    ask = c.until("request.opened")[-1]
    assert (ask["kind"], ask["detail"], ask["summary"]) == ("command", "ls /work", "to look")


def test_no_answer_is_a_no(chat):
    c = chat("codex", "agent", FAKE_APPROVE="0.3")
    c.until("agent.ready")
    evs = c.turn("ask")
    assert next(e for e in evs if e["type"] == "request.resolved")["decision"] == "timeout"
    assert any(e.get("status") == "declined" for e in evs)


@BOTH
def test_a_plain_chat_never_offers_a_command_or_a_write(chat, agent):
    c = chat(agent)
    c.until("agent.ready")
    evs = c.turn("ask and write") + c.turn("widen" if agent == "codex" else "write")
    assert not [e for e in evs if e["type"] == "request.opened"]
    assert not [e for e in evs if e["type"] == "item.completed" and e["id"].startswith("t") and e["status"] == "completed"]


def test_opencode_never_gets_a_command_and_a_page_is_asked_for(chat):
    c = chat("opencode", "agent")
    c.until("agent.ready")
    assert not [e for e in c.turn("ask") if e["type"] == "request.opened"]
    c.say("page")
    ask = c.until("request.opened")[-1]
    assert (ask["kind"], ask["detail"]) == ("page", "https://example.org/a")
    c.send(type="request.resolve", id=ask["id"], decision="accept")
    c.until("turn.completed")
    picked = [m["result"]["outcome"]["optionId"] for m in map(json.loads, c.log.read_text().splitlines()) if "result" in m]
    assert picked == ["no", "once"], "never the choice that lasts"


@BOTH
def test_stop_shows_at_once_and_the_next_turn_starts_clean(chat, agent):
    c = chat(agent)
    c.until("agent.ready")
    c.say("slow")
    c.until("item.delta")
    began = time.monotonic()
    c.send(type="turn.stop")
    assert c.until("turn.completed")[-1]["status"] == "interrupted"
    assert time.monotonic() - began < 2
    assert text(c.turn("hello")) == "Hello"


@BOTH
def test_a_steer_reaches_the_answer(chat, agent):
    c = chat(agent)
    c.until("agent.ready")
    c.say("slow")
    c.until("item.delta")
    c.send(type="turn.steer", id="s1", text="make it short")
    evs = c.until("turn.completed")
    assert {"type": "turn.steered", "id": "s1", "text": "make it short"}.items() <= next(e for e in evs if e["type"] == "turn.steered").items()
    assert evs[-1]["status"] == "completed" and evs[-1]["unapplied"] == []


@BOTH
@pytest.mark.parametrize("words", ["limit", "offline", "signed-out", "die"])
def test_a_failure_says_which_kind(chat, agent, words):
    c = chat(agent)
    c.until("agent.ready")
    end = c.turn(words)[-1]
    assert (end["status"], end["reason"]) == ("failed", "stopped" if words == "die" else words)
    if words == "limit" and agent == "codex":
        assert end["resetsAt"] == 1798323200000 and "usage limit" in end["error"]


def test_a_picture_that_is_none_is_said(chat, tmp_path):
    (tmp_path / "a.png").write_text("not a picture")
    c = chat("codex")
    c.until("agent.ready")
    assert c.turn("look", image=str(tmp_path / "a.png"))[-1]["reason"] == "picture"


@pytest.mark.parametrize("env,reason", [({"FAKE_STATE": "signed-out"}, "signed-out"), ({"FAKE_STATE": "old"}, "old"), ({"FAKE_PROGRAM": ""}, "old")])
def test_an_agent_that_cannot_start_says_why(chat, env, reason):
    c = chat("codex", **env)
    last = c.until("agent.ready", "agent.failed")[-1]
    assert (last["type"], last.get("reason")) == ("agent.failed", reason)
    c.proc.wait(10)


@BOTH
def test_a_quiet_chat_lets_the_agent_go(chat, agent):
    c = chat(agent, FAKE_IDLE="0.5")
    assert c.until("nothing")[-1] is None
    assert c.proc.wait(10) == 0
    if agent == "opencode":
        assert c.asked("session/delete")


def test_the_jail_shows_only_what_the_agent_needs(tmp_path, monkeypatch):
    home = tmp_path / "home"
    (home / ".codex/skills").mkdir(parents=True)
    for name in ("config.toml", "AGENTS.md", "auth.json"):
        (home / ".codex" / name).write_text("x")
    (home / "tools/bin").mkdir(parents=True)
    monkeypatch.setattr(agents, "HOME", home)
    monkeypatch.setenv("OPENAI_API_KEY", "secret")
    monkeypatch.setenv("GITHUB_TOKEN", "secret")
    monkeypatch.delenv("CODEX_HOME", raising=False)
    work = tmp_path / "work"
    cmd = agents.jail(str(home / "tools/bin/codex"), ["app-server"], agents.Codex(None, "chat"), work, tmp_path)
    assert {"--unshare-all", "--die-with-parent", "--new-session", "--clearenv"} <= set(cmd)
    assert "secret" not in " ".join(cmd)
    shown = [cmd[i + 1] for i, a in enumerate(cmd) if a in ("--bind", "--bind-try")]
    assert shown == [str(home / ".codex"), str(work)]
    masked = {cmd[i + 2]: cmd[i + 1] for i, a in enumerate(cmd) if a == "--ro-bind"}
    assert all(str(tmp_path / "no") in masked[str(home / ".codex" / n)] for n in ("config.toml", "AGENTS.md", "skills"))
    assert masked["/run/agent"] == str(home / "tools/bin") and cmd[-2:] == ["/run/agent/codex", "app-server"]


@pytest.mark.parametrize("mode", ["chat", "agent"])
def test_what_each_agent_may_do(mode, monkeypatch, tmp_path):
    monkeypatch.setattr(agents, "HOME", tmp_path)
    flags = agents.Codex(None, mode).flags()
    assert ("shell_tool" in flags) == (mode == "chat")
    assert 'approvals_reviewer="user"' in flags and "permissions.kuwai.network.enabled=false" in flags
    rules = [(p["action"], p["effect"]) for p in json.loads(next(iter(agents.OpenCode(None, mode).given().values())))["permissions"]]
    assert rules[0] == ("*", "deny") and "shell" not in dict(rules)
    assert dict(rules).get("edit") == (None if mode == "chat" else "ask")


def test_the_real_program_is_found_behind_its_npm_wrapper(tmp_path, monkeypatch):
    scope = tmp_path / "lib/node_modules/@openai"
    real = scope / "codex-linux-x64/vendor/x/bin/codex"
    real.parent.mkdir(parents=True)
    wrapper = scope / "codex/bin/codex.js"
    wrapper.parent.mkdir(parents=True)
    wrapper.write_text("#!/usr/bin/env node")
    monkeypatch.setattr(agents, "command_path", lambda *_: str(wrapper))
    assert agents.program_of("codex") == ""
    real.write_bytes(b"\x7fELF")
    assert agents.program_of("codex") == str(real)
    monkeypatch.setattr(agents, "command_path", lambda *_: "")
    assert agents.program_of("codex") is None


def test_list_never_starts_opencode(monkeypatch):
    monkeypatch.setattr(agents, "program_of", lambda i: {"codex": "/bin/codex", "opencode": "/bin/opencode"}[i])
    ran = []
    monkeypatch.setattr(agents.subprocess, "run", lambda cmd, **_: ran.append(cmd) or subprocess.CompletedProcess(cmd, 1))
    assert agents.survey() == [{"id": "codex", "state": "signed-out"}, {"id": "opencode", "state": "ready"}]
    assert ran == [["/bin/codex", "login", "status"]]


@BOTH
def test_a_model_that_is_not_offered_ends_the_run_so_the_next_one_asks_for_a_fresh_list(chat, agent):
    c = chat(agent)
    evs = c.turn("hello", model="vendor/long-gone")
    assert (evs[-1]["status"], evs[-1]["reason"]) == ("failed", "gone")
    assert c.proc.wait(10) == 1
