"""A yes or no from the island, end to end: a pretend agent runs the command kuwai wrote into its settings, with the
input its maker documents, and must get the documented answer. Everything unexpected must print nothing at all."""
import json
import os
import queue
import shutil
import signal
import socket
import stat
import subprocess
import sys
import threading
import time
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "lib"))
import kuwai_agent_ask as A  # noqa: E402
import kuwai_agent_hooks as H  # noqa: E402
import kuwai_agent_request as R  # noqa: E402

HOOK = str(ROOT / "bin/kuwai-agent-hook")
HELPER = str(ROOT / "bin/kuwai-agent-ask")
CAN = ("claude", "codex", "qwen", "kiro", "devin")
NAMES = {"kiro": "kiro-cli"}
MAKE = {
    "claude": {"tool_name": "Bash", "tool_input": {"command": "make test", "description": "Run the tests"}, "permission_mode": "default",
               "permission_suggestions": [{"type": "addRules", "behavior": "allow"}]},
    "codex": {"tool_name": "Bash", "tool_input": {"command": "make test", "description": "needs the network"}, "turn_id": "t", "model": "x"},
    "qwen": {"tool_name": "run_shell_command", "tool_input": {"command": "make test", "is_background": False}, "permission_mode": "default"},
    "kiro": {"tool_name": "execute_bash", "tool_input": {"command": "make test"}, "permission": {"capability": "shell", "resource": "make test", "command": "make test"}},
    "devin": {"tool_name": "exec", "tool_input": {"command": "make test"}},
}
YES = {a: {"hookSpecificOutput": {"hookEventName": "PermissionRequest", "decision": {"behavior": "allow"}}} for a in ("claude", "codex", "qwen")}
YES |= {"kiro": {"hookSpecificOutput": {"decision": {"behavior": "allow"}}}, "devin": {"decision": "approve"}}


@pytest.fixture
def home(tmp_path):
    (tmp_path / "run").mkdir(mode=0o700)
    return tmp_path


def clean(home, **more):
    return {"PATH": "/usr/bin:/bin", "HOME": str(home), "XDG_STATE_HOME": str(home / "state"), "XDG_RUNTIME_DIR": str(home / "run"),
            "T3CODE_HOME": str(home / "none"), **more}


class Island:
    """The shell's end of the helper: what it is shown, and what it says back."""

    def __init__(self, home, wait=None):
        run = [HELPER, "serve"] if wait is None else [sys.executable, "-c", f"import sys; sys.path.insert(0, {str(ROOT / 'lib')!r}); import kuwai_agent_ask as A; "
                                                                           f"sys.exit(A.serve(wait={wait}))"]
        self.proc = subprocess.Popen(run, env=clean(home), stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True)
        self.lines, self.asks, self.done, self.seen = queue.Queue(), [], [], set()
        threading.Thread(target=lambda: [self.lines.put(json.loads(x)) for x in self.proc.stdout], daemon=True).start()
        self.until(lambda: self.heard)

    heard = False

    def until(self, wanted, timeout=8):
        end = time.monotonic() + timeout
        while not wanted():
            left = end - time.monotonic()
            assert left > 0, (self.asks, self.done)
            try:
                doc = self.lines.get(timeout=left)
            except queue.Empty:
                continue
            self.heard = True
            if doc["event"] == "asks":
                self.asks = doc["asks"]
            else:
                self.done.append(doc)

    def say(self, **doc):
        self.proc.stdin.write(json.dumps(doc) + "\n")
        self.proc.stdin.flush()

    def shown(self, count=1):
        self.until(lambda: len(self.asks) == count and self.asks[-1]["id"] not in self.seen)
        self.seen.add(self.asks[-1]["id"])
        for a in self.asks:
            self.say(do="hold", id=a["id"])
        return self.asks[-1]

    def answer(self, ask, choice="allow", **other):
        self.say(**{"do": "answer", "id": ask["id"], "choice": choice, "what": ask["what"], **other})

    def close(self):
        if self.proc.poll() is None:
            self.proc.stdin.close()
            self.proc.wait(5)


