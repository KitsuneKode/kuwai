"""Unit tests for kuwai's Screen Time reducer, SQLite WAL store, DST/sleep boundaries, and CLI."""
import datetime as dt
import json
import os
import subprocess
import sys
from pathlib import Path
from zoneinfo import ZoneInfo

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))

from lib.screentime.identity import canonical_key, category_for
from lib.screentime.reducer import ScreenTimeReducer
from lib.screentime.store import ScreenTimeStore


def test_reducer_coalesces_same_app_handles_pending_open_and_counts_real_switches():
    r = ScreenTimeReducer()
    c, g = r.focus_window("0x10", None, 1_000_000, 100_000_000, 1_000_000)
    assert c == [] and r.open_span is None

    c, g = r.open_window("0x10", "kitty", 2_000_000, 101_000_000, 2_000_000)
    assert c == [] and r.open_span.app_key == "kitty" and r.open_span.start_us == 2_000_000

    r.open_window("0x11", "kitty", 5_000_000, 104_000_000, 5_000_000)
    c, g = r.focus_window("0x11", None, 6_000_000, 105_000_000, 6_000_000)
    assert c == [] and r.open_span.start_us == 2_000_000

    r.open_window("0x20", "google-chrome", 10_000_000, 109_000_000, 10_000_000)
    c, g = r.focus_window("0x20", None, 10_000_000, 109_000_000, 10_000_000)
    assert c == [] and r.open_span.app_key == "kitty"

    c, g = r.focus_window("0x11", None, 11_000_000, 110_000_000, 11_000_000)
    assert c == [] and r.open_span.app_key == "kitty" and r.candidate is None and r.switch_count == 0

    c, g = r.focus_window("0x20", None, 16_000_000, 115_000_000, 16_000_000)
    assert c == []
    c = r.flush(22_000_000)
    assert [(x.app_key, x.start_us, x.end_us) for x in c] == [("kitty", 2_000_000, 16_000_000), ("google-chrome", 16_000_000, 22_000_000)]
    assert r.switch_count == 1


def test_reducer_closes_on_sleep_lock_idle_and_detects_unobserved_sleep_jump():
    r = ScreenTimeReducer()
    r.open_window("0x1", "code", 10_000_000, 1_000_000_000, 10_000_000)
    r.focus_window("0x1", None, 10_000_000, 1_000_000_000, 10_000_000)

    c, g = r.prepare_for_sleep(True, 20_000_000, 1_010_000_000, 20_000_000)
    assert len(c) == 1 and c[0].end_reason == "sleep" and c[0].end_us == 20_000_000 and r.open_span is None

    c, g = r.prepare_for_sleep(False, 21_000_000, 4_611_000_000, 3_621_000_000)
    assert c == [] and g == [] and r.open_span.start_us == 21_000_000

    r.heartbeat(31_000_000, 4_621_000_000, 3_631_000_000)
    c, g = r.heartbeat(32_000_000, 8_222_000_000, 7_232_000_000)
    assert len(c) == 1 and c[0].end_reason == "unobserved_sleep" and c[0].end_us == 31_000_000
    assert len(g) == 1 and g[0].reason == "unobserved_sleep"


def test_store_splits_midnight_and_dst_recovers_crash_and_regroups_categories(tmp_path):
    db = tmp_path / "screentime.db"
    store = ScreenTimeStore(db)
    try:
        assert oct(db.stat().st_mode & 0o777) == "0o600"
        tz = ZoneInfo("America/New_York")
        t0 = dt.datetime(2026, 11, 1, 0, 30, 0, tzinfo=tz)
        anchor_utc = int(t0.astimezone(dt.timezone.utc).timestamp() * 1_000_000)
        epoch = store.start_epoch("boot-1", 0, anchor_utc, "America/New_York")

        r = ScreenTimeReducer()
        r.open_window("0x1", "kitty", 0, anchor_utc, 0)
        r.focus_window("0x1", None, 0, anchor_utc, 0)
        closed = r.flush(3 * 3_600_000_000, "done")
        store.commit_batch(epoch, closed, [], None)

        day = store.day_summary(dt.date(2026, 11, 1), "America/New_York")
        assert len(day["hours"]) == 25
        assert day["total_seconds"] == 10800.0
        assert day["apps"][0]["key"] == "kitty" and day["apps"][0]["category"] == "development"

        store.set_category("kitty", "engineering")
        day2 = store.day_summary(dt.date(2026, 11, 1), "America/New_York")
        assert "engineering" in day2["categories"]

        r2 = ScreenTimeReducer()
        r2.open_window("0x2", "zen", 11_000_000_000, anchor_utc + 11_000_000_000, 11_000_000_000)
        r2.focus_window("0x2", None, 11_000_000_000, anchor_utc + 11_000_000_000, 11_000_000_000)
        r2.heartbeat(11_060_000_000, anchor_utc + 11_060_000_000, 11_060_000_000)
        store.commit_batch(epoch, [], [], r2.open_span)
        assert store.recover_open_span(anchor_utc + 11_120_000_000) is True
        day3 = store.day_summary(dt.date(2026, 11, 1), "America/New_York")
        assert day3["total_seconds"] == 10860.0
        assert len(day3["gaps"]) == 1 and day3["gaps"][0]["reason"] == "restart_or_crash"
    finally:
        store.close()


