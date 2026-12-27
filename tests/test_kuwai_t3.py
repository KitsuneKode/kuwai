"""bin/kuwai-t3: T3 Code's threads, classified the way T3's own sidebar does.

A small statev2.sqlite with one thread per rule; the island must count only
real work (not silent or queued runs, not hidden threads) and put requests
first.
"""
import json
import os
import sqlite3
import subprocess
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
BIN = ROOT / "bin" / "kuwai-t3"

SCHEMA = """
create table orchestration_v2_projection_threads (thread_id text primary key, title text, payload_json text,
  deleted_at text, archived_at text, project_id text);
create table orchestration_v2_projection_runs (run_id text primary key, thread_id text, status text, provider text,
  requested_at text, completed_at text, ordinal integer, payload_json text);
create table orchestration_v2_projection_runtime_requests (thread_id text, status text, kind text, runtime_request_id text, created_at text);
create table orchestration_v2_projection_messages (message_id text, thread_id text, role text, updated_at text, payload_json text);
create table orchestration_v2_projection_turn_items (thread_id text, run_id text, type text, status text,
  payload_json text, updated_at text);
create table projection_projects (project_id text, title text);
"""

NOW = "2099-01-01T00:00:00.000Z"      # every "recent" time below is in the future: within 3 days of now
LATER = "2099-01-02T00:00:00.000Z"


def thread(db, tid, title, **payload):
    db.execute("insert into orchestration_v2_projection_threads values (?,?,?,?,?,?)",
               (tid, title, json.dumps(payload), None, None, None))


def run(db, rid, tid, status, completed=None, ordinal=1, **payload):
    db.execute("insert into orchestration_v2_projection_runs values (?,?,?,?,?,?,?,?)",
               (rid, tid, status, "codex", NOW, completed, ordinal, json.dumps(payload)))


def build(tmp_path):
    db = sqlite3.connect(tmp_path / "statev2.sqlite")
    db.executescript(SCHEMA)
    thread(db, "t-work", "Working", branch="task", worktreePath="/work/tree")
    run(db, "r-work", "t-work", "running")
    thread(db, "t-silent", "Only a silent run")
    run(db, "r-silent", "t-silent", "running", silent=1)
    thread(db, "t-queued", "Only queued")
    run(db, "r-queued", "t-queued", "queued")
    thread(db, "t-deleg", "Delegated child", delegatedFrom="t-work")
    run(db, "r-deleg", "t-deleg", "running")
    thread(db, "t-settled", "Settled", settledAt=NOW)
    run(db, "r-settled", "t-settled", "running")
    thread(db, "t-ask", "Needs approval")
    run(db, "r-ask", "t-ask", "running")
    db.execute("insert into orchestration_v2_projection_runtime_requests values ('t-ask','pending','command','req-1','2026-01-01T00:00:00Z')")
    db.execute("insert into orchestration_v2_projection_turn_items values ('t-ask','r-ask','approval_request','running',?,'2026-01-01T00:00:00Z')",
               (json.dumps({'requestId': 'req-1', 'prompt': 'bun test tests/shell'}),))
    thread(db, "t-question", "Has a question")
    run(db, "r-question", "t-question", "running")
    db.execute("insert into orchestration_v2_projection_runtime_requests values ('t-question','pending','user_input','req-2','2026-01-01T00:00:00Z')")
    db.execute("insert into orchestration_v2_projection_runtime_requests values ('t-question','resolved','command','req-3','2026-01-01T00:00:00Z')")
    thread(db, "t-guest", "A guest wrote", guestShare={"messages": [{"status": "pending"}]})
    run(db, "r-guest", "t-guest", "running")
    for mid, tid, role, at, text in [("m1", "t-done", "assistant", NOW, "An earlier reply."),
                                     ("m2", "t-done", "user", LATER, "A later question from me."),
                                     ("m3", "t-done", "assistant", LATER, "The **last** reply.\n\n```sh\nmake\n```"),
                                     ("m4", "t-done", "assistant", LATER + "9", "")]:
        db.execute("insert into orchestration_v2_projection_messages values (?,?,?,?,?)", (mid, tid, role, at, json.dumps({"text": text})))
    thread(db, "t-wait", "Waits on a child")
    run(db, "r-wait", "t-wait", "running")
    db.execute("insert into orchestration_v2_projection_turn_items values (?,?,?,?,?,?)",
               ("t-wait", "r-wait", "dynamic_tool", "running", json.dumps({"toolName": "t3_thread_wait"}), NOW))
    thread(db, "t-done", "Done, not seen", lastVisitedAt=NOW)
    run(db, "r-done", "t-done", "completed", completed=LATER)
    thread(db, "t-seen", "Done and seen", lastVisitedAt=LATER)
    run(db, "r-seen", "t-seen", "completed", completed=NOW)
    thread(db, "t-limit", "Hit a limit")
    run(db, "r-limit", "t-limit", "failed", completed=LATER)
    db.execute("insert into orchestration_v2_projection_turn_items values (?,?,?,?,?,?)",
               ("t-limit", "r-limit", "error", "failed", json.dumps({"failure": {"class": "usage_limit"}}), LATER))
    thread(db, "t-limit-at", "Hit a limit that says when")
    run(db, "r-limit-at", "t-limit-at", "failed", completed=LATER)
    db.execute("insert into orchestration_v2_projection_turn_items values (?,?,?,?,?,?)",
               ("t-limit-at", "r-limit-at", "error", "failed",
                json.dumps({"failure": {"class": "usage_limit", "message": "try again at 1:41 AM", "resetAt": "2099-01-03T01:41:00.000Z"}}), LATER))
    db.commit()
    db.close()
    (tmp_path / "server-runtime.json").write_text(json.dumps({"pid": os.getpid()}))
    (tmp_path / "environment-id").write_text("env-1")


