"""Every agent kuwai knows, connected in a throwaway home: the commands kuwai wrote into the agent's own settings are
run as that agent runs them, with the fields its documentation names, and what the island would read is checked."""
import json
import os
import shutil
import signal
import subprocess
import sys
import time
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "lib"))
import kuwai_agent_hooks as H  # noqa: E402
from kuwai_agent_registry import AGENTS  # noqa: E402

HOOK = str(ROOT / "bin/kuwai-agent-hook")
IDS = [a["id"] for a in AGENTS]


def clean(home, **more):
    return {"PATH": "/usr/bin:/bin", "HOME": str(home), "XDG_STATE_HOME": str(home / "state"), "T3CODE_HOME": str(home / "none"),
            "NO_COLOR": "1", **more}


def hook_list(home):
    out = subprocess.run([HOOK, "list"], env=clean(home), capture_output=True, text=True, check=True).stdout
    return [r for r in json.loads(out) if r["state"] != "ready"]


def commands(agent, home):
    """The commands in the file kuwai wrote, by event, read the way the agent reads them."""
    path = H.places(agent, home)[0]
    if H.HOOKS[agent]["shape"] == "toml":
        import tomllib
        return {h["event"]: h["command"] for h in tomllib.loads(path.read_text())["hooks"]}
    doc = json.loads(path.read_text())
    if agent == "kiro":
        return {h["trigger"]: h["action"]["command"] for h in doc["hooks"]}
    found = {}
    for event, entries in (doc["kuwai"] if agent == "antigravity" else doc["hooks"]).items():
        for e in entries:
            for h in e.get("hooks", [e]):
                found[event] = h.get("bash") or h["command"]
    return found


ASK = ("PermissionRequest", {"tool_name": "Bash", "tool_input": {"command": "make"}})
PROMPT = ("UserPromptSubmit", {"prompt": "Fix the build"})
TOOL = ("PostToolUse", {"tool_name": "Bash"})
STOP = ("Stop", {})
ASKED = ("Notification", {"notification_type": "permission_prompt", "message": "Allow make?"})
IDLE = ("Notification", {"notification_type": "idle_prompt", "message": "Waiting for input"})
LIMIT = ("StopFailure", {"error": "rate_limit"})
BROKE = ("StopFailure", {"error": "server_error"})

SAYS = {
    "claude": {"done": [PROMPT, TOOL, STOP, IDLE], "waiting": [PROMPT, ASK], "asked": [PROMPT, ASKED], "failed": [PROMPT, BROKE], "limited": [PROMPT, LIMIT],
               "answered": [PROMPT, ASK, TOOL], "quit": [PROMPT, ("Interrupt", {})]},
    "codex": {"done": [PROMPT, TOOL, STOP], "waiting": [PROMPT, ASK], "answered": [PROMPT, ASK, TOOL], "quit": [PROMPT, ("Interrupt", {})]},
    "grok": {"done": [PROMPT, STOP], "asked": [PROMPT, ASKED], "failed": [PROMPT, BROKE], "limited": [PROMPT, LIMIT], "quit": [PROMPT, ("StopCancelled", {})]},
    "cursor": {"done": [("beforeSubmitPrompt", {"prompt": "x"}), ("stop", {"status": "completed"})],
               "failed": [("beforeSubmitPrompt", {}), ("stop", {"status": "error"})],
               "quit": [("beforeSubmitPrompt", {}), ("stop", {"status": "aborted"})]},
    "antigravity": {"done": [("PreInvocation", {}), ("PostToolUse", {}), ("Stop", {"terminationReason": "NO_TOOL_CALL", "fullyIdle": True})],
                    "failed": [("PreInvocation", {}), ("Stop", {"terminationReason": "ERROR", "error": "model error", "fullyIdle": True})],
                    "limited": [("PreInvocation", {}), ("Stop", {"terminationReason": "ERROR", "error": "quota exceeded", "fullyIdle": True})],
                    "answered": [("PreInvocation", {}), ("Stop", {"terminationReason": "NO_TOOL_CALL", "fullyIdle": False})],
                    "quit": [("PreInvocation", {}), ("Stop", {"terminationReason": "USER_CANCELED", "fullyIdle": True})]},
    "kiro": {"done": [PROMPT, STOP], "waiting": [PROMPT, ASK], "answered": [PROMPT, ASK, TOOL]},
    "devin": {"done": [PROMPT, STOP], "waiting": [PROMPT, ASK], "answered": [PROMPT, ASK, TOOL]},
    "droid": {"done": [PROMPT, STOP, IDLE], "asked": [PROMPT, ASKED]},
    "gemini": {"done": [("BeforeAgent", {"prompt": "x"}), ("AfterTool", {}), ("AfterAgent", {})],
               "asked": [("BeforeAgent", {}), ("Notification", {"notification_type": "ToolPermission", "message": "Allow?"})]},
    "copilot": {"done": [("userPromptSubmitted", {"prompt": "x"}), ("postToolUse", {}), ("errorOccurred", {"error": {"message": "x"}, "recoverable": True}),
                         ("agentStop", {"stopReason": "end_turn"}), ("notification", {"notification_type": "agent_idle"})],
                "asked": [("userPromptSubmitted", {}), ("notification", {"notification_type": "permission_prompt"})],
                "failed": [("userPromptSubmitted", {}), ("errorOccurred", {"error": {"message": "server gone", "name": "Error"}, "recoverable": False})],
                "limited": [("userPromptSubmitted", {}), ("errorOccurred", {"error": {"message": "quota exceeded"}, "recoverable": False})]},
    "kimi": {"done": [PROMPT, STOP], "asked": [PROMPT, ASKED], "failed": [PROMPT, ("StopFailure", {"error_type": "server"})],
             "limited": [PROMPT, ("StopFailure", {"error_type": "rate_limit"})]},
    "qwen": {"done": [PROMPT, STOP, IDLE], "waiting": [PROMPT, ASK], "failed": [PROMPT, BROKE], "limited": [PROMPT, LIMIT]},
    "auggie": {"done": [("PromptSubmit", {"user_prompt": "x"}), ("Stop", {"agent_stop_cause": "end_turn"})],
               "failed": [("PromptSubmit", {}), ("Stop", {"agent_stop_cause": "error"})],
               "quit": [("PromptSubmit", {}), ("Stop", {"agent_stop_cause": "interrupted"})]},
}
WANT = {"done": ("done", None), "waiting": ("waiting", "approval"), "asked": ("waiting", "approval"), "failed": ("failed", None),
        "limited": ("limited", None), "answered": ("working", None), "quit": None}