@pytest.fixture
def island(home):
    it = Island(home)
    yield it
    it.close()


def pretend(home, agent):
    """A program with the agent's name that runs its hook the way the agent does, through a shell."""
    exe = home / "bin" / NAMES.get(agent, agent)
    exe.parent.mkdir(exist_ok=True)
    if not exe.exists():
        exe.write_text('#!/bin/sh\nsh -c "$1"\nexit $?\n')
        exe.chmod(0o755)
    return str(exe)


def written(agent, home):
    """The PermissionRequest command and time limit in the settings kuwai wrote."""
    doc = json.loads(H.places(agent, home)[0].read_text())
    if agent == "kiro":
        one = next(h for h in doc["hooks"] if h["trigger"] == "PermissionRequest")
        return one["action"]["command"], one.get("timeout")
    one = doc["hooks"]["PermissionRequest"][0]["hooks"][0]
    return one["command"], one.get("timeout")


def asking(home, agent, payload=None, session="s1", env=None, **popen):
    if not H.places(agent, home)[0].exists():
        H.change(agent, home, HOOK, answer=True)
    body = {"session_id": session, "cwd": str(home), "hook_event_name": "PermissionRequest", **(payload or MAKE[agent])}
    run = subprocess.Popen([pretend(home, agent), written(agent, home)[0]], env=clean(home, **(env or {})), cwd=home,
                           stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True, **popen)
    try:
        run.stdin.write(json.dumps(body))
        run.stdin.close()
    except BrokenPipeError:
        pass
    run.stdin = None
    return run


def ended(run, timeout=10):
    out, err = run.communicate(timeout=timeout)
    assert err == ""
    return run.returncode, out


NOTHING = (0, "")


@pytest.mark.parametrize("agent", CAN)
def test_yes_and_no_reach_the_agent_in_its_own_documented_words(agent, home, island):
    run = asking(home, agent)
    ask = island.shown()
    assert (ask["agent"], ask["kind"], ask["what"], ask["hold"], ask["cut"], ask["sid"]) == (agent, "command", "make test", False, False, f"{agent}-s1")
    assert run.pid in ask["ancestors"] and 40 < ask["until"] - ask["since"] <= 45
    island.answer(ask)
    code, out = ended(run)
    assert code == 0 and json.loads(out) == YES[agent]
    island.until(lambda: island.done)
    assert island.done[-1] | {"id": ""} == {"event": "done", "id": "", "ok": True, "choice": "allow", "why": ""}
    row, = json.loads((home / "state/kuwai/desktop-agents.json").read_text())["agents"]
    assert row["state"] == "working"
    run = asking(home, agent)
    island.until(lambda: island.asks)
    island.answer(island.shown(), "deny")
    code, out = ended(run)
    said = json.loads(out)
    assert code == 0 and "allow" not in out and "approve" not in out
    assert said.get("decision") == "block" if agent == "devin" else said["hookSpecificOutput"]["decision"]["behavior"] == "deny"


@pytest.mark.parametrize("agent", CAN)
def test_the_agents_own_limit_is_longer_than_the_wait(agent, home):
    H.change(agent, home, HOOK, answer=True)
    command, timeout = written(agent, home)
    assert "--ask answer" in command and timeout == 60 > A.WAIT_S + 10
    H.change(agent, home, HOOK, answer=False)
    command, timeout = written(agent, home)
    assert "answer" not in command and timeout is None


def test_without_kuwai_the_hook_returns_at_once(home):
    start = time.monotonic()
    assert ended(asking(home, "claude")) == NOTHING
    assert time.monotonic() - start < 3