def test_cli_reports_json_and_category_mapping_never_needs_titles(tmp_path):
    assert canonical_key("Com.T3Tools.T3Code.desktop") == "com.t3tools.t3code"
    assert category_for("com.t3tools.t3code") == "development"
    assert category_for("steam_app_730") == "gaming"

    env = dict(os.environ, XDG_STATE_HOME=str(tmp_path / "state"), XDG_CONFIG_HOME=str(tmp_path / "cfg"), TZ="UTC")
    db = tmp_path / "st.db"
    res = subprocess.run([str(ROOT / "bin/kuwai-screentime"), "--db", str(db), "today", "--json"], env=env, capture_output=True, text=True)
    assert res.returncode == 0, res.stderr
    data = json.loads(res.stdout)
    assert data["total_seconds"] == 0.0 and data["apps"] == []
    assert subprocess.run([str(ROOT / "bin/kuwai-screentime"), "--db", str(db), "pause"], env=env).returncode == 0
    st = json.loads(subprocess.run([str(ROOT / "bin/kuwai-screentime"), "--db", str(db), "status", "--json"], env=env, capture_output=True, text=True).stdout)
    assert st["paused"] is True
    assert subprocess.run([str(ROOT / "bin/kuwai-screentime"), "--db", str(db), "resume"], env=env).returncode == 0