def read(tmp_path):
    out = subprocess.run([str(BIN)], env={**os.environ, "T3_USERDATA": str(tmp_path)},
                         capture_output=True, text=True, timeout=10).stdout
    return json.loads(out)


def test_only_real_work_counts(tmp_path):
    build(tmp_path)
    d = read(tmp_path)
    assert d["alive"] is True and d["env"] == "env-1"
    titles = {i["title"]: i for i in d["items"]}
    # silent, queued, delegated and settled threads are not listed at all
    for hidden in ("Only a silent run", "Only queued", "Delegated child", "Settled", "Done and seen"):
        assert hidden not in titles, hidden
    assert d["running"] == 1                       # Working; the one waiting on a child is not work
    assert (titles["Working"]["branch"], titles["Working"]["worktree"]) == ("task", "/work/tree")
    assert titles["Waits on a child"]["blocked"] is True
    assert d["waiting"] == 3 and titles["Needs approval"]["status"] == "waiting"   # an approval, a question, a guest
    assert d["items"][0]["title"] == "Needs approval"       # attention first
    assert titles["Done, not seen"]["status"] == "completed"
    assert titles["Hit a limit"]["status"] == "failed" and titles["Hit a limit"]["limited"] is True
    assert titles["Hit a limit"]["resetAt"] == ""
    assert titles["Hit a limit that says when"]["resetAt"] == "2099-01-03T01:41:00.000Z"
    assert titles["Done, not seen"].get("resetAt", "") == ""
    assert d["finished"] == 3
    assert d["byProvider"] == {"codex": {"running": 1, "finished": 3}}


def test_every_unseen_finished_thread_is_counted(tmp_path):
    """Past eight the pill said ✓8 for good and the panel had nothing more to scroll to."""
    build(tmp_path)
    db = sqlite3.connect(tmp_path / "statev2.sqlite")
    for n in range(30):
        thread(db, f"t-many-{n}", f"Finished {n}", lastVisitedAt=NOW)
        run(db, f"r-many-{n}", f"t-many-{n}", "completed", completed=LATER)
    db.commit()
    db.close()
    d = read(tmp_path)
    assert d["finished"] == 33                                  # the three of build() and thirty more
    assert len([i for i in d["items"] if i["status"] in ("completed", "failed")]) == 33


def test_not_running_without_the_server(tmp_path):
    build(tmp_path)
    (tmp_path / "server-runtime.json").write_text(json.dumps({"pid": 999999999}))
    assert read(tmp_path)["alive"] is False