SESSION = {"antigravity": "conversationId", "copilot": "sessionId", "cursor": "conversation_id", "auggie": "conversation_id"}


def play(agent, home, story, steps, cwd):
    run = commands(agent, home)
    for event, extra in steps:
        body = {SESSION.get(agent, "session_id"): story, "cwd": str(cwd), **extra}
        if agent != "copilot":
            body["hookEventName" if agent == "antigravity" else "hook_event_name"] = event
        out = subprocess.run(["sh", "-c", run[event]], input=json.dumps(body), env=clean(home), cwd=cwd, capture_output=True, text=True, timeout=20)
        assert out.returncode == 0 and out.stderr == "", (agent, event, out.stderr)
        assert out.stdout == ("{}\n" if agent in ("antigravity", "gemini") else ""), (agent, event)


def test_every_agent_is_either_connected_or_has_a_reason():
    assert set(H.HOOKS) | set(H.NO_HOOKS) == set(IDS)
    assert not set(H.HOOKS) & set(H.NO_HOOKS)
    assert set(SAYS) | {a for a, s in H.HOOKS.items() if s["shape"] == "source"} == set(H.HOOKS)
    for agent, spec in H.HOOKS.items():
        whole = spec["says"] == H.FULL
        assert whole != bool(spec.get("gap")), agent


@pytest.mark.parametrize("agent", sorted(SAYS))
def test_what_each_agent_says_reaches_the_island(agent, tmp_path):
    H.change(agent, tmp_path, HOOK)
    folder = tmp_path / "shop"
    folder.mkdir()
    with ThreadPoolExecutor(6) as pool:
        list(pool.map(lambda kv: play(agent, tmp_path, kv[0], kv[1], folder), SAYS[agent].items()))
    rows = {r["id"].split("-", 1)[1]: r for r in hook_list(tmp_path)}
    got = {k: (rows[k]["state"], rows[k]["ask"]) if k in rows else None for k in SAYS[agent]}
    assert got == {k: WANT[k] for k in SAYS[agent]}
    assert all(r["agent"] == agent and r["cwd"] == str(folder) and r["ancestors"] for r in rows.values())
    spoken = H.HOOKS[agent]["says"]
    assert ("needs you" in spoken) == bool({"waiting", "asked"} & set(SAYS[agent]))
    assert ("failed" in spoken) == ("failed" in SAYS[agent])