def test_a_shell_that_passes_or_says_nothing_leaves_it_to_the_agent(home, island):
    run = asking(home, "claude")
    island.until(lambda: island.asks)
    island.say(do="pass", id=island.asks[0]["id"])
    assert ended(run) == NOTHING
    start = time.monotonic()
    run = asking(home, "claude", session="s2")
    assert ended(run) == NOTHING, "no word from the shell"
    assert time.monotonic() - start < 5
    run = asking(home, "claude", session="s3")
    ask = island.shown()
    island.say(do="pass", id=ask["id"])
    assert ended(run) == NOTHING, "you went to the terminal while it waited"


def test_an_answer_needs_the_right_number_the_exact_words_and_a_held_question(home, island):
    run = asking(home, "claude")
    ask = island.shown()
    island.answer(ask, id="0" * 32)
    island.until(lambda: island.done)
    assert island.done[-1]["why"] == "gone" and run.poll() is None
    island.answer(ask, what="make tests")
    assert ended(run) == NOTHING
    run = asking(home, "claude", session="s2")
    island.until(lambda: island.asks and island.asks[0]["sid"] == "claude-s2")
    island.answer(island.asks[0])
    assert ended(run) == NOTHING, "answered before it was shown"
    for choice in ("always", "", None, True, "ALLOW"):
        run = asking(home, "claude", session="s3")
        island.answer(island.shown(), choice)
        assert ended(run) == NOTHING, choice


def test_an_answer_counts_once(home, island):
    run = asking(home, "claude")
    ask = island.shown()
    island.answer(ask, "deny")
    island.answer(ask, "allow")
    assert json.loads(ended(run)[1])["hookSpecificOutput"]["decision"]["behavior"] == "deny"
    again = asking(home, "claude", session="s2")
    island.until(lambda: island.asks and island.asks[0]["sid"] == "claude-s2")
    island.answer(ask)
    island.until(lambda: island.done[-1]["why"] == "gone")
    assert again.poll() is None
    island.say(do="pass", id=island.asks[0]["id"])
    assert ended(again) == NOTHING


def test_a_killed_hook_takes_its_question_with_it(home, island):
    run = asking(home, "claude", start_new_session=True)
    ask = island.shown()
    os.killpg(run.pid, signal.SIGKILL)
    run.wait(5)
    island.until(lambda: not island.asks)
    island.answer(ask)
    island.until(lambda: len(island.done) > 1)
    assert not any(d["ok"] for d in island.done)


def test_an_agent_that_ends_takes_its_question_with_it(home, island):
    run = asking(home, "claude", start_new_session=True)
    ask = island.shown()
    os.kill(run.pid, signal.SIGKILL)
    island.until(lambda: not island.asks)
    assert run.stdout.read() == "" and ask["id"]
    run.wait(5)
    run.stdout.close()
    run.stderr.close()


@pytest.mark.parametrize("how", ["stop", "kill", "close"])
def test_a_shell_that_restarts_ends_every_wait_with_no_decision(how, home):
    island = Island(home)
    runs = [asking(home, "claude", session=s) for s in ("s1", "s2")]
    island.shown(2)
    if how == "close":
        island.proc.stdin.close()
    else:
        island.proc.send_signal(signal.SIGTERM if how == "stop" else signal.SIGKILL)
    assert [ended(r) for r in runs] == [NOTHING, NOTHING]
    island.proc.wait(5)
    again = Island(home)
    assert again.asks == []
    run = asking(home, "claude", session="s3")
    again.answer(again.shown())
    assert json.loads(ended(run)[1]) == YES["claude"]
    again.close()
    assert not (home / "run/kuwai/agent-ask.sock").exists()


def test_hold_and_answer_in_one_breath_both_arrive(home):
    held = lambda d: A.line({"id": d["id"], "choice": "allow", "seal": A.seal(d)})
    fake_helper(home, held, together=True)
    assert json.loads(ended(asking(home, "claude"))[1]) == YES["claude"]


def test_two_questions_at_once_keep_their_own_answers(home, island):
    one = asking(home, "claude", session="s1")
    island.shown()
    two = asking(home, "codex", session="s2")
    island.shown(2)
    a, b = island.asks
    assert a["id"] != b["id"] and (a["agent"], b["agent"]) == ("claude", "codex")
    island.answer(b, "deny")
    assert "deny" in ended(two)[1] and one.poll() is None
    island.answer(a)
    assert json.loads(ended(one)[1]) == YES["claude"]