def test_why_a_thread_needs_you(tmp_path):
    build(tmp_path)
    asks = {i["title"]: i.get("ask") for i in read(tmp_path)["items"] if i["status"] == "waiting"}
    assert asks == {"Needs approval": "approval", "Has a question": "question", "A guest wrote": "request"}
    working = [i for i in read(tmp_path)["items"] if i["status"] == "running"]
    assert working and all(i.get("ask") is None for i in working)


def test_pending_guest_message_on_idle_thread_still_surfaces(tmp_path):
    build(tmp_path)
    db = sqlite3.connect(tmp_path / "statev2.sqlite")
    thread(db, "t-guest-idle", "Idle guest thread", guestShare={"messages": [{"status": "pending"}]})
    run(db, "r-guest-idle", "t-guest-idle", "completed", completed="2020-01-01T00:00:00.000Z")
    db.commit()
    db.close()
    d = read(tmp_path)
    asks = {i["title"]: i.get("ask") for i in d["items"] if i["status"] == "waiting"}
    assert asks.get("Idle guest thread") == "request"


def reply(tmp_path, *args):
    env = {**os.environ, "T3_USERDATA": str(tmp_path)}
    return json.loads(subprocess.run([str(BIN), "reply", *args], capture_output=True, text=True, env=env, timeout=15).stdout)


def test_the_last_reply_of_one_thread(tmp_path):
    build(tmp_path)
    got = reply(tmp_path, "t-done")
    assert got["text"].startswith("The **last** reply.") and got["at"] == LATER      # the newest one that says something, not mine
    assert reply(tmp_path, "t-work") == {}                                             # a thread with no reply yet
    assert reply(tmp_path, "no-such-thread") == {}
    # An id is letters, digits and : _ . - ; anything else is refused before the query.
    for bad in ("", "t-done' or '1'='1", "t-done; drop table x", "t done", "$(id)"):
        assert reply(tmp_path, bad) == {}, bad
    assert reply(tmp_path) == {}


def test_a_reused_pid_is_not_the_server(tmp_path):
    build(tmp_path)
    (tmp_path / "server-runtime.json").write_text(json.dumps({"pid": os.getpid(), "startedAt": "2000-01-01T00:00:00Z"}))
    assert read(tmp_path)["alive"] is False


def test_the_server_started_just_after_its_process(tmp_path):
    build(tmp_path)
    import datetime
    now = datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%S.000Z")
    (tmp_path / "server-runtime.json").write_text(json.dumps({"pid": os.getpid(), "startedAt": now}))
    assert read(tmp_path)["alive"] is True


def test_a_failed_query_is_not_reported_as_t3_being_down(tmp_path):
    build(tmp_path)
    db = sqlite3.connect(tmp_path / "statev2.sqlite")
    db.execute("drop table orchestration_v2_projection_runs")
    db.commit()
    db.close()
    d = read(tmp_path)
    assert d["alive"] is True and d.get("error") == "query"


def test_a_pending_approval_carries_what_it_asks(tmp_path):
    build(tmp_path)
    items = {i["thread"]: i for i in read(tmp_path)["items"]}
    assert items["t-ask"]["request"] == {"id": "req-1", "kind": "command", "prompt": "bun test tests/shell"}
    assert items["t-question"].get("request") is None


def test_a_finished_turn_still_waiting_on_its_background_work_is_not_done(tmp_path):
    db = sqlite3.connect(tmp_path / "statev2.sqlite")
    db.executescript(SCHEMA + "create table orchestration_v2_projection_provider_threads (thread_id text, payload_json text);")
    for tid, tasks in (("t-sub", [{"kind": "subagent"}]), ("t-awaited", [{"kind": "command", "awaited": True}]),
                       ("t-devserver", [{"kind": "command", "awaited": False}])):
        thread(db, tid, tid)
        run(db, "r-" + tid, tid, "completed", completed=NOW)
        db.execute("insert into orchestration_v2_projection_provider_threads values (?, ?)",
                   (tid, json.dumps({"pendingBackgroundTasks": tasks})))
    db.commit()
    (tmp_path / "environment-id").write_text("env-1")
    import os as _os
    (tmp_path / "server-runtime.json").write_text(json.dumps({"pid": _os.getpid()}))
    items = {i["title"]: i for i in read(tmp_path)["items"]}
    assert items["t-sub"]["status"] == "running" and items["t-sub"]["held"] is True and items["t-sub"]["blocked"] is True
    assert items["t-awaited"]["held"] is True
    assert items["t-devserver"]["status"] == "completed", "a dev server left running doesn't hold the thread"