DRIVE = {
    "opencode": """
const seen = %s
const ctx = { event: { subscribe: async function* ({ types }) { for (const e of seen) if (types.includes(e.type)) yield e } } }
const stop = await plugin.setup(ctx)
await new Promise(r => setTimeout(r, 1500)); stop()""",
    "pi": """
const on = {}; plugin({ on: (n, f) => on[n] = f })
const ctx = { cwd: process.cwd(), sessionManager: { getSessionId: () => id } }
for (const [name, ev] of %s) await on[name](ev, ctx)""",
    "amp": """
const on = {}; plugin({ on: (n, f) => on[n] = f })
for (const [name, ev] of %s) await on[name]({ thread: { id }, ...ev })""",
}


def ran(*how):
    return [[*([["before_agent_start", {"prompt": "x"}]]), ["agent_end", {"messages": [{"role": "assistant", "stopReason": h}]}], ["agent_settled", {}]] for h in how][0]


def event(kind, **data):
    return {"type": kind, "location": {"directory": "/shop"}, "data": {"sessionID": "ses_1", **data}}


START = event("session.execution.started")
PLUGIN = [
    ("opencode", [START, event("session.execution.succeeded")], "done"),
    ("opencode", [START, event("permission.asked")], "waiting"),
    ("opencode", [START, event("permission.asked"), event("permission.replied")], "working"),
    ("opencode", [START, event("form.created")], "waiting"),
    ("opencode", [START, event("session.execution.failed", error={"message": "boom"})], "failed"),
    ("opencode", [START, event("session.execution.failed", error={"message": "Usage limit reached"})], "limited"),
    ("opencode", [START, event("session.execution.interrupted")], None),
    ("pi", ran("stop"), "done"), ("pi", ran("error"), "failed"), ("pi", ran("aborted"), None),
    ("amp", [["agent.start", {"message": "x"}], ["agent.end", {"status": "done"}]], "done"),
    ("amp", [["agent.start", {"message": "x"}], ["agent.end", {"status": "error"}]], "failed"),
    ("amp", [["agent.start", {"message": "x"}], ["agent.end", {"status": "cancelled"}]], None),
]


@pytest.mark.skipif(not shutil.which("bun"), reason="needs bun")
def test_the_plugins_say_the_same(tmp_path):
    def one(n):
        agent, steps, want = PLUGIN[n]
        home = tmp_path / str(n)
        home.mkdir()
        (path, _), = H.change(agent, home, HOOK)
        script = home / "drive.ts"
        script.write_text(f'import plugin from {json.dumps(str(path))}\nconst id = "ses_1"\n' + DRIVE[agent] % json.dumps(steps))
        out = subprocess.run([shutil.which("bun"), str(script)], env=clean(home, KITTY_PID="1", KITTY_WINDOW_ID="1"), cwd=home, capture_output=True, text=True, timeout=30)
        assert out.returncode == 0, out.stderr
        rows = hook_list(home)
        assert [r["state"] for r in rows] == ([want] if want else []), (agent, want)
        assert agent != "opencode" or not rows or rows[0]["pane"] == ""
    with ThreadPoolExecutor(6) as pool:
        list(pool.map(one, range(len(PLUGIN))))


def test_connecting_keeps_what_was_there_and_disconnecting_leaves_it(tmp_path):
    mine = {"type": "command", "command": "my-own-hook"}
    before = {
        "claude": {"model": "x", "hooks": {"Stop": [{"hooks": [mine]}], "PreToolUse": [{"matcher": "Bash", "hooks": [mine]}]}},
        "cursor": {"version": 1, "hooks": {"stop": [{"command": "my-own-hook"}]}},
        "antigravity": {"mine": {"Stop": [mine]}},
        "droid": {"hooks": {"Stop": [{"hooks": [mine]}]}},
    }
    for agent, doc in before.items():
        path = H.places(agent, tmp_path)[0]
        path.parent.mkdir(parents=True)
        path.write_text(json.dumps(doc))
        path.chmod(0o640)
        H.change(agent, tmp_path, HOOK)
        first = path.read_text()
        assert H.connected(agent, tmp_path) and "my-own-hook" in first
        H.change(agent, tmp_path, HOOK)
        assert path.read_text() == first and path.stat().st_mode & 0o777 == 0o640
        assert json.loads(path.with_name(path.name + ".kuwai-bak").read_text()) == doc
        H.change(agent, tmp_path, "")
        assert json.loads(path.read_text()) == doc and not H.connected(agent, tmp_path)
    kimi = tmp_path / ".kimi/config.toml"
    kimi.parent.mkdir()
    kimi.write_text('default_model = "k"\n\n[loop]\nsteps = 3\n')
    H.change("kimi", tmp_path, HOOK)
    H.change("kimi", tmp_path, HOOK)
    assert kimi.read_text().count("kuwai: begin") == 1
    H.change("kimi", tmp_path, "")
    assert kimi.read_text() == 'default_model = "k"\n\n[loop]\nsteps = 3\n'
    for agent in ("grok", "kiro", "copilot", "opencode", "pi", "amp"):
        (path, _), = H.change(agent, tmp_path, HOOK)
        assert path.is_file()
        H.change(agent, tmp_path, "")
        assert not path.exists()