def test_presence_states_agent_time_pickups_limits_and_app_drilldown(tmp_path):
    db = tmp_path / "full.db"
    store = ScreenTimeStore(db)
    try:
        tz = ZoneInfo("UTC")
        t0 = dt.datetime(2026, 12, 1, 10, 0, 0, tzinfo=tz)
        anchor_utc = int(t0.astimezone(dt.timezone.utc).timestamp() * 1_000_000)
        epoch = store.start_epoch("boot-2", 0, anchor_utc, "UTC")

        r = ScreenTimeReducer()
        r.open_window("0x1", "kitty", 0, anchor_utc, 0)
        r.focus_window("0x1", None, 0, anchor_utc, 0)
        r.set_agent_active(True, 60_000_000)

        closed = []
        c, _ = r.set_gate("idle", True, 600_000_000, anchor_utc + 600_000_000, 600_000_000)
        closed.extend(c)
        c, _ = r.set_gate("idle", False, 900_000_000, anchor_utc + 900_000_000, 900_000_000)
        closed.extend(c)
        r.set_agent_active(False, 960_000_000)

        r.open_window("0x2", "google-chrome", 1_200_000_000, anchor_utc + 1_200_000_000, 1_200_000_000)
        c, _ = r.focus_window("0x2", None, 1_200_000_000, anchor_utc + 1_200_000_000, 1_200_000_000)
        closed.extend(c)
        c, _ = r.set_gate("locked", True, 1_500_000_000, anchor_utc + 1_500_000_000, 1_500_000_000)
        closed.extend(c)
        c, _ = r.set_gate("locked", False, 1_800_000_000, anchor_utc + 1_800_000_000, 1_800_000_000)
        closed.extend(c)
        closed.extend(r.flush(2_100_000_000, "done"))

        switches, pickups = r.drain_metrics()
        spans = r.drain_state_spans()
        assert pickups == 2
        assert switches >= 1
        store.commit_batch(epoch, closed, [], None, state_spans=spans, switches=switches, pickups=pickups, metric_utc_us=anchor_utc + 2_100_000_000)
        store.set_limit("kitty", 600)

        day = store.day_summary(dt.date(2026, 12, 1), "UTC")
        assert day["total_seconds"] == 1500.0
        assert day["states"]["idle"] == 300.0
        assert day["states"]["locked"] == 300.0
        assert day["states"]["agent"] == 900.0
        assert day["pickups"] == 2
        assert day["switches"] == switches
        kitty_row = next(a for a in day["apps"] if a["key"] == "kitty")
        assert kitty_row["seconds"] == 900.0
        assert kitty_row["limit_seconds"] == 600
        assert kitty_row["over_limit"] is True
        h10 = next(h for h in day["hours"] if h["hour"] == 10)
        assert h10["by_category"]["development"] == 900.0
        assert h10["by_category"]["browsing"] == 600.0
        assert h10["agent_seconds"] == 900.0

        app_info = store.app_summary("kitty", dt.date(2026, 12, 1), "UTC", days=7)
        assert app_info["today_seconds"] == 900.0
        assert app_info["week_seconds"] == 900.0
        assert app_info["limit_seconds"] == 600
        assert app_info["over_limit"] is True
        assert app_info["session_count"] == 2
        assert len(app_info["hours"]) == 24
        assert len(app_info["days"]) == 7

        week = store.week_summary(dt.date(2026, 12, 1), "UTC", days=7)
        assert week["states"]["agent"] == 900.0
        assert week["pickups"] == 2
        assert week["days"][-1]["agent_seconds"] == 900.0
        assert week["days"][-1]["by_category"]["development"] == 900.0
    finally:
        store.close()

    env = dict(os.environ, XDG_STATE_HOME=str(tmp_path / "state"), XDG_CONFIG_HOME=str(tmp_path / "cfg"), TZ="UTC")
    assert subprocess.run([str(ROOT / "bin/kuwai-screentime"), "--db", str(db), "limit", "google-chrome", "45m"], env=env).returncode == 0
    lims = json.loads(subprocess.run([str(ROOT / "bin/kuwai-screentime"), "--db", str(db), "limits", "--json"], env=env, capture_output=True, text=True).stdout)
    assert lims["google-chrome"] == 2700
    app_cli = json.loads(
        subprocess.run(
            [str(ROOT / "bin/kuwai-screentime"), "--db", str(db), "app", "kitty", "--date", "2026-12-01", "--json"],
            env=env, capture_output=True, text=True,
        ).stdout
    )
    assert app_cli["today_seconds"] == 900.0 and app_cli["limit_seconds"] == 600
    assert subprocess.run([str(ROOT / "bin/kuwai-screentime"), "--db", str(db), "limit", "google-chrome", "off"], env=env).returncode == 0
    lims2 = json.loads(subprocess.run([str(ROOT / "bin/kuwai-screentime"), "--db", str(db), "limits", "--json"], env=env, capture_output=True, text=True).stdout)
    assert "google-chrome" not in lims2


def test_focus_score_agent_providers_recategorize_and_export(tmp_path):
    db = tmp_path / "focus.db"
    store = ScreenTimeStore(db)
    try:
        tz = ZoneInfo("UTC")
        t0 = dt.datetime(2026, 12, 1, 9, 0, 0, tzinfo=tz)
        anchor_utc = int(t0.astimezone(dt.timezone.utc).timestamp() * 1_000_000)
        epoch = store.start_epoch("boot-3", 0, anchor_utc, "UTC")

        r = ScreenTimeReducer()
        r.open_window("0x1", "com.t3tools.t3code", 0, anchor_utc, 0)
        r.focus_window("0x1", None, 0, anchor_utc, 0)
        r.set_agent_active(True, 0, ["t3", "claude"])
        closed = r.flush(1_800_000_000, "done")
        r.set_agent_active(False, 1_800_000_000, [])
        store.commit_batch(
            epoch,
            closed,
            [],
            None,
            state_spans=r.drain_state_spans(),
            agent_spans=r.drain_agent_spans(),
        )

        day = store.day_summary(dt.date(2026, 12, 1), "UTC")
        assert day["focus"]["score"] == 100
        assert day["focus"]["deep_blocks"] == 1
        assert day["focus"]["longest_app"] == "T3 Code"
        assert day["focus"]["peak_hour"] == 9
        provs = {a["provider"]: a["seconds"] for a in day["agents"]}
        assert provs["t3"] == 1800.0 and provs["claude"] == 1800.0

        assert category_for("float-term") == "development"
        assert category_for("com.gabm.satty") == "design"
        assert canonical_key("float-term") == "kitty"
        assert canonical_key("drop-term") == "kitty"
        assert canonical_key("t3code-nightly") == "com.t3tools.t3code"
        store.conn.execute("INSERT INTO app(key, category) VALUES ('float-term', 'uncategorized')")
        assert store.merge_aliases() == 1
        assert store.conn.execute("SELECT 1 FROM app WHERE key = 'float-term'").fetchone() is None
        assert store.conn.execute("SELECT category FROM app WHERE key = 'kitty'").fetchone()[0] == "development"
    finally:
        store.close()