def test_a_row_knows_how_full_its_context_is_and_how_long_its_cache_holds(tmp_path):
    db = sqlite3.connect(tmp_path / "statev2.sqlite")
    db.executescript(SCHEMA + "create table orchestration_v2_projection_provider_threads (thread_id text, payload_json text);"
                     + "create table orchestration_v2_projection_provider_turns (thread_id text, started_at text, payload_json text);")
    thread(db, "t-full", "Nearly full")
    run(db, "r-full", "t-full", "running")
    db.execute("insert into orchestration_v2_projection_provider_threads values (?, ?)",
               ("t-full", json.dumps({"contextUsage": {"usedTokens": 840000, "maxTokens": 1000000}})))
    for at, until in ((NOW, "2099-01-01T00:30:00.000Z"), (LATER, "2099-01-02T01:00:00.000Z")):
        db.execute("insert into orchestration_v2_projection_provider_turns values (?, ?, ?)",
                   ("t-full", at, json.dumps({"tokenUsage": {"promptCacheExpiresAt": until}})))
    thread(db, "t-plain", "Nothing recorded")
    run(db, "r-plain", "t-plain", "running")
    db.commit()
    (tmp_path / "environment-id").write_text("env-1")
    import os as _os
    (tmp_path / "server-runtime.json").write_text(json.dumps({"pid": _os.getpid()}))
    items = {i["title"]: i for i in read(tmp_path)["items"]}
    assert (items["Nearly full"]["ctx"], items["Nearly full"]["win"]) == (840000, 1000000)
    assert items["Nearly full"]["cacheUntil"] == "2099-01-02T01:00:00.000Z", "the newest turn's cache"
    assert (items["Nothing recorded"]["ctx"], items["Nothing recorded"]["cacheUntil"]) == (0, "")


def test_workspace_credit_error_stays_private_and_distinct_from_timed_limits(tmp_path):
    build(tmp_path)
    with sqlite3.connect(tmp_path / "statev2.sqlite") as db:
        failure = {"class": "usage_limit", "message": "Your workspace is out of credits. Private detail 929.",
                   "resetAt": "2099-04-09T01:00:00Z"}
        db.execute("update orchestration_v2_projection_turn_items set payload_json=? where thread_id=? and type='error'",
                   (json.dumps({"failure": failure}), "t-limit-at"))
    result = read(tmp_path)
    assert "Private detail" not in json.dumps(result)
    item = next(t for t in result["items"] if t["thread"] == "t-limit-at")
    assert item["limited"] and item["workspaceCredits"] and not item["resetAt"]
    assert item["retryAt"] == failure["resetAt"]


def test_all_requests_reachable_even_with_a_busy_thread(tmp_path):
    build(tmp_path)
    with sqlite3.connect(tmp_path / "statev2.sqlite") as db:
        for i in range(41):
            db.execute("insert into orchestration_v2_projection_runtime_requests values (?,?,?,?,?)",
                       ("t-ask", "pending", "user_input" if i == 0 else "command", f"more-{i}", NOW))
        db.execute("insert into orchestration_v2_projection_turn_items values (?,?,?,?,?,?)",
                   ("t-ask", "r-ask", "user_input_request", "waiting",
                    json.dumps({"requestId": "more-0", "questions": [{"question": "Which format?"}]}), NOW))
    rows = read(tmp_path)
    assert rows["waiting"] == 44
    asks = [r for r in rows["items"] if r["thread"] == "t-ask"]
    assert len({r["askId"] for r in asks}) == 42
    q = next(r for r in asks if r["ask"] == "question")
    assert q["question"] == "Which format?" and not q.get("request")