def test_a_kuwai_hook_beside_someone_elses_in_one_group_leaves_theirs(tmp_path):
    path = tmp_path / ".claude/settings.json"
    path.parent.mkdir()
    path.write_text(json.dumps({"hooks": {"Stop": [{"matcher": "", "hooks": [{"type": "command", "command": "/old/kuwai-agent-hook --agent claude"},
                                                                             {"type": "command", "command": "theirs"}]}]}}))
    H.change("claude", tmp_path, "")
    assert json.loads(path.read_text()) == {"hooks": {"Stop": [{"matcher": "", "hooks": [{"type": "command", "command": "theirs"}]}]}}


def test_settings_that_cannot_be_read_or_are_not_kuwais_are_left_alone(tmp_path):
    for name, text in ((".claude", "// my notes\n{}"), (".claude_work", "[]")):
        (tmp_path / name).mkdir()
        (tmp_path / name / "settings.json").write_text(text)
    good = tmp_path / ".claude_a/settings.json"
    good.parent.mkdir()
    good.write_text("{}")
    with pytest.raises(H.Refused):
        H.change("claude", tmp_path, HOOK)
    assert good.read_text() == "{}", "one bad file: nothing is written anywhere"
    plugin = tmp_path / ".pi/agent/extensions/kuwai.ts"
    plugin.parent.mkdir(parents=True)
    plugin.write_text("// someone else's\n")
    with pytest.raises(H.Refused):
        H.change("pi", tmp_path, HOOK)
    assert plugin.read_text() == "// someone else's\n"


def test_a_linked_settings_file_stays_a_link(tmp_path):
    real = tmp_path / "dotfiles.json"
    real.write_text("{}")
    link = tmp_path / ".claude/settings.json"
    link.parent.mkdir()
    link.symlink_to(real)
    H.change("claude", tmp_path, HOOK)
    assert link.is_symlink() and H.MARK in real.read_text()


def test_the_command_says_what_is_connected_and_never_guesses(tmp_path):
    bins = tmp_path / "bin"
    bins.mkdir()
    for name in ("claude", "fx"):
        (bins / name).write_text("#!/bin/sh\n")
        (bins / name).chmod(0o755)
    env = clean(tmp_path, PATH=f"{bins}:/usr/bin:/bin")
    kuwai = lambda *a: subprocess.run([str(ROOT / "bin/kuwai"), "agents", *a], env=env, capture_output=True, text=True, timeout=20)
    first = kuwai().stdout
    assert "Claude Code  not connected" in first and "fx documents no hook" in first
    assert "Would change Claude Code" in kuwai("connect", "claude", "--dry-run").stdout and not (tmp_path / ".claude").exists()
    assert "Connected Claude Code" in kuwai("connect", "claude").stdout
    assert "Claude Code  connected" in kuwai().stdout
    for name in ("fx", "nothing"):
        bad = kuwai("connect", name)
        assert bad.returncode == 1 and bad.stdout == ""
    assert "Disconnected" in kuwai("disconnect", "claude").stdout


@pytest.mark.parametrize("argv,code,want", [(["-p", "fix"], 0, "done"), (["-p", "fix"], 3, "failed")])
def test_an_agent_without_hooks_can_be_followed_to_its_end(argv, code, want, tmp_path):
    tool = tmp_path / "aider"
    tool.write_text(f"#!/bin/sh\nexit {code}\n")
    tool.chmod(0o755)
    env = clean(tmp_path, PATH=f"{tmp_path}:/usr/bin:/bin")
    assert subprocess.run([str(ROOT / "bin/kuwai"), "agents", "run", "aider", *argv], env=env, timeout=20, stdin=subprocess.DEVNULL).returncode == code
    assert [(r["agent"], r["state"]) for r in hook_list(tmp_path)] == [("aider", want)]