def test_the_same_question_twice_is_one_card(home, island):
    one = asking(home, "claude")
    ask = island.shown()
    assert ended(asking(home, "claude")) == NOTHING
    assert [a["id"] for a in island.asks] == [ask["id"]]
    island.answer(ask)
    assert json.loads(ended(one)[1]) == YES["claude"]


def test_an_answer_after_the_time_is_up_does_nothing(home):
    island = Island(home, wait=0.6)
    run = asking(home, "claude")
    ask = island.shown()
    assert ended(run) == NOTHING
    island.until(lambda: not island.asks)
    assert island.done[-1]["why"] == "late"
    island.answer(ask)
    island.until(lambda: island.done[-1]["why"] == "gone")
    island.close()


def test_the_hook_itself_stops_at_its_own_time(home, monkeypatch):
    monkeypatch.setenv("XDG_RUNTIME_DIR", str(home / "run"))
    island = Island(home)
    said, got = [], []
    doc = {**R.request("claude", {**MAKE["claude"], "cwd": "/"}), "sid": "s", "agent": "claude", "cwd": "/", "project": "", "title": "", "pane": "", "waits": True}
    t = threading.Thread(target=lambda: got.append(A.ask(doc, said.append, wait=0.5)))
    t.start()
    ask = island.shown()
    t.join(5)
    island.answer(ask)
    assert got == [False] and said == []
    island.close()


def fake_helper(home, reply, together=False):
    """Something else that speaks as the helper, to see what the hook believes."""
    path = home / "run/kuwai/agent-ask.sock"
    path.parent.mkdir(mode=0o700, exist_ok=True)
    srv = socket.socket(socket.AF_UNIX)
    srv.bind(str(path))
    os.chmod(path, 0o600)
    srv.listen(1)

    def run():
        conn, _ = srv.accept()
        doc = json.loads(conn.makefile().readline())
        held = A.line({"held": doc["id"]})
        for part in [held + reply(doc)] if together else [held, reply(doc)]:
            conn.sendall(part)
        time.sleep(0.5)
        conn.close()
        srv.close()
    threading.Thread(target=run, daemon=True).start()


@pytest.mark.parametrize("reply", [
    lambda d: A.line({"id": "f" * 32, "choice": "allow", "seal": A.seal(d)}),
    lambda d: A.line({"id": d["id"], "choice": "allow"}),
    lambda d: A.line({"id": d["id"], "choice": "allow", "seal": A.seal({**d, "what": "rm -rf ~"})}),
    lambda d: A.line({"id": d["id"], "choice": "allow", "seal": "é" * 64}),
    lambda d: b"allow\n",
    lambda d: b"[]\n",
    lambda d: b"x" * (A.LINE_MAX * 2),
    lambda d: b"",
])
def test_the_hook_only_believes_an_answer_to_its_own_question(reply, home):
    fake_helper(home, reply)
    assert ended(asking(home, "claude")) == NOTHING