def test_evidence_is_scoped_to_run_and_root(tmp_path):
    build(tmp_path)
    with sqlite3.connect(tmp_path / "statev2.sqlite") as db:
        db.execute("create table orchestration_v2_projection_checkpoints (thread_id,run_id,status,payload_json)")
        db.execute("update orchestration_v2_projection_runs set payload_json=? where run_id='r-done'",
                   (json.dumps({"rootNodeId": "root"}),))
        for rid, adds in (("r-done", 4), ("earlier", 999)):
            db.execute("insert into orchestration_v2_projection_checkpoints values (?,?,?,?)",
                       ("t-done", rid, "ready", json.dumps({"files": [{"path": "src/x.ts", "additions": adds, "deletions": 2}]})))
        for rid, kind, record in [
            ("r-done", "assistant_message", {"phase": "final_answer", "text": "Tests passed. <b>Result</b>."}),
            ("r-done", "assistant_message", {"phase": "commentary", "text": "Comment."}),
            ("r-done", "assistant_message", {"nodeId": "child", "text": "Other."}),
            ("r-done", "command_execution", {"input": "bun test", "exitCode": 1}),
            ("r-done", "command_execution", {"input": "pytest || true", "exitCode": 0}),
            ("earlier", "command_execution", {"input": "bun test", "exitCode": 0}),
            ("earlier", "assistant_message", {"text": "Earlier."}),
        ]:
            db.execute("insert into orchestration_v2_projection_turn_items values (?,?,?,?,?,?)",
                       ("t-done", rid, kind, "completed", json.dumps({"nodeId": "root", **record}), LATER))
    row = next(i for i in read(tmp_path)["items"] if i["thread"] == "t-done")
    assert row["run"] == "r-done" and row["reply"] == "Tests passed. <b>Result</b>."
    assert row["files"] == {"count": 1, "additions": 4, "deletions": 2, "names": ["x.ts"]}
    assert row["testExit"] == 1


def test_stopped_deleted_follow_up_and_clock_jump(tmp_path):
    build(tmp_path)
    with sqlite3.connect(tmp_path / "statev2.sqlite") as db:
        run(db, "new", "t-done", "interrupted", NOW, 2)
        db.execute("update orchestration_v2_projection_threads set payload_json='{}' where thread_id='t-done'")
        db.execute("update orchestration_v2_projection_threads set deleted_at=? where thread_id='t-limit'", (NOW,))
        run(db, "follow", "t-limit-at", "queued", ordinal=2)
    items = {r["thread"]: r for r in read(tmp_path)["items"]}
    assert items["t-done"]["status"] == "stopped" and items["t-done"]["run"] == "new"
    assert "t-limit" not in items and "t-limit-at" not in items
    assert "testExit" not in items["t-done"] and not items["t-done"].get("reply")


def test_finished_state_is_private_bounded_and_replaced(tmp_path):
    path = tmp_path / "kuwai" / "finished.json"
    def save(keys):
        subprocess.run(["python3", str(ROOT / "lib/kuwai_finished.py")], input=json.dumps(keys),
                       text=True, check=True, env={"PATH": os.environ["PATH"], "XDG_STATE_HOME": str(tmp_path)})
    save(["a"])
    with path.open() as previous:
        save([str(i) for i in range(600)])
        assert json.load(previous) == ["a"]
    assert json.loads(path.read_text()) == [str(i) for i in range(88, 600)]
    assert path.stat().st_mode & 0o777 == 0o600


def test_child_requests_surface_without_exposing_child_activity(tmp_path):
    build(tmp_path)
    with sqlite3.connect(tmp_path / "statev2.sqlite") as db:
        db.execute("insert into orchestration_v2_projection_runtime_requests values (?,?,?,?,?)",
                   ("t-deleg", "pending", "user_input", "child-request", NOW))
    assert [r["askId"] for r in read(tmp_path)["items"] if r["thread"] == "t-deleg"] == ["child-request"]