def test_store_reanchors_epoch_across_overnight_suspend(tmp_path):
    db = tmp_path / "suspend.db"
    store = ScreenTimeStore(db)
    try:
        tz = ZoneInfo("UTC")
        night = dt.datetime(2026, 12, 1, 23, 0, 0, tzinfo=tz)
        morning = dt.datetime(2026, 12, 2, 8, 0, 0, tzinfo=tz)
        night_utc = int(night.astimezone(dt.timezone.utc).timestamp() * 1_000_000)
        morning_utc = int(morning.astimezone(dt.timezone.utc).timestamp() * 1_000_000)

        ep1 = store.start_epoch("boot-s", 10_000_000, night_utc, "UTC")
        r = ScreenTimeReducer()
        r.open_window("0x1", "kitty", 10_000_000, night_utc, 10_000_000)
        r.focus_window("0x1", None, 10_000_000, night_utc, 10_000_000)
        c, g = r.prepare_for_sleep(True, 610_000_000, night_utc + 600_000_000, 610_000_000)
        store.commit_batch(ep1, c, g, None, state_spans=r.drain_state_spans())

        ep2 = store.start_epoch("boot-s", 615_000_000, morning_utc, "UTC")
        c, g = r.prepare_for_sleep(False, 615_000_000, morning_utc, 33_015_000_000)
        closed = r.flush(1_215_000_000, "done")
        store.commit_batch(ep2, closed, g, None, state_spans=r.drain_state_spans())

        d1 = store.day_summary(dt.date(2026, 12, 1), "UTC")
        d2 = store.day_summary(dt.date(2026, 12, 2), "UTC")
        assert d1["total_seconds"] == 600.0
        assert d2["total_seconds"] == 600.0
        assert next(h for h in d2["hours"] if h["hour"] == 8)["seconds"] == 600.0
    finally:
        store.close()

    env = dict(os.environ, XDG_STATE_HOME=str(tmp_path / "state"), XDG_CONFIG_HOME=str(tmp_path / "cfg"), TZ="UTC")
    csv_out = subprocess.run(
        [str(ROOT / "bin/kuwai-screentime"), "--db", str(db), "export", "--days", "7", "--format", "csv"],
        env=env, capture_output=True, text=True,
    )
    assert csv_out.returncode == 0
    assert "date,app_key,label,category,seconds" in csv_out.stdout


def test_idle_backdate_live_focus_and_recorded_days_average(tmp_path):
    db = tmp_path / "accuracy.db"
    store = ScreenTimeStore(db)
    try:
        tz = ZoneInfo("UTC")
        t0 = dt.datetime(2026, 12, 2, 10, 0, 0, tzinfo=tz)
        anchor_utc = int(t0.astimezone(dt.timezone.utc).timestamp() * 1_000_000)
        epoch = store.start_epoch("boot-acc", 0, anchor_utc, "UTC")

        r = ScreenTimeReducer()
        r.open_window("0x1", "kitty", 0, anchor_utc, 0)
        r.focus_window("0x1", None, 0, anchor_utc, 0)
        closed, _ = r.set_gate("idle", True, 300_000_000, anchor_utc + 300_000_000, 300_000_000, backdate_us=120_000_000)
        assert len(closed) == 1
        assert closed[0].end_us == 180_000_000
        store.commit_batch(epoch, closed, [], None, state_spans=r.drain_state_spans())

        r.set_gate("idle", False, 600_000_000, anchor_utc + 600_000_000, 600_000_000)
        r.heartbeat(1_500_000_000, anchor_utc + 1_500_000_000, 1_500_000_000)
        store.commit_batch(epoch, [], [], r.open_span, state_spans=r.drain_state_spans())

        day = store.day_summary(dt.date(2026, 12, 2), "UTC")
        assert day["total_seconds"] == 1080.0
        assert day["focus"]["longest_seconds"] == 900.0
        assert day["focus"]["longest_app"] == "Kitty"

        app = store.app_summary("kitty", dt.date(2026, 12, 2), "UTC", 7)
        assert len(app["today_sessions"]) == 2
        assert app["today_sessions"][0]["duration_s"] == 900.0
        assert app["daily_average_seconds"] == 1080.0

        week = store.week_summary(dt.date(2026, 12, 2), "UTC")
        assert week["recorded_days"] == 1
        assert week["daily_average_seconds"] == 1080.0
    finally:
        store.close()