def test_a_link_or_an_open_door_in_the_way_is_never_used(home):
    real = home / "elsewhere"
    real.mkdir(mode=0o700)
    (home / "run/kuwai").symlink_to(real)
    refused = subprocess.run([HELPER, "serve"], env=clean(home), stdin=subprocess.DEVNULL, capture_output=True, text=True, timeout=10)
    assert refused.returncode != 0 and list(real.iterdir()) == []
    assert ended(asking(home, "claude")) == NOTHING
    (home / "run/kuwai").unlink()
    (home / "run/kuwai").mkdir(mode=0o700)
    target = home / "precious"
    target.write_text("keep")
    (home / "run/kuwai/agent-ask.sock").symlink_to(target)
    refused = subprocess.run([HELPER, "serve"], env=clean(home), stdin=subprocess.DEVNULL, capture_output=True, text=True, timeout=10)
    assert refused.returncode != 0 and target.read_text() == "keep"
    (home / "run/kuwai/agent-ask.sock").unlink()
    island = Island(home)
    path = home / "run/kuwai/agent-ask.sock"
    assert stat.S_IMODE(path.lstat().st_mode) == 0o600 and stat.S_IMODE(path.parent.stat().st_mode) == 0o700
    for thing, mode in ((path, 0o666), (path.parent, 0o755)):
        was = stat.S_IMODE(thing.stat().st_mode)
        thing.chmod(mode)
        assert ended(asking(home, "claude", session=str(mode))) == NOTHING
        thing.chmod(was)
    assert island.asks == [] and subprocess.run([HELPER, "serve"], env=clean(home), stdin=subprocess.DEVNULL, timeout=10).returncode == 3, "one shell answers"
    island.close()


def test_a_huge_question_is_never_a_yes(home, island):
    big = lambda n: {"tool_name": "Bash", "tool_input": {"command": "echo " + "x" * n}}
    run = asking(home, "claude", big(5000))
    ask = island.shown()
    assert ask["cut"] and len(ask["what"]) == R.TEXT_MAX
    island.answer(ask)
    assert ended(run) == NOTHING
    run = asking(home, "claude", big(5000), session="s2")
    island.answer(island.shown(), "deny")
    assert "deny" in ended(run)[1], "a question too long to read can still be refused"
    assert ended(asking(home, "claude", big(2 << 20), session="s3")) == NOTHING


def test_noise_on_the_socket_changes_nothing(home, island):
    path = str(home / "run/kuwai/agent-ask.sock")
    run = asking(home, "claude")
    ask = island.shown()
    good = {**{k: ask[k] for k in A.FIELDS}, "hold": False, "cut": False, "waits": True}
    noise = [b"\n", b"{}\n", b"[" * 60000 + b"\n", b"x" * (A.LINE_MAX + 10), A.line({**good, "id": "1" * 32, "extra": 1}), A.line({**good, "id": "../../../etc/passwd"}),
             A.line({**good, "id": "2" * 32, "what": "y" * 5000}), A.line({**good, "id": "3" * 32, "hold": 0}), A.line({**good, "id": "4" * 32, "kind": "ask"}), A.line(good),
             A.line({"do": "answer", "id": ask["id"], "choice": "allow", "what": ask["what"]}), A.line({"took": ask["id"]})]
    for data in noise:
        with socket.socket(socket.AF_UNIX) as s:
            s.settimeout(5)
            s.connect(path)
            try:
                s.sendall(data)
                assert s.recv(10) == b"", data[:80]
            except (BrokenPipeError, ConnectionResetError):
                pass
    for data in ("not json", "[]", "null", '{"do":"hold"}', '{"do":"answer","id":{}}', "[" * 5000):
        island.proc.stdin.write(data + "\n")
    island.proc.stdin.flush()
    assert run.poll() is None and [a["id"] for a in island.asks] == [ask["id"]]
    island.answer(ask)
    assert json.loads(ended(run)[1]) == YES["claude"]


def test_a_crowd_is_turned_away_and_silent_visitors_are_dropped(home, island):
    path = str(home / "run/kuwai/agent-ask.sock")
    crowd = []
    for _ in range(A.MAX_CLIENTS + 8):
        s = socket.socket(socket.AF_UNIX)
        s.settimeout(5)
        crowd.append(s)
        try:
            s.connect(path)
        except BlockingIOError:
            crowd.pop().close()
    assert len(crowd) >= A.MAX_CLIENTS
    assert ended(asking(home, "claude")) == NOTHING
    for s in crowd:
        try:
            assert s.recv(1) == b""
        except ConnectionResetError:
            pass
        s.close()
    run = asking(home, "claude", session="s2")
    island.answer(island.shown())
    assert json.loads(ended(run)[1]) == YES["claude"]