def test_native_message_and_ready_checkpoint_match_the_run(tmp_path):
    build(tmp_path)
    with sqlite3.connect(tmp_path / "statev2.sqlite") as db:
        db.execute("alter table orchestration_v2_projection_messages add column run_id text")
        db.execute("alter table orchestration_v2_projection_messages add column created_at text")
        db.execute("create index by_run on orchestration_v2_projection_messages(run_id)")
        db.execute("create table orchestration_v2_projection_checkpoints (thread_id,run_id,status,payload_json)")
        db.execute("update orchestration_v2_projection_runs set payload_json=? where run_id='r-done'",
                   (json.dumps({"checkpointId": "final"}),))
        for key, adds in (("final", 8), ("unrelated", 900)):
            db.execute("insert into orchestration_v2_projection_checkpoints values (?,?,?,?)",
                       ("t-done", "r-done", "ready", json.dumps({"id": key, "files": [{"path": "x", "additions": adds, "deletions": 2}]})))
        db.execute("insert into orchestration_v2_projection_messages values (?,?,?,?,?,?,?)",
                   ("m5", "t-done", "assistant", LATER, json.dumps({"text": "Final message."}), "r-done", LATER))
        db.execute("insert into orchestration_v2_projection_turn_items values (?,?,?,?,?,?)",
                   ("t-done", "r-done", "assistant_message", "completed", json.dumps({"phase": "final_answer", "messageId": "m5"}), LATER))
        db.execute("insert into orchestration_v2_projection_messages values (?,?,?,?,?,?,?)",
                   ("m6", "t-limit", "user", LATER, "{}", "follow", "2099-01-03T00:00:00.000Z"))
    rows = {r["thread"]: r for r in read(tmp_path)["items"]}
    assert rows["t-done"]["reply"] == "Final message."
    assert rows["t-done"]["files"]["additions"] == 8
    assert "t-limit" not in rows


def test_nonlive_or_unsupported_requests_are_open_only(tmp_path):
    build(tmp_path)
    with sqlite3.connect(tmp_path / "statev2.sqlite") as db:
        db.execute("alter table orchestration_v2_projection_runtime_requests add column payload_json text")
        db.execute("update orchestration_v2_projection_runtime_requests set payload_json=?",
                   (json.dumps({"responseCapability": {"type": "not_resumable"}}),))
        db.execute("insert into orchestration_v2_projection_runtime_requests values (?,?,?,?,?,?)",
                   ("t-ask", "pending", "auth_refresh", "auth", NOW, json.dumps({"responseCapability": {"type": "live"}})))
    asks = [r for r in read(tmp_path)["items"] if r["thread"] == "t-ask"]
    assert len(asks) == 2 and all(r["ask"] == "request" and r["request"] is None for r in asks)


def child(db, name, parent="t-wait", run_id="r-wait", status="running", **lineage):
    thread(db, name, name.title(), lineage={"parentThreadId": parent, "relationshipToParent": "subagent", **lineage})
    run(db, "child-" + name, name, status, NOW if status in ("completed", "failed") else None)
    db.execute("insert into orchestration_v2_projection_turn_items values (?,?,?,?,?,?)",
               (parent, run_id, "subagent", status, json.dumps({"childThreadId": name, "origin": "app_owned"}), NOW))


def test_families_only_current_direct_links_and_explicit_wait(tmp_path):
    build(tmp_path)
    with sqlite3.connect(tmp_path / "statev2.sqlite") as db:
        for n in range(28):
            child(db, f"review{n}")
        child(db, "nested", "review0", "child-review0", "completed")
        db.execute("insert into orchestration_v2_projection_turn_items select * from orchestration_v2_projection_turn_items where run_id='r-wait' and type='subagent' limit 2")
        child(db, "old", run_id="past")
        child(db, "side", sideChat=True)
        child(db, "fork", relationshipToParent="fork")
        child(db, "wrong", parentThreadId="other")
        child(db, "remote")
        db.execute("""update orchestration_v2_projection_turn_items set payload_json=json_set(payload_json,'$.remoteChild.environmentId','other')
                      where json_extract(payload_json,'$.childThreadId')='remote'""")
        db.execute("""update orchestration_v2_projection_turn_items set payload_json=json_set(payload_json,'$.input.threadId','review0')
                      where run_id='r-wait' and type='dynamic_tool'""")
    row = next(i for i in read(tmp_path)["items"] if i["thread"] == "t-wait")
    assert len(row["helpers"]) == 28
    assert row["awaited"] == "review0"
    helper = next(h for h in row["helpers"] if h["thread"] == "review0")
    assert helper["helpers"][0]["status"] == "completed"
    assert helper["at"] == NOW
    with sqlite3.connect(tmp_path / "statev2.sqlite") as db:
        db.execute("insert into orchestration_v2_projection_turn_items values ('t-wait','r-wait','command_execution','running','{}',?)", (NOW,))
    assert not next(i for i in read(tmp_path)["items"] if i["thread"] == "t-wait").get("awaited")