def test_missed_suspend_reopens_span_and_store_preserves_parent_perms_and_dst(tmp_path):
    parent = tmp_path / "caller_owned"
    parent.mkdir(mode=0o755)
    os.chmod(parent, 0o755)
    db = parent / "st.db"
    store = ScreenTimeStore(db)
    try:
        assert (parent.stat().st_mode & 0o777) == 0o755

        tz_name = "Australia/Lord_Howe"
        tz = ZoneInfo(tz_name)
        t0 = dt.datetime(2026, 10, 4, 3, 0, 0, tzinfo=tz)
        anchor_utc = int(t0.astimezone(dt.timezone.utc).timestamp() * 1_000_000)
        epoch = store.start_epoch("boot-dst", 0, anchor_utc, tz_name)

        r = ScreenTimeReducer()
        r.open_window("0x1", "kitty", 0, anchor_utc, 0)
        r.focus_window("0x1", None, 0, anchor_utc, 0)
        r.heartbeat(3_600_000_000, anchor_utc + 3_600_000_000, 3_600_000_000)
        closed = r.flush(3_600_000_000, "done")
        assert store.commit_batch(epoch, closed, [], None) is True

        day = store.day_summary(dt.date(2026, 10, 4), tz_name)
        assert day["total_seconds"] == 3600.0
        assert sum(h["seconds"] for h in day["hours"]) == 3600.0
        app = store.app_summary("kitty", dt.date(2026, 10, 4), tz_name, 7)
        assert app["today_seconds"] == 3600.0

        r2 = ScreenTimeReducer()
        r2.open_window("0x2", "kitty", 10_000_000, anchor_utc, 10_000_000)
        r2.focus_window("0x2", None, 10_000_000, anchor_utc, 10_000_000)
        r2.heartbeat(70_000_000, anchor_utc + 60_000_000, 70_000_000)
        c_jump, g_jump = r2.heartbeat(100_000_000, anchor_utc + 900_000_000, 910_000_000)
        assert len(c_jump) == 1 and len(g_jump) == 1
        assert r2.open_span is not None and r2.open_span.app_key == "kitty"

        store.clear_all()
        assert store.commit_batch(epoch, [], [], None) is False
    finally:
        store.close()

    mem = ScreenTimeStore(":memory:")
    try:
        tz = ZoneInfo("UTC")
        anchor = int(dt.datetime(2026, 12, 2, 8, 0, 0, tzinfo=tz).timestamp() * 1_000_000)
        ep = mem.start_epoch("mem", 0, anchor, "UTC")
        segs = []
        r3 = ScreenTimeReducer()
        for i in range(25):
            st_us = i * 60_000_000
            r3.open_window(f"0x{i + 1}", "kitty", st_us, anchor + st_us, st_us)
            r3.focus_window(f"0x{i + 1}", None, st_us, anchor + st_us, st_us)
            segs.extend(r3.flush(st_us + 10_000_000, "next"))
        assert mem.commit_batch(ep, segs, [], None) is True
        app_mem = mem.app_summary("kitty", dt.date(2026, 12, 2), "UTC", 7)
        assert app_mem["session_count"] == 25
        assert len(app_mem["today_sessions"]) == 20
    finally:
        mem.close()


def _load_daemon():
    import importlib.machinery
    import importlib.util
    loader = importlib.machinery.SourceFileLoader("kuwai_screentime_daemon", str(ROOT / "bin/kuwai-screentime"))
    spec = importlib.util.spec_from_loader("kuwai_screentime_daemon", loader)
    mod = importlib.util.module_from_spec(spec)
    loader.exec_module(mod)
    return mod