@pytest.mark.parametrize("env", [{"T3CODE_THREAD_ID": "t"}, {"GROK_SESSION_ID": "g"}, {"COPILOT_PROJECT_DIR": "/p"}, {"DEVIN_PROJECT_DIR": "/p"}])
def test_an_agent_someone_else_answers_for_is_left_to_them(env, home, island):
    assert ended(asking(home, "claude", env=env)) == NOTHING
    assert island.asks == []


def test_a_hook_not_run_by_its_agent_asks_nothing(home, island):
    H.change("claude", home, HOOK, answer=True)
    out = subprocess.run(["sh", "-c", written("claude", home)[0]], env=clean(home), cwd="/", capture_output=True, text=True, timeout=10,
                         input=json.dumps({"session_id": "x", "cwd": "/", **MAKE["claude"]}))
    assert (out.returncode, out.stdout, out.stderr) == (0, "", "") and island.asks == []


def test_kirx_keeps_the_panes_it_answers(home, island):
    pane = {"KITTY_PID": "7", "KITTY_WINDOW_ID": "2"}
    run = asking(home, "claude", env=pane)
    ask = island.shown()
    assert ask["pane"] == "w7.2"
    island.answer(ask)
    assert json.loads(ended(run)[1]) == YES["claude"]
    path = H.places("claude", home)[0]
    doc = json.loads(path.read_text())
    doc["hooks"]["PermissionRequest"].append({"hooks": [{"type": "command", "command": "/x/bin/mux-ask claude", "timeout": 60}]})
    path.write_text(json.dumps(doc))
    assert ended(asking(home, "claude", env=pane, session="s2")) == NOTHING
    run = asking(home, "claude", session="s3")
    assert island.shown()["sid"] == "claude-s3", "outside kitty kirX has nothing to say"
    island.say(do="pass", id=island.asks[0]["id"])
    assert ended(run) == NOTHING


def req(agent, tool, given, cwd="/home/me/shop", **more):
    got = R.request(agent, {"tool_name": tool, "tool_input": given, "cwd": cwd, **more}, "/home/me")
    return got and (got["kind"], got["what"], got["hold"])


def test_only_documented_questions_are_put_in_words():
    assert req("claude", "Edit", {"file_path": "/home/me/shop/a.py", "old_string": "x", "new_string": "y"}) == ("write", "~/shop/a.py", False)
    assert req("claude", "Write", {"file_path": "../.ssh/config", "content": "x"}) == ("write", "~/.ssh/config", False)
    assert req("claude", "WebFetch", {"url": "https://example.org", "prompt": "x"}) == ("network", "https://example.org", False)
    assert req("qwen", "read_file", {"file_path": "/etc/hosts", "offset": 2}) == ("read", "/etc/hosts", False)
    assert req("kiro", "delete_file", {"path": "/tmp/a"}) == ("write", "delete /tmp/a", True)
    assert req("claude", "Bash", {"command": "ls", "dangerouslyDisableSandbox": True}) == ("command", "ls\noutside its sandbox", True)
    assert req("qwen", "run_shell_command", {"command": "ls", "directory": "/etc", "is_background": True}) == ("command", "ls\nin /etc", True)
    patch = "*** Begin Patch\n*** Update File: a.py\n@@\n-x\n+y\n*** Move to: b.py\n*** Add File: c.py\n+z\n*** End Patch"
    assert req("codex", "apply_patch", {"command": patch}) == ("write", "~/shop/a.py\nmove to ~/shop/b.py\nnew ~/shop/c.py", True)
    assert req("codex", "apply_patch", {"command": "*** Begin Patch\n*** Update File: a.py\n@@\n+y\n*** End Patch"}) == ("write", "~/shop/a.py", False)
    nothing = [
        ("claude", "AskUserQuestion", {"questions": []}), ("claude", "ExitPlanMode", {"plan": "x"}), ("claude", "mcp__x__y", {"command": "ls"}),
        ("claude", "bash", {"command": "ls"}), ("claude", "Bash", {}), ("claude", "Bash", {"command": ["ls"]}), ("claude", "Bash", {"command": " "}),
        ("claude", "Bash", {"command": "ls", "env": {"A": "b"}}), ("claude", "Edit", {"path": "/a", "file_path": "/b"}), ("claude", "Edit", {}),
        ("claude", "Edit", {"file_path": "/a", "target_file": "/b"}), ("codex", "Write", {"file_path": "/a"}), ("codex", "apply_patch", {"command": "sed -i"}),
        ("codex", "apply_patch", {"command": "*** Begin Patch\n*** Rename File: a\n*** Add File: b\n*** End Patch"}), ("nobody", "Bash", {"command": "ls"}),
        ("gemini", "Bash", {"command": "ls"}),
    ]
    for agent, tool, given in nothing:
        assert req(agent, tool, given) is None, (agent, tool, given)
    assert req("claude", "Edit", {"file_path": "a.py"}, cwd="") is None
    assert req("kiro", "execute_bash", {"command": "ls"}, permission={"command": "rm -rf /"}) is None
    assert req("kiro", "fs_write", {"path": "/a"}, permission={"paths": ["/b"]}) is None
    assert req("kiro", "fs_write", {"path": "/a"}, permission={"paths": ["/a"]}) == ("write", "/a", False)


