"""Screen Time judgements replayed through the reducer, the store, the agent signals and the migration."""
import datetime as dt
import importlib.machinery
import importlib.util
import json
import os
import select
import sqlite3
import subprocess
import sys
import time
from pathlib import Path
from zoneinfo import ZoneInfo

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))

from lib.screentime import agents
from lib.screentime.identity import canonical_key, category_for, is_transient, label_for, normalize_agent_provider
from lib.screentime.reducer import SWITCH_MIN_US, ScreenTimeReducer
from lib.screentime.store import SCHEMA_VERSION, ScreenTimeStore, rejudge_segments

S = 1_000_000
IST = "Asia/Calcutta"


def spans(closed):
    return [(c.app_key, c.start_us // S, c.end_us // S) for c in closed]


def replay(r, events):
    out = []
    for ev in events:
        kind, t = ev[0], ev[1] * S
        if kind == "open":
            c, _ = r.open_window(ev[2], ev[3], t, t, t)
        elif kind == "focus":
            c, _ = r.focus_window(ev[2], None, t, t, t)
        elif kind == "close":
            c, _ = r.close_window(ev[2], t, t, t)
        elif kind == "gate":
            c, _ = r.set_gate(ev[2], ev[3], t, t, t, backdate_us=(ev[4] * S if len(ev) > 4 else 0))
        elif kind == "watch":
            c, _ = r.set_watching(ev[2], t, t, t)
        elif kind == "beat":
            c, _ = r.heartbeat(t, t, t)
        elif kind == "sleep":
            c, _ = r.prepare_for_sleep(ev[2], t, t, t)
        elif kind == "flush":
            c = r.flush(t, "done")
        out.extend(c)
    return spans(out)


def test_names_and_categories_for_the_owners_unknown_apps():
    assert label_for(canonical_key("chrome-127.0.0.1__-Default")) == "Local web app"
    assert label_for("chrome-127.0.0.1__-profile_2") == "Local web app (Profile 2)"
    assert category_for("chrome-127.0.0.1__-default") == "development"
    assert label_for("chrome-mail.google.com__mail_u_0_-default") == "mail.google.com/mail/u/0"
    assert category_for("chrome-mail.google.com__mail_u_0_-default") == "browsing"
    for cls in ("float-term-test", "kuwai-console", "drop-term", "float-term"):
        assert canonical_key(cls) == "kitty"
    assert canonical_key("org.telegram") == "telegram-desktop" and category_for("telegram-desktop") == "communication"
    assert canonical_key("io.missioncenter.missioncenter") == "missioncenter"
    assert category_for("missioncenter") == "utilities" and label_for("missioncenter") == "Mission Center"
    assert category_for("blueman-manager") == "utilities"
    assert category_for("chatgpt") == "development" and label_for("chatgpt") == "ChatGPT"
    for key in ("hyprland-dialog", "xdg-desktop-portal-gtk", "org.quickshell", "kt-launch", "kittymux-usage",
                "io.github.kitsunekode.reaper.overlay", "pinentry-qt"):
        assert is_transient(key), key
    assert not is_transient("kitty") and not is_transient("com.gabm.satty")


def test_agent_provider_instance_ids_fold_to_one_provider():
    assert normalize_agent_provider("claudeAgent_2") == "claude"
    assert normalize_agent_provider("antigravity_antigravity_4") == "antigravity"
    assert normalize_agent_provider("acpregistry_devin") == "devin"
    assert normalize_agent_provider("kiro_2") == "kiro"
    assert normalize_agent_provider("cursor_2") == "cursor"
    assert normalize_agent_provider("codex") == "codex"


def test_transient_dialog_keeps_the_app_behind_and_has_no_time_of_its_own():
    r = ScreenTimeReducer()
    got = replay(r, [
        ("open", 0, "0x1", "com.t3tools.t3code"), ("focus", 0, "0x1"),
        ("open", 100, "0x2", "xdg-desktop-portal-gtk"), ("focus", 100, "0x2"),
        ("close", 130, "0x2"), ("focus", 130, "0x1"),
        ("open", 200, "0x3", "hyprland-dialog"), ("focus", 200, "0x3"),
        ("focus", 201, "0x1"),
        ("flush", 300),
    ])
    assert got == [("com.t3tools.t3code", 0, 300)]


def test_transient_with_nothing_behind_counts_nothing():
    r = ScreenTimeReducer()
    got = replay(r, [("open", 0, "0x9", "xdg-desktop-portal-gtk"), ("focus", 0, "0x9"), ("flush", 60)])
    assert got == []


def test_follow_mouse_flicker_under_switch_min_stays_with_the_app_you_came_from():
    r = ScreenTimeReducer()
    got = replay(r, [
        ("open", 0, "0x1", "zen"), ("open", 0, "0x2", "com.t3tools.t3code"), ("open", 0, "0x3", "kitty"),
        ("focus", 0, "0x1"),
        ("focus", 60, "0x2"), ("focus", 61, "0x1"),
        ("focus", 90, "0x2"), ("focus", 91, "0x3"), ("focus", 92, "0x1"),
        ("flush", 120),
    ])
    assert got == [("zen", 0, 120)] and r.switch_count == 0


def test_a_switch_held_for_switch_min_starts_where_focus_moved():
    assert SWITCH_MIN_US == 3 * S
    r = ScreenTimeReducer()
    got = replay(r, [
        ("open", 0, "0x1", "zen"), ("open", 0, "0x2", "kitty"),
        ("focus", 0, "0x1"), ("focus", 50, "0x2"), ("beat", 53), ("flush", 80),
    ])
    assert got == [("zen", 0, 50), ("kitty", 50, 80)] and r.switch_count == 1


def test_empty_focus_flicker_is_absorbed_and_a_held_empty_desktop_ends_the_span():
    r = ScreenTimeReducer()
    got = replay(r, [
        ("open", 0, "0x1", "kitty"), ("focus", 0, "0x1"),
        ("focus", 40, ""), ("focus", 41, "0x1"),
        ("focus", 70, ""), ("beat", 100), ("focus", 130, "0x1"), ("flush", 160),
    ])
    assert got == [("kitty", 0, 70), ("kitty", 130, 160)]


def test_window_closed_then_another_window_of_the_same_app_is_one_span():
    r = ScreenTimeReducer()
    got = replay(r, [
        ("open", 0, "0x1", "kitty"), ("open", 0, "0x2", "kitty"), ("focus", 0, "0x1"),
        ("close", 30, "0x1"), ("focus", 30, "0x2"), ("flush", 90),
    ])
    assert got == [("kitty", 0, 90)]


def test_idle_backdates_the_quiet_stretch_and_a_watched_video_keeps_its_time():
    r = ScreenTimeReducer()
    got = replay(r, [
        ("open", 0, "0x1", "code"), ("focus", 0, "0x1"),
        ("gate", 600, "idle", True, 300), ("gate", 900, "idle", False), ("flush", 960),
    ])
    assert got == [("code", 0, 300), ("code", 900, 960)]

    r = ScreenTimeReducer()
    r.watching_app = "zen"
    got = replay(r, [
        ("open", 0, "0x1", "code"), ("focus", 0, "0x1"),
        ("gate", 600, "idle", True, 300), ("beat", 900), ("watch", 1500, None), ("gate", 1800, "idle", False), ("flush", 1860),
    ])
    assert got == [("code", 0, 300), ("zen", 300, 1500), ("code", 1800, 1860)]


def test_an_idle_lock_takes_back_the_quiet_stretch_before_it_whichever_flag_lands_first():
    r = ScreenTimeReducer()
    got = replay(r, [("open", 0, "0x1", "code"), ("focus", 0, "0x1"),
                     ("gate", 400, "locked", True, 180), ("gate", 401, "idle", True, 180), ("flush", 500)])
    assert got == [("code", 0, 220)]
    r = ScreenTimeReducer()
    got = replay(r, [("open", 0, "0x1", "code"), ("focus", 0, "0x1"),
                     ("gate", 400, "idle", True, 180), ("gate", 401, "locked", True, 180), ("flush", 500)])
    assert got == [("code", 0, 220)]


def test_watching_the_focused_app_is_one_unbroken_span():
    r = ScreenTimeReducer()
    r.watching_app = "mpv"
    got = replay(r, [("open", 0, "0x1", "mpv"), ("focus", 0, "0x1"), ("gate", 600, "idle", True, 300), ("flush", 3600)])
    assert got == [("mpv", 0, 3600)]


def test_lock_display_off_and_sleep_end_spans_and_a_pending_switch_settles_first():
    r = ScreenTimeReducer()
    got = replay(r, [
        ("open", 0, "0x1", "zen"), ("open", 0, "0x2", "kitty"), ("focus", 0, "0x1"),
        ("focus", 100, "0x2"), ("gate", 110, "locked", True), ("gate", 200, "locked", False),
        ("gate", 300, "display_off", True), ("gate", 400, "display_off", False),
        ("focus", 500, "0x1"), ("gate", 501, "locked", True),
        ("flush", 600),
    ])
    assert got == [("zen", 0, 100), ("kitty", 100, 110), ("kitty", 200, 300), ("kitty", 400, 501)]

    r = ScreenTimeReducer()
    r.open_window("0x1", "kitty", 0, 0, 0)
    r.focus_window("0x1", None, 0, 0, 0)
    r.set_agent_active(True, 0, ["claudeAgent_2"])
    closed, _ = r.prepare_for_sleep(True, 100 * S, 100 * S, 100 * S)
    assert spans(closed) == [("kitty", 0, 100)]
    agent = [(a.provider, a.start_us // S, a.end_us // S) for a in r.drain_agent_spans()]
    assert agent == [("claude", 0, 100)] and not r._agent_providers
    states = {(x.state, x.start_us // S, x.end_us // S) for x in r.drain_state_spans()}
    assert ("agent", 0, 100) in states and ("active", 0, 100) in states


def test_rejudge_segments_matches_the_live_rules():
    segs = [
        (0, 60 * S, "zen", "focus"),
        (60 * S, 61 * S, "com.t3tools.t3code", "focus"),
        (61 * S, 90 * S, "zen", "empty_focus"),
        (int(90.3 * S), 120 * S, "zen", "focus"),
        (120 * S, 125 * S, "hyprland-dialog", "focus"),
        (125 * S, 200 * S, "kitty", "idle"),
        (500 * S, 502 * S, "xdg-desktop-portal-gtk", "focus"),
        (502 * S, 503 * S, "com.gabm.satty", "window_closed"),
        (503 * S, 600 * S, "kitty", "done"),
    ]
    assert rejudge_segments(segs) == [
        (0, 125 * S, "zen", "focus"),
        (125 * S, 200 * S, "kitty", "idle"),
        (502 * S, 503 * S, "com.gabm.satty", "window_closed"),
        (503 * S, 600 * S, "kitty", "done"),
    ]


def _epoch_at(store, local_iso, zone=IST, mono=0):
    t0 = dt.datetime.fromisoformat(local_iso).replace(tzinfo=ZoneInfo(zone))
    anchor = int(t0.astimezone(dt.timezone.utc).timestamp() * S)
    return store.start_epoch("boot", mono, anchor, zone), anchor


def test_calcutta_midnight_split_live_open_span_and_no_double_count_at_flush(tmp_path):
    store = ScreenTimeStore(tmp_path / "st.db")
    try:
        epoch, _ = _epoch_at(store, "2026-12-04T23:50:00")
        r = ScreenTimeReducer()
        r.open_window("0x1", "kitty", 0, 0, 0)
        r.focus_window("0x1", None, 0, 0, 0)
        r.heartbeat(30 * 60 * S)
        store.commit_batch(epoch, [], [], r.open_span)
        d1 = store.day_summary(dt.date(2026, 12, 4), IST)
        d2 = store.day_summary(dt.date(2026, 12, 5), IST)
        assert d1["total_seconds"] == 600.0 and d2["total_seconds"] == 1200.0
        assert d1["hours"][-1]["seconds"] == 600.0 and d2["hours"][0]["seconds"] == 1200.0

        closed = r.flush(30 * 60 * S)
        store.commit_batch(epoch, closed, [], r.open_span)
        assert store.day_summary(dt.date(2026, 12, 4), IST)["total_seconds"] == 600.0
        assert store.day_summary(dt.date(2026, 12, 5), IST)["total_seconds"] == 1200.0
        assert store.conn.execute("SELECT COUNT(*) FROM open_span").fetchone()[0] == 0
    finally:
        store.close()


def test_week_average_says_which_days_it_divides_by(tmp_path):
    store = ScreenTimeStore(tmp_path / "st.db")
    try:
        for i, day in enumerate(("2026-12-02", "2026-12-03", "2026-12-05")):
            epoch, _ = _epoch_at(store, f"{day}T10:00:00", mono=i * 10**12)
            store.commit_batch(epoch, [_seg("kitty", i * 10**12, i * 10**12 + (i + 1) * 3600 * S)], [], None)
        w = store.week_summary(dt.date(2026, 12, 5), IST, today=dt.date(2026, 12, 5))
        assert w["recorded_days"] == 3 and w["average_days"] == 2 and not w["average_includes_today"]
        assert w["daily_average_seconds"] == 5400.0
        w = store.week_summary(dt.date(2026, 12, 5), IST, today=dt.date(2026, 12, 9))
        assert w["average_days"] == 3 and w["daily_average_seconds"] == 7200.0
    finally:
        store.close()


def _seg(key, start, end, reason="focus"):
    from lib.screentime.reducer import ClosedSegment
    return ClosedSegment(key, start, end, reason)


def test_work_share_ignores_unknown_apps_and_deep_blocks_survive_short_lookups(tmp_path):
    store = ScreenTimeStore(tmp_path / "st.db", desktop_dirs=[])
    try:
        epoch, _ = _epoch_at(store, "2026-12-04T09:00:00")
        m = 60 * S
        store.commit_batch(epoch, [
            _seg("code", 0, 15 * m),
            _seg("zen", 15 * m, 16 * m),
            _seg("kitty", 16 * m, 30 * m),
            _seg("something-unknown", 30 * m, 40 * m),
            _seg("discord", 40 * m, 50 * m),
        ], [], None)
        f = store.day_summary(dt.date(2026, 12, 4), IST)["focus"]
        assert f["known_seconds"] == 2400.0 and f["productive_seconds"] == 1740.0
        assert f["score"] == 72
        assert f["deep_blocks"] == 1 and f["deep_seconds"] == 1740.0
        assert f["longest_app"] == "VS Code" and f["longest_seconds"] == 900.0
    finally:
        store.close()


def _old_db(path):
    apps = path.parent / "applications"
    apps.mkdir()
    (apps / "chatgpt.desktop").write_text("[Desktop Entry]\nName=ChatGPT\nCategories=Utility;\n")
    store = ScreenTimeStore(path, desktop_dirs=[apps])
    epoch, anchor = _epoch_at(store, "2026-12-04T10:00:00")
    raw = [
        ("zen", 0, 60), ("com.t3tools.t3code", 60, 61), ("zen", 61, 120),
        ("hyprland-dialog", 120, 125), ("float-term-test", 125, 200),
        ("chrome-127.0.0.1__-default", 300, 400), ("org.telegram", 400, 410),
    ]
    store.commit_batch(epoch, [_seg(k, a * S, b * S) for k, a, b in raw], [], None)
    store.conn.execute("UPDATE app SET category = 'uncategorized' WHERE key LIKE 'chrome-%'")
    store.conn.execute("INSERT INTO app(key, category) VALUES ('chatgpt', 'utilities')")
    for prov, used in (("claudeagent_2", 2400), ("claude", 1800), ("acpregistry_devin", 600)):
        store.conn.execute(
            "INSERT INTO agent_rollup(zone, grain, bucket_utc_us, provider, used_us) VALUES (?, 'hour', ?, ?, ?)",
            (IST, anchor, prov, used * S),
        )
        store.conn.execute(
            "INSERT INTO agent_rollup(zone, grain, bucket_utc_us, provider, used_us) VALUES (?, 'day', ?, ?, ?)",
            (IST, anchor - 10 * 3600 * S, prov, used * S),
        )
    store.conn.execute("PRAGMA user_version = 0")
    return store


def test_migration_rejudges_history_merges_providers_and_runs_once(tmp_path):
    store = _old_db(tmp_path / "st.db")
    try:
        before = store.day_summary(dt.date(2026, 12, 4), IST)
        assert {a["key"] for a in before["apps"]} >= {"hyprland-dialog", "com.t3tools.t3code"}
        assert store.migrate({}) is True and store.schema_version() == SCHEMA_VERSION
        after = store.day_summary(dt.date(2026, 12, 4), IST)
        got = {a["key"]: (a["seconds"], a["category"]) for a in after["apps"]}
        assert got == {
            "zen": (125.0, "browsing"),
            "kitty": (75.0, "development"),
            "chrome-127.0.0.1__-default": (100.0, "development"),
            "telegram-desktop": (10.0, "communication"),
        }
        assert {a["provider"]: a["seconds"] for a in after["agents"]} == {"claude": 3600.0, "devin": 600.0}
        assert store.conn.execute("SELECT category FROM app WHERE key = 'chatgpt'").fetchone()[0] == "development"
        assert store.migrate({}) is False
        assert store.day_summary(dt.date(2026, 12, 4), IST)["apps"] == after["apps"]
    finally:
        store.close()


def test_migration_keeps_rollups_older_than_the_retained_segments(tmp_path):
    store = ScreenTimeStore(tmp_path / "st.db", desktop_dirs=[])
    try:
        old_epoch, _ = _epoch_at(store, "2026-08-01T10:00:00")
        store.commit_batch(old_epoch, [_seg("kitty", 0, 3600 * S)], [], None)
        store.conn.execute("DELETE FROM segment")
        epoch, _ = _epoch_at(store, "2026-12-04T10:00:00", mono=10**13)
        store.commit_batch(epoch, [_seg("zen", 10**13, 10**13 + 60 * S)], [], None)
        store.conn.execute("PRAGMA user_version = 0")
        store.migrate({})
        assert store.day_summary(dt.date(2026, 8, 1), IST)["total_seconds"] == 3600.0
        assert store.day_summary(dt.date(2026, 12, 4), IST)["total_seconds"] == 60.0
    finally:
        store.close()


def test_hook_agents_count_only_while_fresh_and_alive():
    now = 1_000_000.0
    doc = {"agents": [
        {"agent": "cursor", "state": "working", "updated_at": now - 30},
        {"agent": "devin", "state": "working", "updated_at": now - 11 * 60},
        {"agent": "claude", "state": "done", "updated_at": now - 5},
        {"agent": "codex", "state": "working", "updated_at": now - 5, "pid": 2_000_000_000, "pid_start": 1},
    ]}
    assert agents.hook_providers(doc, now, agents.HOOK_QUIET_S) == {"cursor"}


def _t3_db(folder, rows, pid):
    folder.mkdir(parents=True, exist_ok=True)
    (folder / "server-runtime.json").write_text(json.dumps({"pid": pid}))
    conn = sqlite3.connect(folder / "statev2.sqlite")
    conn.executescript("""
        CREATE TABLE orchestration_v2_projection_runs (run_id TEXT PRIMARY KEY, thread_id TEXT, provider TEXT,
          status TEXT, requested_at TEXT, completed_at TEXT, payload_json TEXT);
        CREATE TABLE orchestration_v2_projection_turn_items (turn_item_id TEXT PRIMARY KEY, thread_id TEXT, run_id TEXT,
          type TEXT, status TEXT, updated_at TEXT, payload_json TEXT);
    """)
    for run_id, provider, status, started, items in rows:
        conn.execute("INSERT INTO orchestration_v2_projection_runs VALUES (?, 't', ?, ?, ?, NULL, ?)",
                     (run_id, provider, status, started, json.dumps({"startedAt": started})))
        for i, (typ, st, at, tool) in enumerate(items):
            conn.execute("INSERT INTO orchestration_v2_projection_turn_items VALUES (?, 't', ?, ?, ?, ?, ?)",
                         (f"{run_id}-{i}", run_id, typ, st, at, json.dumps({"toolName": tool} if tool else {})))
    conn.commit()
    conn.close()


def _iso(ts):
    return dt.datetime.fromtimestamp(ts, tz=dt.timezone.utc).strftime("%Y-%m-%dT%H:%M:%S.000Z")


def test_t3_runs_count_while_active_not_when_stale_waiting_or_the_server_is_gone(tmp_path):
    now = time.time()
    rows = [
        ("busy", "claudeAgent_2", "running", _iso(now - 3600), [("command_execution", "running", _iso(now - 20), None)]),
        ("stale", "codex", "running", _iso(now - 7200), [("reasoning", "completed", _iso(now - 1800), None)]),
        ("parent", "kiro_2", "running", _iso(now - 60), [("dynamic_tool", "running", _iso(now - 50), "mcp__t3__t3_thread_wait")]),
        ("done", "grok", "completed", _iso(now - 60), []),
    ]
    _t3_db(tmp_path / "t3", rows, os.getpid())
    assert agents.t3_providers(tmp_path / "t3", now) == {"claude"}
    _t3_db(tmp_path / "gone", rows, 2_000_000_000)
    assert agents.t3_providers(tmp_path / "gone", now) == set()
    assert agents.working_providers(tmp_path / "state", tmp_path / "t3", now) == ["claude"]


def test_idle_flag_carries_a_clean_watching_class(tmp_path):
    env = {"PATH": "/usr/bin:/bin", "HOME": str(tmp_path), "XDG_STATE_HOME": str(tmp_path / "state"),
           "XDG_CONFIG_HOME": str(tmp_path / "cfg"), "TZ": "UTC"}
    flag = tmp_path / "state/kuwai/screentime.idle"
    run = lambda *a: subprocess.run([sys.executable, str(ROOT / "bin/kuwai-screentime"), *a], env=env, capture_output=True, text=True)
    assert run("idle", "on", "--backdate", "300", "--watching", "zen").returncode == 0
    assert flag.read_text() == "300 zen\n"
    assert run("idle", "on", "--backdate", "0", "--watching", "zen; rm -rf ~").returncode == 0
    assert flag.read_text() == "idle\n"
    assert run("idle", "off").returncode == 0 and not flag.exists()
    lock = tmp_path / "state/kuwai/screentime.locked"
    assert run("lock", "on", "--backdate", "180").returncode == 0 and lock.read_text() == "180\n"
    assert run("lock", "on").returncode == 0 and lock.read_text() == "locked\n"
    assert run("lock", "off").returncode == 0 and not lock.exists()


def _fake_bin(folder):
    folder.mkdir(parents=True, exist_ok=True)
    scripts = {
        "hyprctl": """#!/bin/sh
case "$1" in
  clients) echo '[{"address":"0x1","class":"code","initialClass":"code"}]' ;;
  activewindow) echo '{"address":"0x1","class":"code"}' ;;
  monitors) echo '[{"name":"DP-1","dpmsStatus":true}]' ;;
  *) echo '{}' ;;
esac
""",
        "setpriv": "#!/bin/sh\nexec sleep 60\n",
        "loginctl": "#!/bin/sh\nexit 1\n",
        "busctl": "#!/bin/sh\nexit 1\n",
        "gdbus": "#!/bin/sh\nexec sleep 60\n",
        "notify-send": "#!/bin/sh\nexit 0\n",
    }
    for name, body in scripts.items():
        (folder / name).write_text(body)
        (folder / name).chmod(0o755)


def test_recorder_gives_a_watched_videos_time_to_the_player(tmp_path):
    import socket
    runtime = tmp_path / "r"
    sock_dir = runtime / "hypr" / "sig"
    sock_dir.mkdir(parents=True)
    server = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
    server.bind(str(sock_dir / ".socket2.sock"))
    server.listen(1)
    _fake_bin(tmp_path / "bin")
    state = tmp_path / "state"
    env = {
        "PATH": f"{tmp_path / 'bin'}:/usr/bin:/bin", "HOME": str(tmp_path), "TZ": "UTC",
        "XDG_STATE_HOME": str(state), "XDG_CONFIG_HOME": str(tmp_path / "cfg"), "XDG_RUNTIME_DIR": str(runtime),
        "XDG_SESSION_ID": "", "HYPRLAND_INSTANCE_SIGNATURE": "sig", "T3_USERDATA": str(tmp_path / "t3"),
    }
    db = tmp_path / "st.db"
    proc = subprocess.Popen([sys.executable, str(ROOT / "bin/kuwai-screentime"), "--db", str(db), "watch"], env=env)
    try:
        server.settimeout(10)
        conn, _ = server.accept()
        time.sleep(1.5)
        flag = state / "kuwai" / "screentime.idle"
        flag.write_text("0 mpv\n")
        conn.sendall(b"workspace>>1\n")
        time.sleep(4.0)
        conn.sendall(b"workspace>>1\n")
        time.sleep(0.5)
        proc.terminate()
        conn.sendall(b"workspace>>1\n")
    finally:
        proc.terminate()
        proc.wait(timeout=10)
        server.close()
    store = ScreenTimeStore(db)
    try:
        rows = store.conn.execute(
            "SELECT a.key, s.end_reason FROM segment s JOIN app a ON a.id = s.app_id ORDER BY s.start_us"
        ).fetchall()
    finally:
        store.close()
    assert [k for k, _ in rows] == ["code", "mpv"], rows


def _recorder():
    loader = importlib.machinery.SourceFileLoader("screentime_cli", str(ROOT / "bin/kuwai-screentime"))
    mod = importlib.util.module_from_spec(importlib.util.spec_from_loader(loader.name, loader))
    loader.exec_module(mod)
    return mod


def test_the_recorder_sleeps_until_something_is_due():
    rec = _recorder()
    assert rec.sleep_for(10_000_000, [25_000_000, 40_000_000], True) == 15.0
    assert rec.sleep_for(10_000_000, [25_000_000, 40_000_000], False) == 5.0
    assert rec.sleep_for(30_000_000, [25_000_000], True) == 0.05


def test_a_flag_that_changes_wakes_the_recorder(tmp_path):
    rec = _recorder()
    fd = rec.watch_flags(tmp_path)
    try:
        assert not select.select([fd], [], [], 0)[0]
        for change in (lambda: (tmp_path / "screentime.idle").write_text("0 mpv\n"), lambda: (tmp_path / "screentime.idle").unlink()):
            change()
            assert select.select([fd], [], [], 2)[0]
            rec.drain(fd)
            assert not select.select([fd], [], [], 0)[0]
    finally:
        os.close(fd)
    assert rec.watch_flags(tmp_path / "missing") is None


def test_idle_t3_snapshot_expires_and_sees_uncheckpointed_changes(tmp_path):
    now = time.time()
    _t3_db(tmp_path, [("busy", "codex", "running", _iso(now), [])], os.getpid())
    writer = sqlite3.connect(tmp_path / "statev2.sqlite")
    try:
        writer.execute("PRAGMA journal_mode=WAL")
        writer.execute("PRAGMA wal_autocheckpoint=0")
        assert agents.t3_providers(tmp_path, now) == {"codex"}
        assert agents.t3_providers(tmp_path, now + agents.T3_QUIET_S + 5) == set()
        for status in ("completed", "running", "completed"):
            writer.execute("update orchestration_v2_projection_runs set status=?", (status,))
            writer.commit()
            assert agents.t3_providers(tmp_path, now) == ({"codex"} if status == "running" else set())
    finally:
        writer.close()