def _replay_heartbeats_then_idle(store, epoch, r, *, idle_at_s, backdate_s, gate="idle"):
    for t in range(30, idle_at_s + 1, 30):
        mono = t * 1_000_000
        closed, _ = r.heartbeat(mono, None, mono)
        store.commit_batch(epoch, closed, [], r.open_span, state_spans=r.drain_state_spans(),
                           state_reclassifications=r.drain_state_reclassifications())
    mono = idle_at_s * 1_000_000 + 10_000_000
    closed, _ = r.set_gate(gate, True, mono, None, mono, backdate_us=backdate_s * 1_000_000)
    r.checkpoint_states(mono)
    store.commit_batch(epoch, closed, [], r.open_span, state_spans=r.drain_state_spans(),
                       state_reclassifications=r.drain_state_reclassifications())
    return mono


def test_backdated_idle_moves_checkpointed_active_time_out_of_active(tmp_path):
    store = ScreenTimeStore(tmp_path / "reclass.db")
    try:
        t0 = dt.datetime(2026, 12, 2, 10, 0, 0, tzinfo=dt.timezone.utc)
        anchor_utc = int(t0.timestamp() * 1_000_000)
        epoch = store.start_epoch("boot-rc", 0, anchor_utc, "UTC")
        r = ScreenTimeReducer()
        r.open_window("0x1", "kitty", 0, None, 0)
        r.focus_window("0x1", None, 0, None, 0)
        end = _replay_heartbeats_then_idle(store, epoch, r, idle_at_s=900, backdate_s=300)
        day = store.day_summary(dt.date(2026, 12, 2), "UTC")
        assert day["total_seconds"] == 610.0
        assert day["states"]["active"] == day["total_seconds"]
        assert day["states"]["idle"] == 300.0
        assert end == 910_000_000
        assert r.drain_state_reclassifications() == []
    finally:
        store.close()


def test_backdated_lock_reclassifies_to_locked_and_never_before_the_active_run(tmp_path):
    store = ScreenTimeStore(tmp_path / "reclass-lock.db")
    try:
        t0 = dt.datetime(2026, 12, 2, 10, 0, 0, tzinfo=dt.timezone.utc)
        anchor_utc = int(t0.timestamp() * 1_000_000)
        epoch = store.start_epoch("boot-rl", 0, anchor_utc, "UTC")
        r = ScreenTimeReducer()
        r.heartbeat(0, None, 0)
        r.open_window("0x1", "kitty", 0, None, 0)
        r.focus_window("0x1", None, 120_000_000, None, 120_000_000)
        r.heartbeat(120_000_000, None, 120_000_000)
        store.commit_batch(epoch, [], [], r.open_span, state_spans=r.drain_state_spans())
        _replay_heartbeats_then_idle(store, epoch, r, idle_at_s=240, backdate_s=600, gate="locked")
        day = store.day_summary(dt.date(2026, 12, 2), "UTC")
        assert day["states"]["active"] == day["total_seconds"] == 0.0
        assert day["states"]["locked"] == 130.0
    finally:
        store.close()


def test_reclassify_never_goes_below_zero_and_is_optional(tmp_path):
    from lib.screentime.reducer import StateReclassify
    store = ScreenTimeStore(tmp_path / "reclass-zero.db")
    try:
        t0 = dt.datetime(2026, 12, 2, 10, 0, 0, tzinfo=dt.timezone.utc)
        epoch = store.start_epoch("boot-z", 0, int(t0.timestamp() * 1_000_000), "UTC")
        assert store.commit_batch(epoch, [], [], None, state_reclassifications=[StateReclassify("active", "idle", 0, 60_000_000)])
        assert store.commit_batch(epoch, [], [], None)
        day = store.day_summary(dt.date(2026, 12, 2), "UTC")
        assert day["states"]["active"] == 0.0 and day["states"]["idle"] == 0.0
    finally:
        store.close()


def test_dpms_events_parse_v2_and_words():
    d = _load_daemon()
    assert d.parse_dpms_event("DP-1,0") == ("DP-1", False)
    assert d.parse_dpms_event("1,DP-1") == ("DP-1", True)
    assert d.parse_dpms_event("DP-1,false") == ("DP-1", False)
    assert d.parse_dpms_event("HDMI-A-1,true") == ("HDMI-A-1", True)
    assert d.parse_dpms_event("false,eDP-1") == ("eDP-1", False)
    assert d.parse_dpms_event("false") == ("", False)
    assert d.parse_dpms_event("1") == ("", True)
    assert d.parse_dpms_event("DP-1,maybe") is None
    assert d.parse_dpms_event("") is None