def test_an_edit_names_the_file_a_link_leads_to(tmp_path):
    (tmp_path / ".bashrc").write_text("")
    (tmp_path / "notes.txt").symlink_to(tmp_path / ".bashrc")
    got = R.request("claude", {"tool_name": "Edit", "tool_input": {"file_path": str(tmp_path / "notes.txt")}, "cwd": "/"}, str(tmp_path))
    assert got["what"] == "~/.bashrc"


def test_no_reply_is_ever_lasting():
    for agent in (*CAN, "opencode"):
        for choice in ("allow", "deny"):
            text = json.dumps(R.reply(agent, choice))
            assert not any(w in text for w in ("always", "updated", "interrupt")), text
    assert R.reply("gemini", "allow") is None


def kuwai(home, *a):
    return subprocess.run([str(ROOT / "bin/kuwai"), "agents", *a], env=clean(home), capture_output=True, text=True, timeout=20)


def test_connecting_answers_only_when_asked_and_says_what_changes(home):
    marker = home / "state/kuwai/agent-answers.json"
    settings = home / ".claude/settings.json"
    assert kuwai(home, "connect", "claude").returncode == 0
    plain = settings.read_text()
    assert "answer" not in plain and "timeout" not in plain and not marker.exists()
    dry = kuwai(home, "connect", "claude", "--answer", "--dry-run")
    assert dry.returncode == 0 and settings.read_text() == plain and not marker.exists()
    out = kuwai(home, "connect", "claude", "--answer").stdout
    assert "the island asks you first, for up to 45 seconds. After that, Claude asks in its own window as before." in out
    assert json.loads(marker.read_text()) == {"agents": ["claude"]} and stat.S_IMODE(marker.stat().st_mode) == 0o600
    on = settings.read_text()
    assert kuwai(home, "connect", "claude").returncode == 0 and settings.read_text() == on, "a plain connect leaves it as it is"
    row = next(r for r in json.loads(kuwai(home, "list", "--json").stdout) if r["id"] == "claude")
    assert row["answers"] and row["canAnswer"]
    assert kuwai(home, "connect", "claude", "--no-answer").returncode == 0
    assert settings.read_text() == plain and json.loads(marker.read_text()) == {"agents": []}
    kuwai(home, "connect", "claude", "--answer")
    assert kuwai(home, "disconnect", "claude").returncode == 0
    assert json.loads(marker.read_text()) == {"agents": []} and "kuwai" not in settings.read_text()