def test_families_requests_keep_parent_and_identity_or_open_only(tmp_path):
    build(tmp_path)
    with sqlite3.connect(tmp_path / "statev2.sqlite") as db:
        child(db, "review")
        child(db, "inner", "review", "child-review")
        child(db, "orphan", "missing")
        child(db, "loop", "back")
        child(db, "back", "loop")
        for name in ("inner", "orphan", "loop"):
            for suffix in ("a", "b"):
                rid = name + suffix
                db.execute("insert into orchestration_v2_projection_runtime_requests values (?,'pending','command',?,?)", (name, rid, NOW))
                db.execute("insert into orchestration_v2_projection_turn_items values (?,?,'approval_request','running',?,?)",
                           (name, "child-" + name, json.dumps({"requestId": rid, "prompt": suffix}), NOW))
    rows = [i for i in read(tmp_path)["items"] if i["thread"] in ("inner", "orphan", "loop")]
    assert len(rows) == 6 and all(i["request"] is None for i in rows)
    assert [(i["parentTitle"], i["openThread"], i["askId"], i["question"]) for i in rows if i["thread"] == "inner"] == [
        ("Review", "t-wait", "innera", "a"), ("Review", "t-wait", "innerb", "b")]
    assert all("parentTitle" not in i for i in rows if i["thread"] != "inner")


def test_families_terminal_failure_once_and_recovery(tmp_path):
    build(tmp_path)
    with sqlite3.connect(tmp_path / "statev2.sqlite") as db:
        child(db, "check", status="failed")
        child(db, "second", status="failed")
    def parent():
        rows = [i for i in read(tmp_path)["items"] if i["thread"] in ("t-wait", "check", "second")]
        assert len(rows) == 1 and rows[0]["thread"] == "t-wait"
        return rows[0]
    assert parent()["helperFailed"]
    with sqlite3.connect(tmp_path / "statev2.sqlite") as db:
        run(db, "retry", "check", "queued", ordinal=2)
        run(db, "resumed", "second", "running", ordinal=2)
    row = parent()
    assert not row.get("helperFailed")
    assert {h["status"] for h in row["helpers"]} == {"queued", "running"}
    with sqlite3.connect(tmp_path / "statev2.sqlite") as db:
        run(db, "recovered", "check", "completed", LATER, 3)
    assert not parent().get("helperFailed")


def test_families_optional_column_and_unknown_lineage(tmp_path):
    build(tmp_path)
    with sqlite3.connect(tmp_path / "statev2.sqlite") as db:
        child(db, "check")
        db.execute("alter table orchestration_v2_projection_turn_items drop column updated_at")
    result = read(tmp_path)
    assert result["waiting"] == 3
    assert not any("helpers" in r for r in result["items"])


def test_families_do_not_guess_which_run_or_environment(tmp_path):
    build(tmp_path)
    with sqlite3.connect(tmp_path / "statev2.sqlite") as db:
        child(db, "check")
        db.execute("create table orchestration_v2_projection_provider_threads (thread_id,payload_json)")
    for env, rid, matches in [("other", "child-check", False), ("env-1", "old", False), ("env-1", "child-check", True)]:
        with sqlite3.connect(tmp_path / "statev2.sqlite") as db:
            db.execute("update orchestration_v2_projection_turn_items set payload_json=? where type='dynamic_tool'",
                       (json.dumps({"toolName": "t3_thread_wait", "input": {"environmentId": env, "threadId": "check", "runId": rid}}),))
        row = next(i for i in read(tmp_path)["items"] if i["thread"] == "t-wait")
        assert bool(row.get("awaited")) == matches


def test_families_completed_parent_waits_for_active_child(tmp_path):
    build(tmp_path)
    with sqlite3.connect(tmp_path / "statev2.sqlite") as db:
        child(db, "check", "t-done", "r-done")
    result = read(tmp_path)
    assert result["finished"] == 2
    assert next(i for i in result["items"] if i["thread"] == "t-done")["held"]
