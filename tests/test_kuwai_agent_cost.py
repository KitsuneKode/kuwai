import json
import os
import sqlite3
import subprocess
from pathlib import Path

import pytest

BIN = Path(__file__).resolve().parents[1] / "bin/kuwai-agent-cost"
NOW = 1795348800000


def run(home, *args, **extra):
    env = {"PATH": os.environ["PATH"], "HOME": str(home), "KUWAI_NOW_MS": str(NOW),
           "T3_USERDATA": str(home), "KUWAI_AGENT_COST_FEED": str(home / "feed.json"), **extra}
    return json.loads(subprocess.check_output([BIN, *args], env=env, timeout=10))


def feed(home, **fields):
    row = {"cost": 3.25, "tokens": 500}
    doc = {"v": 1, "available": True, "ts": NOW - 900000, "threads": {"a": row, "b": row}, "today": row, **fields}
    (home / "feed.json").write_text(json.dumps(doc))


def database(home):
    with sqlite3.connect(home / "statev2.sqlite") as db:
        db.executescript("""
        CREATE TABLE orchestration_v2_projection_runs(payload_json);
        CREATE TABLE orchestration_v2_projection_provider_turns(thread_id,started_at,run_attempt_id,payload_json);
        """)


def test_feed_age_and_selection(tmp_path):
    feed(tmp_path)
    result = run(tmp_path, "--feed-only", "a")
    assert result["available"] and not result["stale"] and result["ageMs"] == 900000
    assert list(result["threads"]) == ["a"]
    assert run(tmp_path, KUWAI_AGENT_COST_MAX_AGE_MS="1000")["stale"]
    feed(tmp_path, maxAgeMs=500)
    assert run(tmp_path)["stale"]
    feed(tmp_path, generatedAt="2026-11-22T12:00:00.000Z")
    assert run(tmp_path)["ageMs"] == 0


def test_stale_or_unavailable_feed_never_falls_back(tmp_path):
    database(tmp_path)
    feed(tmp_path, generatedAt=NOW - 900001)
    result = run(tmp_path)
    assert result["stale"] and result["ageMs"] == 900001
    assert not result["available"] and result["source"] == "feed"
    feed(tmp_path, available=False)
    assert not run(tmp_path)["available"]


@pytest.mark.parametrize("invalid", [{"ts": None}, {"ts": NOW + 1}, {"v": 2}, {"today": {"cost": "3", "tokens": 5}},
                                    {"threads": {"a": {"cost": -1, "tokens": 10}}},
                                    {"today": {"cost": 1, "tokens": -5}}, {"threads": {"a": {"cost": 2}}}])
def test_invalid_feed_cannot_enable_sqlite(tmp_path, invalid):
    database(tmp_path)
    feed(tmp_path, **invalid)
    assert run(tmp_path)["source"] == "none"
    (tmp_path / "feed.json").write_text("{")
    assert not run(tmp_path)["available"]


def test_sqlite_only_for_missing_feed_and_matching_schema(tmp_path):
    database(tmp_path)
    path = tmp_path / "statev2.sqlite"
    before = path.read_bytes()
    assert run(tmp_path)["source"] == "sqlite"
    assert path.read_bytes() == before
    assert run(tmp_path, "--feed-only")["source"] == "none"
    assert not run(tmp_path, KUWAI_AGENT_COST_FEED_ONLY="1")["available"]
    with sqlite3.connect(path) as db:
        db.execute("DROP TABLE orchestration_v2_projection_runs")
    assert not run(tmp_path)["available"]