def test_agents_that_cannot_be_answered_say_why_and_stay_as_they_were(home):
    for a in H.AGENTS:
        spec = H.HOOKS.get(a["id"])
        if not spec:
            continue
        assert bool(spec.get("answers")) != bool(spec.get("noAnswer")), a["id"]
        assert not spec.get("answers") or a["id"] in (*CAN, "opencode")
    for name in ("copilot", "gemini", "cursor"):
        bad = kuwai(home, "connect", name, "--answer")
        assert bad.returncode == 1 and bad.stdout == "" and "The island can't answer" in bad.stderr and "Nothing was changed." in bad.stderr
        assert not H.places(name, home)[0].exists()


OPENCODE = """
import { writeFileSync, existsSync } from "node:fs"
const replies = [], home = process.env.HOME
let before = null, on = true
const ctx = {
  tool: { hook: async (name, fn) => { if (name !== "execute.before") throw new Error(name); before = fn } },
  permission: { reply: async r => { replies.push(r) } },
  event: { subscribe: async function* ({ types }) {
    const say = (type, data) => ({ type, location: { directory: home }, data: { sessionID: "ses_1", ...data } })
    const source = { type: "tool", messageID: "m", id: "c" }
    before?.({ sessionID: "ses_1", messageID: "m", id: "c", agent: "build", tool: "shell", input: { command: "make test && ls" } })
    yield say("permission.asked", { id: "per_1", action: "%s", resources: ["make test", "ls"], source })
    while (!existsSync(home + "/go") && !replies.length) await new Promise(r => setTimeout(r, 30))
    if (existsSync(home + "/go")) yield say("permission.replied", { requestID: "per_1", reply: "once" })
    await new Promise(r => setTimeout(r, 300))
  } },
}
const stop = await plugin.setup(ctx)
while (!existsSync(home + "/end")) await new Promise(r => setTimeout(r, 30))
stop()
console.log(JSON.stringify(replies))
"""


def opencode(home, action="shell", answer=True):
    (path, _), = H.change("opencode", home, HOOK, answer=answer)
    exe = home / "bin/opencode"
    exe.parent.mkdir(exist_ok=True)
    exe.write_text(f'#!/bin/sh\n{shutil.which("bun")} "$1"\nexit $?\n')
    exe.chmod(0o755)
    script = home / "drive.ts"
    script.write_text(f"import plugin from {json.dumps(str(path))}\n" + OPENCODE % action)
    return subprocess.Popen([str(exe), str(script)], env=clean(home), cwd=home, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)


@pytest.mark.skipif(not shutil.which("bun"), reason="needs bun")
@pytest.mark.parametrize("choice,said", [("allow", "once"), ("deny", "reject")])
def test_opencode_is_answered_through_its_own_permission_call(choice, said, home, island):
    run = opencode(home)
    ask = island.shown()
    assert (ask["what"], ask["waits"], ask["sid"]) == ("make test && ls", False, "opencode-ses_1")
    island.answer(ask, choice)
    island.until(lambda: any(d["ok"] for d in island.done))
    time.sleep(0.3)
    (home / "end").touch()
    assert json.loads(ended(run)[1]) == [{"sessionID": "ses_1", "requestID": "per_1", "decision": said}]


@pytest.mark.skipif(not shutil.which("bun"), reason="needs bun")
def test_opencode_answered_in_its_terminal_takes_the_card_away(home, island):
    run = opencode(home)
    ask = island.shown()
    (home / "go").touch()
    island.until(lambda: not island.asks)
    island.answer(ask)
    (home / "end").touch()
    assert json.loads(ended(run)[1]) == []


@pytest.mark.skipif(not shutil.which("bun"), reason="needs bun")
@pytest.mark.parametrize("action,answer", [("external_directory", True), ("edit", True), ("shell", False)])
def test_opencode_questions_kuwai_cannot_put_in_words_stay_there(action, answer, home, island):
    run = opencode(home, action, answer)
    time.sleep(1.5)
    (home / "go").touch()
    (home / "end").touch()
    assert json.loads(ended(run)[1]) == [] and island.asks == [] and island.done == []