def test_stale_logind_idle_clears_when_the_shell_says_active():
    d = _load_daemon()
    assert d.settle_logind_flags(True, False, False, False, True, False) == (False, False)
    assert d.settle_logind_flags(False, False, True, False, True, True) == (True, False)
    assert d.settle_logind_flags(True, True, True, True, True, True) == (True, True)
    assert d.settle_logind_flags(False, True, False, False, True, False) == (True, False)


def test_focus_includes_every_span_overlapping_the_day():
    store = ScreenTimeStore(":memory:", desktop_dirs=[])
    try:
        db = store.conn
        db.execute("insert into app values(1,'kitty','development')")
        db.execute("insert into app values(2,'firefox','browser')")
        db.execute("insert into capture_epoch values(1,'boot',1000000,2000000,'UTC')")
        db.executemany("insert into segment values(1,?,?,?,'switch')",
                       [(1000000, 31000000, 1), (5000000, 15000000, 2), (11000000, 12000000, 2)])
        focus = store._focus_analytics(11000000, 26000000, 0, {}, [], zone_name="UTC")
        assert focus["longest_seconds"] == 15
    finally:
        store.close()


def test_range_query_includes_older_long_spans_once_and_obeys_endpoints():
    from lib.screentime.store import HOUR_US as hour, OVERLAPPING
    store = ScreenTimeStore(":memory:", desktop_dirs=[])
    try:
        db = store.conn
        db.execute("INSERT INTO app VALUES (1,'kitty','development')")
        db.execute("INSERT INTO capture_epoch VALUES (1,'boot',?,?,'UTC')", (hour, 2 * hour))
        spans = [(0, 6), (1, 4), (2, 3), (3, 6), (4, 5), (5, 6)]
        db.executemany("INSERT INTO segment VALUES (1,?,?,1,'switch')",
                       [(start * hour, end * hour) for start, end in spans])
        for start in (4 * hour, 5 * hour - 1, 5 * hour, 5 * hour + 1):
            end = start + hour
            got = db.execute(OVERLAPPING + "SELECT su, eu FROM spans ORDER BY su", (start, end)).fetchall()
            assert got == [((a + 1) * hour, (b + 1) * hour) for a, b in spans
                           if (a + 1) * hour < end and (b + 1) * hour > start]
    finally:
        store.close()


def _utc_us(y, mo, d, h=0, mi=0):
    return int(dt.datetime(y, mo, d, h, mi, tzinfo=dt.timezone.utc).timestamp() * 1_000_000)


def _record(store, epoch, anchor_utc, spans):
    from lib.screentime.reducer import ClosedSegment
    closed = [ClosedSegment(key, s - anchor_utc, e - anchor_utc, "switch") for key, s, e in spans]
    assert store.commit_batch(epoch, closed, [], None)


def test_today_compares_with_the_same_time_on_earlier_days_not_their_whole_day(tmp_path):
    store = ScreenTimeStore(tmp_path / "delta.db", desktop_dirs=[])
    try:
        anchor = _utc_us(2026, 12, 1)
        epoch = store.start_epoch("boot-delta", 0, anchor, "UTC")
        _record(store, epoch, anchor, [
            ("kitty", _utc_us(2026, 12, 1, 8), _utc_us(2026, 12, 1, 10)),
            ("kitty", _utc_us(2026, 12, 1, 20), _utc_us(2026, 12, 1, 22)),
            ("kitty", _utc_us(2026, 12, 2, 9), _utc_us(2026, 12, 2, 10)),
        ])
        early = store.day_summary(dt.date(2026, 12, 2), "UTC", now_utc_us=_utc_us(2026, 12, 2, 12))
        assert early["in_progress"] is True and early["delta_basis"] == "same_time"
        assert early["daily_average_seconds"] == 4 * 3600.0
        assert early["delta_vs_avg_pct"] == -50

        half = store.day_summary(dt.date(2026, 12, 2), "UTC", now_utc_us=_utc_us(2026, 12, 2, 9, 30))
        assert half["delta_vs_avg_pct"] == -33

        later = store.day_summary(dt.date(2026, 12, 2), "UTC", now_utc_us=_utc_us(2026, 12, 3, 1))
        assert later["in_progress"] is False and later["delta_basis"] == "full_day"
        assert later["delta_vs_avg_pct"] == -75

        dawn = store.day_summary(dt.date(2026, 12, 2), "UTC", now_utc_us=_utc_us(2026, 12, 2, 0, 30))
        assert dawn["delta_vs_avg_pct"] is None
    finally:
        store.close()