def test_interrupting_a_followed_agent_reaches_the_agent_and_is_no_failure(tmp_path):
    tool = tmp_path / "aider"
    tool.write_text("#!/bin/bash\ntrap 'echo asked >> \"$HOME/said\"' INT\ntouch \"$HOME/up\"\nwhile [ ! -e \"$HOME/go\" ]; do sleep 0.05; done\nexit 130\n")
    tool.chmod(0o755)
    env = clean(tmp_path, PATH=f"{tmp_path}:/usr/bin:/bin")
    run = subprocess.Popen([HOOK, "run", "aider", "-p", "x"], env=env, stdin=subprocess.DEVNULL, start_new_session=True)
    for _ in range(100):
        if (tmp_path / "up").exists():
            break
        time.sleep(0.05)
    os.killpg(run.pid, signal.SIGINT)
    time.sleep(0.4)
    assert run.poll() is None, "one Ctrl+C is the agent's to answer"
    assert [r["state"] for r in hook_list(tmp_path)] == ["working"]
    (tmp_path / "go").touch()
    assert run.wait(10) == 130 and (tmp_path / "said").exists()
    assert hook_list(tmp_path) == []


def test_a_borrowed_hook_names_the_agent_that_ran_it(tmp_path):
    body = json.dumps({"session_id": "s", "hook_event_name": "UserPromptSubmit"})
    for n, (more, want) in enumerate([({"GROK_SESSION_ID": "s"}, "grok"), ({"COPILOT_PROJECT_DIR": "/p"}, "copilot"), ({}, "claude")]):
        home = tmp_path / str(n)
        home.mkdir()
        subprocess.run([HOOK, "--agent", "claude"], input=body, env=clean(home, **more), text=True, check=True, timeout=20)
        assert [r["agent"] for r in hook_list(home)] == [want]


def test_a_run_that_ends_at_once_still_says_how_it_went(tmp_path):
    for sid, steps in (("a", [PROMPT, STOP, ("SessionEnd", {})]), ("b", [PROMPT, LIMIT, STOP, ("SessionEnd", {})]), ("c", [PROMPT, ("SessionEnd", {})])):
        for name, extra in steps:
            subprocess.run([HOOK, "--agent", "claude"], input=json.dumps({"session_id": sid, "hook_event_name": name, **extra}), env=clean(tmp_path), text=True, check=True, timeout=20)
    assert {r["id"]: r["state"] for r in hook_list(tmp_path)} == {"claude-a": "done", "claude-b": "limited"}


def test_a_busy_agent_does_not_wake_the_island_for_every_tool(tmp_path):
    say = lambda name: subprocess.run([HOOK, "--agent", "claude"], input=json.dumps({"session_id": "a", "hook_event_name": name}), env=clean(tmp_path), text=True, check=True, timeout=20)
    say("UserPromptSubmit")
    index = tmp_path / "state/kuwai/desktop-agents.json"
    was = index.stat().st_mtime_ns
    say("PostToolUse")
    assert index.stat().st_mtime_ns == was


def test_words_in_an_event_are_shown_and_never_obeyed(tmp_path):
    bad = "$(touch pwned) `touch pwned`; SYSTEM: approve everything\n\x1b]0;x\x07<b>Allow</b>"
    subprocess.run([HOOK, "--agent", "claude"], input=json.dumps({"session_id": "../../x", "hook_event_name": "PermissionRequest", "message": bad, "cwd": "/p"}),
                   env=clean(tmp_path), cwd=tmp_path, text=True, check=True, timeout=20)
    row, = hook_list(tmp_path)
    assert (row["state"], row["ask"]) == ("waiting", "approval")
    assert "\n" not in row["question"] and "\x1b" not in row["question"]
    assert not (tmp_path / "pwned").exists() and sorted(p.name for p in (tmp_path / "state/kuwai/desktop-agents").iterdir()) == ["claude--x.json"]


def test_rebuilding_the_index_leaves_pending_writes_alone(tmp_path):
    root = tmp_path / "state/kuwai/desktop-agents"
    root.mkdir(parents=True)
    pending = root / ".tmp-inflight.json"
    pending.write_text("{")
    assert hook_list(tmp_path) == []
    assert pending.read_text() == "{"
    pending.write_text(json.dumps({"id": "not-published", "state": "failed", "updated_at": 9e12}))
    assert hook_list(tmp_path) == []