def test_apps_rank_by_time_then_name_and_drop_rows_that_round_to_nothing(tmp_path):
    store = ScreenTimeStore(tmp_path / "rank.db", desktop_dirs=[])
    try:
        anchor = _utc_us(2026, 12, 1)
        epoch = store.start_epoch("boot-rank", 0, anchor, "UTC")
        _record(store, epoch, anchor, [
            ("zed", _utc_us(2026, 12, 1, 9), _utc_us(2026, 12, 1, 9, 10)),
            ("kitty", _utc_us(2026, 12, 1, 9, 10), _utc_us(2026, 12, 1, 9, 20)),
            ("firefox", _utc_us(2026, 12, 1, 9, 20), _utc_us(2026, 12, 1, 9, 50)),
            ("blender", _utc_us(2026, 12, 1, 9, 50), _utc_us(2026, 12, 1, 10)),
        ])
        store.conn.execute(
            "INSERT INTO app_rollup VALUES ('UTC', 'hour', ?, (SELECT id FROM app WHERE key = 'kitty'), 0)",
            (_utc_us(2026, 12, 1, 11),),
        )
        store.ensure_app("ghost")
        store.conn.execute(
            "INSERT INTO app_rollup VALUES ('UTC', 'hour', ?, (SELECT id FROM app WHERE key = 'ghost'), 20000)",
            (_utc_us(2026, 12, 1, 11),),
        )
        day = store.day_summary(dt.date(2026, 12, 1), "UTC", now_utc_us=_utc_us(2026, 12, 2, 12))
        assert [a["key"] for a in day["apps"]] == ["firefox", "blender", "kitty", "zed"]
        assert day["total_seconds"] == 3600.0
        week = store.week_summary(dt.date(2026, 12, 1), "UTC", days=7, today=dt.date(2026, 12, 2))
        assert [a["key"] for a in week["apps"]] == ["firefox", "blender", "kitty", "zed"]
    finally:
        store.close()


def test_cli_today_reports_its_comparison_basis(tmp_path):
    env = {"PATH": os.environ.get("PATH", "/usr/bin:/bin"), "HOME": str(tmp_path), "XDG_STATE_HOME": str(tmp_path / "state"),
           "XDG_CONFIG_HOME": str(tmp_path / "config"), "TZ": "UTC"}
    out = subprocess.run(
        [sys.executable, str(ROOT / "bin" / "kuwai-screentime"), "--db", str(tmp_path / "cli.db"), "today", "--date", "2026-12-01", "--json"],
        capture_output=True, text=True, env=env, timeout=30, check=True,
    )
    day = json.loads(out.stdout)
    assert day["delta_basis"] == "full_day" and day["in_progress"] is False and day["apps"] == []


def test_comparison_uses_actual_spans_before_partial_hour_and_the_selected_zone(tmp_path):
    store = ScreenTimeStore(tmp_path / "cutoff.db", desktop_dirs=[])
    try:
        anchor = _utc_us(2026, 12, 1)
        epoch = store.start_epoch("boot-cutoff", 0, anchor, "UTC")
        _record(store, epoch, anchor, [
            ("kitty", _utc_us(2026, 12, 1, 9), _utc_us(2026, 12, 1, 9, 10)),
            ("kitty", _utc_us(2026, 12, 1, 9, 50), _utc_us(2026, 12, 1, 10)),
            ("kitty", _utc_us(2026, 12, 2, 9), _utc_us(2026, 12, 2, 9, 10)),
        ])
        other = store.start_epoch("boot-travel", 0, anchor, "Asia/Kolkata")
        _record(store, other, anchor, [
            ("kitty", _utc_us(2026, 12, 2, 8), _utc_us(2026, 12, 2, 9)),
        ])
        d = dt.date(2026, 12, 2)
        day = store.day_summary(d, "UTC", now_utc_us=_utc_us(2026, 12, 2, 9, 15))
        assert day["delta_vs_avg_pct"] == 0
        assert day["total_seconds"] == 600
        assert store.app_summary("kitty", d, "UTC")["session_count"] == 1
    finally:
        store.close()
