"""SQLite WAL persistence, timezone-safe bucket rollups, focus analytics, agent breakdowns, limits, and export."""
import datetime as dt
import os
import sqlite3
from pathlib import Path
from zoneinfo import ZoneInfo

from .identity import (
    PRODUCTIVE_CATEGORIES,
    agent_provider_label,
    canonical_key,
    category_for,
    desktop_category_for,
    effective_aliases,
    is_transient,
    label_for,
    normalize_agent_provider,
)
from .reducer import SWITCH_MIN_US

HOUR_US = 3_600_000_000

SCHEMA = f"""
CREATE TABLE IF NOT EXISTS app (
  id INTEGER PRIMARY KEY,
  key TEXT NOT NULL UNIQUE,
  category TEXT NOT NULL DEFAULT 'uncategorized'
) STRICT;

CREATE TABLE IF NOT EXISTS app_limit (
  app_id INTEGER PRIMARY KEY REFERENCES app(id),
  limit_seconds INTEGER NOT NULL CHECK (limit_seconds > 0)
) STRICT;

CREATE TABLE IF NOT EXISTS capture_epoch (
  id INTEGER PRIMARY KEY,
  boot_id TEXT NOT NULL,
  anchor_mono_us INTEGER NOT NULL,
  anchor_utc_us INTEGER NOT NULL,
  zone TEXT NOT NULL
) STRICT;

CREATE TABLE IF NOT EXISTS segment (
  epoch_id INTEGER NOT NULL REFERENCES capture_epoch(id),
  start_us INTEGER NOT NULL,
  end_us INTEGER NOT NULL,
  app_id INTEGER NOT NULL REFERENCES app(id),
  end_reason TEXT NOT NULL,
  CHECK (end_us > start_us),
  PRIMARY KEY (epoch_id, start_us)
) STRICT, WITHOUT ROWID;

CREATE INDEX IF NOT EXISTS segment_long ON segment(epoch_id, end_us)
WHERE end_us - start_us > {HOUR_US};

CREATE TABLE IF NOT EXISTS open_span (
  slot INTEGER PRIMARY KEY CHECK (slot = 1),
  epoch_id INTEGER NOT NULL REFERENCES capture_epoch(id),
  app_id INTEGER NOT NULL REFERENCES app(id),
  start_us INTEGER NOT NULL,
  confirmed_through_us INTEGER NOT NULL,
  CHECK (confirmed_through_us >= start_us)
) STRICT;

CREATE TABLE IF NOT EXISTS app_rollup (
  zone TEXT NOT NULL,
  grain TEXT NOT NULL CHECK (grain IN ('hour', 'day')),
  bucket_utc_us INTEGER NOT NULL,
  app_id INTEGER NOT NULL REFERENCES app(id),
  used_us INTEGER NOT NULL CHECK (used_us >= 0),
  PRIMARY KEY (zone, grain, bucket_utc_us, app_id)
) STRICT, WITHOUT ROWID;

CREATE TABLE IF NOT EXISTS state_rollup (
  zone TEXT NOT NULL,
  grain TEXT NOT NULL CHECK (grain IN ('hour', 'day')),
  bucket_utc_us INTEGER NOT NULL,
  state TEXT NOT NULL,
  used_us INTEGER NOT NULL CHECK (used_us >= 0),
  PRIMARY KEY (zone, grain, bucket_utc_us, state)
) STRICT, WITHOUT ROWID;

CREATE TABLE IF NOT EXISTS agent_rollup (
  zone TEXT NOT NULL,
  grain TEXT NOT NULL CHECK (grain IN ('hour', 'day')),
  bucket_utc_us INTEGER NOT NULL,
  provider TEXT NOT NULL,
  used_us INTEGER NOT NULL CHECK (used_us >= 0),
  PRIMARY KEY (zone, grain, bucket_utc_us, provider)
) STRICT, WITHOUT ROWID;

CREATE TABLE IF NOT EXISTS day_metrics (
  zone TEXT NOT NULL,
  bucket_utc_us INTEGER NOT NULL,
  switches INTEGER NOT NULL DEFAULT 0 CHECK (switches >= 0),
  pickups INTEGER NOT NULL DEFAULT 0 CHECK (pickups >= 0),
  PRIMARY KEY (zone, bucket_utc_us)
) STRICT, WITHOUT ROWID;

CREATE TABLE IF NOT EXISTS coverage_gap (
  id INTEGER PRIMARY KEY,
  start_utc_us INTEGER NOT NULL,
  end_utc_us INTEGER,
  reason TEXT NOT NULL,
  CHECK (end_utc_us IS NULL OR end_utc_us >= start_utc_us)
) STRICT;
"""

VALID_STATES = ("active", "idle", "locked", "sleep", "paused", "agent")
DEEP_FOCUS_MIN_S = 1500.0
DEEP_FOCUS_MERGE_GAP_S = 120.0
OVERLAPPING = f"""
WITH spans(app_id, zone, su, eu) AS (
    SELECT s.app_id, e.zone, e.anchor_utc_us + (s.start_us - e.anchor_mono_us),
           e.anchor_utc_us + (s.end_us - e.anchor_mono_us)
    FROM capture_epoch e
    CROSS JOIN segment s ON s.epoch_id = e.id
    WHERE s.start_us >= ?1 - e.anchor_utc_us + e.anchor_mono_us - {HOUR_US}
      AND s.start_us < ?2 - e.anchor_utc_us + e.anchor_mono_us
      AND s.end_us > ?1 - e.anchor_utc_us + e.anchor_mono_us
    UNION ALL
    SELECT s.app_id, e.zone, e.anchor_utc_us + (s.start_us - e.anchor_mono_us),
           e.anchor_utc_us + (s.end_us - e.anchor_mono_us)
    FROM capture_epoch e
    CROSS JOIN segment s INDEXED BY segment_long ON s.epoch_id = e.id
    WHERE s.end_us - s.start_us > {HOUR_US}
      AND s.start_us < ?1 - e.anchor_utc_us + e.anchor_mono_us - {HOUR_US}
      AND s.end_us > ?1 - e.anchor_utc_us + e.anchor_mono_us
)
"""

SCHEMA_VERSION = 1


def rejudge_segments(segs):
    """Apply the recorder's focus judgement to one epoch's (start_us, end_us, key, reason) rows."""
    out = []
    for start, end, key, reason in sorted(segs):
        if end <= start:
            continue
        prev = out[-1] if out else None
        touching = prev is not None and start - prev[1] < SWITCH_MIN_US
        if is_transient(key):
            if touching and not is_transient(prev[2]):
                out[-1] = [prev[0], end, prev[2], reason]
            continue
        if touching and (key == prev[2] or end - start < SWITCH_MIN_US):
            out[-1] = [prev[0], max(prev[1], end), prev[2], reason]
            continue
        out.append([start, end, key, reason])
    return [tuple(x) for x in out]


def default_db_path():
    base = os.environ.get("XDG_STATE_HOME") or os.path.join(os.path.expanduser("~"), ".local/state")
    return Path(base) / "kuwai" / "screentime.db"


def local_zone_name():
    tz = os.environ.get("TZ")
    if tz:
        try:
            ZoneInfo(tz)
            return tz
        except Exception:
            pass
    try:
        target = os.path.realpath("/etc/localtime")
        marker = "/zoneinfo/"
        if marker in target:
            name = target.split(marker, 1)[1]
            ZoneInfo(name)
            return name
    except Exception:
        pass
    return "UTC"


def local_day_bounds(date_obj, zone_name):
    tz = ZoneInfo(zone_name)
    day_start = dt.datetime(date_obj.year, date_obj.month, date_obj.day, 0, 0, 0, tzinfo=tz)
    next_date = date_obj + dt.timedelta(days=1)
    day_end = dt.datetime(next_date.year, next_date.month, next_date.day, 0, 0, 0, tzinfo=tz)
    start_utc = int(day_start.astimezone(dt.timezone.utc).timestamp() * 1_000_000)
    end_utc = int(day_end.astimezone(dt.timezone.utc).timestamp() * 1_000_000)
    return start_utc, end_utc, tz


def local_day_bucket_utc(utc_us, zone_name):
    tz = ZoneInfo(zone_name)
    local_dt = dt.datetime.fromtimestamp(utc_us / 1_000_000, tz=dt.timezone.utc).astimezone(tz)
    day_start = local_dt.replace(hour=0, minute=0, second=0, microsecond=0)
    return int(day_start.astimezone(dt.timezone.utc).timestamp() * 1_000_000)


def split_utc_by_local_buckets(start_utc_us, end_utc_us, zone_name):
    """Split [start_utc_us, end_utc_us) into exact local hour and day buckets (DST-safe)."""
    if end_utc_us <= start_utc_us:
        return [], []
    tz = ZoneInfo(zone_name)
    hour_buckets = []
    day_buckets = []

    cur = start_utc_us
    while cur < end_utc_us:
        cur_dt = dt.datetime.fromtimestamp(cur / 1_000_000, tz=dt.timezone.utc).astimezone(tz)
        hour_start = cur_dt.replace(minute=0, second=0, microsecond=0)
        hour_start_utc = int(hour_start.astimezone(dt.timezone.utc).timestamp() * 1_000_000)
        next_hour_utc = hour_start_utc + 3_600_000_000
        if next_hour_utc <= cur:
            next_hour_utc = cur + 3_600_000_000
        step_end = min(end_utc_us, next_hour_utc)
        hour_buckets.append((hour_start_utc, step_end - cur))
        cur = step_end

    cur = start_utc_us
    while cur < end_utc_us:
        cur_dt = dt.datetime.fromtimestamp(cur / 1_000_000, tz=dt.timezone.utc).astimezone(tz)
        day_start = cur_dt.replace(hour=0, minute=0, second=0, microsecond=0)
        day_start_utc = int(day_start.astimezone(dt.timezone.utc).timestamp() * 1_000_000)
        next_local = day_start.date() + dt.timedelta(days=1)
        next_day_dt = dt.datetime(next_local.year, next_local.month, next_local.day, 0, 0, 0, tzinfo=tz)
        next_day_utc = int(next_day_dt.astimezone(dt.timezone.utc).timestamp() * 1_000_000)
        if next_day_utc <= cur:
            next_day_utc = cur + 86_400_000_000
        step_end = min(end_utc_us, next_day_utc)
        day_buckets.append((day_start_utc, step_end - cur))
        cur = step_end

    return hour_buckets, day_buckets


def iter_local_hour_buckets(start_utc_us, end_utc_us, zone_name):
    """Yield (bucket_utc_us, local_dt) for each local hour in [start_utc_us, end_utc_us) (DST-safe)."""
    if end_utc_us <= start_utc_us:
        return
    tz = ZoneInfo(zone_name)
    cur = start_utc_us
    seen = set()
    while cur < end_utc_us:
        cur_dt = dt.datetime.fromtimestamp(cur / 1_000_000, tz=dt.timezone.utc).astimezone(tz)
        hour_start = cur_dt.replace(minute=0, second=0, microsecond=0)
        hour_start_utc = int(hour_start.astimezone(dt.timezone.utc).timestamp() * 1_000_000)
        if hour_start_utc not in seen:
            seen.add(hour_start_utc)
            yield hour_start_utc, hour_start
        next_hour_utc = hour_start_utc + 3_600_000_000
        if next_hour_utc <= cur:
            next_hour_utc = cur + 3_600_000_000
        cur = next_hour_utc


def ranked(entries):
    return sorted(entries, key=lambda x: (-x["seconds"], str(x.get("label") or "").lower(), str(x.get("key") or "")))


def work_share(productive_s, known_s):
    if known_s < 60:
        return 0
    return int(round(min(1.0, productive_s / known_s) * 100))


class ScreenTimeStore:
    def __init__(self, path=None, *, overrides=None, desktop_dirs=None):
        self._is_memory = str(path or "") == ":memory:"
        self.path = Path(path) if path else default_db_path()
        self.overrides = overrides or {}
        self.desktop_dirs = desktop_dirs
        if not self._is_memory:
            parent_existed = self.path.parent.exists()
            self.path.parent.mkdir(parents=True, exist_ok=True)
            if not parent_existed:
                os.chmod(self.path.parent, 0o700)
        self.conn = sqlite3.connect(":memory:" if self._is_memory else str(self.path), isolation_level=None)
        self.conn.execute("PRAGMA foreign_keys = ON")
        self.conn.execute("PRAGMA journal_mode = WAL")
        self.conn.execute("PRAGMA synchronous = FULL")
        self.conn.execute("PRAGMA busy_timeout = 5000")
        self.conn.executescript(SCHEMA)
        if not self._is_memory and self.path.exists():
            os.chmod(self.path, 0o600)

    def close(self):
        self.conn.close()

    def schema_version(self):
        return int(self.conn.execute("PRAGMA user_version").fetchone()[0])

    def migrate(self, aliases=None):
        if self.schema_version() >= SCHEMA_VERSION:
            return False
        self.merge_aliases(aliases)
        self.conn.execute("BEGIN IMMEDIATE")
        try:
            self._recategorize_curated_tx()
            self._merge_agent_providers_tx()
            self._rejudge_history_tx(aliases)
            self.conn.execute(f"PRAGMA user_version = {SCHEMA_VERSION}")
            self.conn.execute("COMMIT")
            return True
        except Exception:
            self.conn.execute("ROLLBACK")
            raise

    def _recategorize_curated_tx(self):
        for app_id, key, cat in self.conn.execute("SELECT id, key, category FROM app").fetchall():
            fresh = category_for(key, overrides=self.overrides, desktop_dirs=self.desktop_dirs)
            if fresh == cat or fresh == "uncategorized":
                continue
            if cat == "uncategorized" or cat == desktop_category_for(key, desktop_dirs=self.desktop_dirs):
                self.conn.execute("UPDATE app SET category = ? WHERE id = ?", (fresh, app_id))

    def _merge_agent_providers_tx(self):
        rows = self.conn.execute("SELECT zone, grain, bucket_utc_us, provider, used_us FROM agent_rollup").fetchall()
        merged = {}
        for zone, grain, b_utc, prov, used in rows:
            k = (zone, grain, b_utc, normalize_agent_provider(prov))
            merged[k] = merged.get(k, 0) + int(used)
        self.conn.execute("DELETE FROM agent_rollup")
        hours = {}
        for (zone, grain, b_utc, prov), used in merged.items():
            if grain == "hour":
                used = min(used, HOUR_US)
                hours[(zone, prov)] = hours.get((zone, prov), []) + [(b_utc, used)]
            self.conn.execute(
                "INSERT INTO agent_rollup(zone, grain, bucket_utc_us, provider, used_us) VALUES (?, ?, ?, ?, ?)",
                (zone, grain, b_utc, prov, used),
            )
        for (zone, prov), items in hours.items():
            per_day = {}
            for b_utc, used in items:
                day_b = local_day_bucket_utc(b_utc, zone)
                per_day[day_b] = per_day.get(day_b, 0) + used
            for day_b, used in per_day.items():
                self.conn.execute(
                    "UPDATE agent_rollup SET used_us = MIN(used_us, ?) WHERE zone = ? AND grain = 'day' AND bucket_utc_us = ? AND provider = ?",
                    (used, zone, day_b, prov),
                )

    def _rejudge_history_tx(self, aliases=None):
        rows = self.conn.execute(
            """
            SELECT s.epoch_id, s.start_us, s.end_us, a.key, s.end_reason,
                   e.anchor_mono_us, e.anchor_utc_us, e.zone
            FROM segment s
            JOIN app a ON a.id = s.app_id
            JOIN capture_epoch e ON e.id = s.epoch_id
            ORDER BY s.epoch_id, s.start_us
            """
        ).fetchall()
        if not rows:
            return
        epochs = {}
        for epoch_id, st, en, key, reason, a_mono, a_utc, zone in rows:
            ep = epochs.setdefault(epoch_id, {"anchor": (a_mono, a_utc, zone), "segs": []})
            ep["segs"].append((st, en, canonical_key(key, "", aliases), reason))
        first_utc = min(info["anchor"][1] + (info["segs"][0][0] - info["anchor"][0]) for info in epochs.values())
        zones = {info["anchor"][2] for info in epochs.values()}
        boundaries = {}
        for zone in zones:
            day0 = local_day_bucket_utc(first_utc, zone)
            older = self.conn.execute(
                "SELECT 1 FROM app_rollup WHERE zone = ? AND grain = 'hour' AND bucket_utc_us < ? LIMIT 1",
                (zone, first_utc - first_utc % HOUR_US),
            ).fetchone()
            if older:
                tz = ZoneInfo(zone)
                d = dt.datetime.fromtimestamp(day0 / 1_000_000, tz=dt.timezone.utc).astimezone(tz).date() + dt.timedelta(days=1)
                day0, _, _ = local_day_bounds(d, zone)
            boundaries[zone] = day0
            self.conn.execute("DELETE FROM app_rollup WHERE zone = ? AND bucket_utc_us >= ?", (zone, day0))
        self.conn.execute("DELETE FROM segment")
        for epoch_id, info in epochs.items():
            a_mono, a_utc, zone = info["anchor"]
            for st, en, key, reason in rejudge_segments(info["segs"]):
                app_id = self.ensure_app(key)
                self.conn.execute(
                    "INSERT OR IGNORE INTO segment(epoch_id, start_us, end_us, app_id, end_reason) VALUES (?, ?, ?, ?, ?)",
                    (epoch_id, st, en, app_id, reason),
                )
                s_utc = max(a_utc + (st - a_mono), boundaries[zone])
                e_utc = a_utc + (en - a_mono)
                self._add_app_rollup_tx(zone, app_id, s_utc, e_utc)
        live = self.conn.execute("SELECT app_id FROM open_span").fetchall()
        keep = {r[0] for r in live} | {r[0] for r in self.conn.execute("SELECT app_id FROM app_limit").fetchall()}
        for app_id, key in self.conn.execute("SELECT id, key FROM app").fetchall():
            if app_id in keep or not (is_transient(key) or canonical_key(key, "", aliases) != key):
                continue
            used = self.conn.execute("SELECT 1 FROM app_rollup WHERE app_id = ? LIMIT 1", (app_id,)).fetchone()
            seg = self.conn.execute("SELECT 1 FROM segment WHERE app_id = ? LIMIT 1", (app_id,)).fetchone()
            if not used and not seg:
                self.conn.execute("DELETE FROM app WHERE id = ?", (app_id,))

    def _add_app_rollup_tx(self, zone, app_id, start_utc, end_utc):
        hours, days = split_utc_by_local_buckets(start_utc, end_utc, zone)
        for grain, buckets in (("hour", hours), ("day", days)):
            for b_utc, dur in buckets:
                self.conn.execute(
                    """
                    INSERT INTO app_rollup(zone, grain, bucket_utc_us, app_id, used_us)
                    VALUES (?, ?, ?, ?, ?)
                    ON CONFLICT(zone, grain, bucket_utc_us, app_id)
                    DO UPDATE SET used_us = used_us + excluded.used_us
                    """,
                    (zone, grain, b_utc, app_id, dur),
                )

    def ensure_app(self, app_key):
        row = self.conn.execute("SELECT id FROM app WHERE key = ?", (app_key,)).fetchone()
        if row:
            return row[0]
        cat = category_for(app_key, overrides=self.overrides, desktop_dirs=self.desktop_dirs)
        cur = self.conn.execute("INSERT OR IGNORE INTO app(key, category) VALUES (?, ?)", (app_key, cat))
        if cur.lastrowid and cur.rowcount:
            return cur.lastrowid
        return self.conn.execute("SELECT id FROM app WHERE key = ?", (app_key,)).fetchone()[0]

    def recategorize_uncategorized(self):
        rows = self.conn.execute("SELECT id, key FROM app WHERE category = 'uncategorized'").fetchall()
        updated = 0
        if not rows:
            return 0
        with self.conn:
            for app_id, key in rows:
                cat = category_for(key, overrides=self.overrides, desktop_dirs=self.desktop_dirs)
                if cat != "uncategorized":
                    self.conn.execute("UPDATE app SET category = ? WHERE id = ?", (cat, app_id))
                    updated += 1
        return updated

    def merge_aliases(self, aliases=None):
        table = effective_aliases(aliases)
        rows = self.conn.execute("SELECT id, key FROM app").fetchall()
        merged = 0
        for old_id, key in rows:
            target = table.get(key)
            if not target or target == key:
                continue
            self.conn.execute("BEGIN IMMEDIATE")
            try:
                new_id = self.ensure_app(target)
                r_rows = self.conn.execute(
                    "SELECT zone, grain, bucket_utc_us, used_us FROM app_rollup WHERE app_id = ?",
                    (old_id,),
                ).fetchall()
                for zone, grain, b_utc, used_us in r_rows:
                    self.conn.execute(
                        """
                        INSERT INTO app_rollup(zone, grain, bucket_utc_us, app_id, used_us)
                        VALUES (?, ?, ?, ?, ?)
                        ON CONFLICT(zone, grain, bucket_utc_us, app_id)
                        DO UPDATE SET used_us = used_us + excluded.used_us
                        """,
                        (zone, grain, b_utc, new_id, used_us),
                    )
                self.conn.execute("DELETE FROM app_rollup WHERE app_id = ?", (old_id,))
                self.conn.execute("UPDATE segment SET app_id = ? WHERE app_id = ?", (new_id, old_id))
                self.conn.execute("UPDATE open_span SET app_id = ? WHERE app_id = ?", (new_id, old_id))
                self.conn.execute("DELETE FROM app_limit WHERE app_id = ?", (old_id,))
                self.conn.execute("DELETE FROM app WHERE id = ?", (old_id,))
                self.conn.execute("COMMIT")
                merged += 1
            except Exception:
                self.conn.execute("ROLLBACK")
                raise
        return merged

    def set_category(self, app_key, category):
        with self.conn:
            app_id = self.ensure_app(app_key)
            self.conn.execute("UPDATE app SET category = ? WHERE id = ?", (category, app_id))

    def set_limit(self, app_key, limit_seconds):
        with self.conn:
            app_id = self.ensure_app(app_key)
            if limit_seconds is None or int(limit_seconds) <= 0:
                self.conn.execute("DELETE FROM app_limit WHERE app_id = ?", (app_id,))
            else:
                self.conn.execute(
                    """
                    INSERT INTO app_limit(app_id, limit_seconds)
                    VALUES (?, ?)
                    ON CONFLICT(app_id) DO UPDATE SET limit_seconds = excluded.limit_seconds
                    """,
                    (app_id, int(limit_seconds)),
                )

    def get_limits(self):
        rows = self.conn.execute(
            "SELECT a.key, l.limit_seconds FROM app_limit l JOIN app a ON a.id = l.app_id ORDER BY a.key"
        ).fetchall()
        return {k: int(sec) for k, sec in rows}

    def start_epoch(self, boot_id, anchor_mono_us, anchor_utc_us, zone):
        with self.conn:
            cur = self.conn.execute(
                "INSERT INTO capture_epoch(boot_id, anchor_mono_us, anchor_utc_us, zone) VALUES (?, ?, ?, ?)",
                (boot_id, anchor_mono_us, anchor_utc_us, zone),
            )
            return cur.lastrowid

    def _epoch_info(self, epoch_id):
        row = self.conn.execute(
            "SELECT anchor_mono_us, anchor_utc_us, zone FROM capture_epoch WHERE id = ?",
            (epoch_id,),
        ).fetchone()
        if not row:
            raise ValueError(f"unknown epoch {epoch_id}")
        return row

    def _insert_segment_tx(self, epoch_id, app_id, start_us, end_us, reason):
        if end_us <= start_us:
            return False
        cur = self.conn.execute(
            "INSERT OR IGNORE INTO segment(epoch_id, start_us, end_us, app_id, end_reason) VALUES (?, ?, ?, ?, ?)",
            (epoch_id, start_us, end_us, app_id, reason),
        )
        if cur.rowcount == 0:
            return False
        anchor_mono, anchor_utc, zone = self._epoch_info(epoch_id)
        self._add_app_rollup_tx(zone, app_id, anchor_utc + (start_us - anchor_mono), anchor_utc + (end_us - anchor_mono))
        return True

    def _insert_state_span_tx(self, epoch_id, state, start_us, end_us):
        if end_us <= start_us or state not in VALID_STATES:
            return
        anchor_mono, anchor_utc, zone = self._epoch_info(epoch_id)
        start_utc = anchor_utc + (start_us - anchor_mono)
        end_utc = anchor_utc + (end_us - anchor_mono)
        hours, days = split_utc_by_local_buckets(start_utc, end_utc, zone)
        for grain, buckets in (("hour", hours), ("day", days)):
            for b_utc, dur in buckets:
                self.conn.execute(
                    """
                    INSERT INTO state_rollup(zone, grain, bucket_utc_us, state, used_us)
                    VALUES (?, ?, ?, ?, ?)
                    ON CONFLICT(zone, grain, bucket_utc_us, state)
                    DO UPDATE SET used_us = used_us + excluded.used_us
                    """,
                    (zone, grain, b_utc, state, dur),
                )

    def _insert_agent_span_tx(self, epoch_id, provider, start_us, end_us):
        if end_us <= start_us or not provider:
            return
        prov = normalize_agent_provider(provider)
        anchor_mono, anchor_utc, zone = self._epoch_info(epoch_id)
        start_utc = anchor_utc + (start_us - anchor_mono)
        end_utc = anchor_utc + (end_us - anchor_mono)
        hours, days = split_utc_by_local_buckets(start_utc, end_utc, zone)
        for grain, buckets in (("hour", hours), ("day", days)):
            for b_utc, dur in buckets:
                self.conn.execute(
                    """
                    INSERT INTO agent_rollup(zone, grain, bucket_utc_us, provider, used_us)
                    VALUES (?, ?, ?, ?, ?)
                    ON CONFLICT(zone, grain, bucket_utc_us, provider)
                    DO UPDATE SET used_us = used_us + excluded.used_us
                    """,
                    (zone, grain, b_utc, prov, dur),
                )

    def _reclassify_state_span_tx(self, epoch_id, from_state, to_state, start_us, end_us):
        if end_us <= start_us or from_state not in VALID_STATES or to_state not in VALID_STATES or from_state == to_state:
            return
        anchor_mono, anchor_utc, zone = self._epoch_info(epoch_id)
        start_utc = anchor_utc + (start_us - anchor_mono)
        end_utc = anchor_utc + (end_us - anchor_mono)
        hours, days = split_utc_by_local_buckets(start_utc, end_utc, zone)
        for grain, buckets in (("hour", hours), ("day", days)):
            for b_utc, dur in buckets:
                row = self.conn.execute(
                    "SELECT used_us FROM state_rollup WHERE zone = ? AND grain = ? AND bucket_utc_us = ? AND state = ?",
                    (zone, grain, b_utc, from_state),
                ).fetchone()
                if not row:
                    continue
                moved = min(int(dur), int(row[0]))
                if moved <= 0:
                    continue
                self.conn.execute(
                    "UPDATE state_rollup SET used_us = MAX(0, used_us - ?) WHERE zone = ? AND grain = ? AND bucket_utc_us = ? AND state = ?",
                    (moved, zone, grain, b_utc, from_state),
                )
                self.conn.execute(
                    """
                    INSERT INTO state_rollup(zone, grain, bucket_utc_us, state, used_us)
                    VALUES (?, ?, ?, ?, ?)
                    ON CONFLICT(zone, grain, bucket_utc_us, state)
                    DO UPDATE SET used_us = used_us + excluded.used_us
                    """,
                    (zone, grain, b_utc, to_state, moved),
                )

    def commit_batch(
        self,
        epoch_id,
        closed_segments,
        gaps,
        open_span,
        *,
        state_spans=None,
        state_reclassifications=None,
        agent_spans=None,
        switches=0,
        pickups=0,
        metric_utc_us=None,
    ):
        self.conn.execute("BEGIN IMMEDIATE")
        try:
            exists = self.conn.execute("SELECT 1 FROM capture_epoch WHERE id = ?", (epoch_id,)).fetchone()
            if not exists:
                self.conn.execute("ROLLBACK")
                return False
            for seg in closed_segments:
                app_id = self.ensure_app(seg.app_key)
                self._insert_segment_tx(epoch_id, app_id, seg.start_us, seg.end_us, seg.end_reason)
            for span in (state_spans or ()):
                self._insert_state_span_tx(epoch_id, span.state, span.start_us, span.end_us)
            for rc in (state_reclassifications or ()):
                self._reclassify_state_span_tx(epoch_id, rc.from_state, rc.to_state, rc.start_us, rc.end_us)
            for aspan in (agent_spans or ()):
                self._insert_agent_span_tx(epoch_id, aspan.provider, aspan.start_us, aspan.end_us)
            if switches > 0 or pickups > 0:
                anchor_mono, anchor_utc, zone = self._epoch_info(epoch_id)
                ref_utc = metric_utc_us
                if ref_utc is None:
                    if closed_segments:
                        ref_utc = anchor_utc + (closed_segments[-1].end_us - anchor_mono)
                    elif state_spans:
                        ref_utc = anchor_utc + (state_spans[-1].end_us - anchor_mono)
                    else:
                        ref_utc = anchor_utc
                day_b = local_day_bucket_utc(ref_utc, zone)
                self.conn.execute(
                    """
                    INSERT INTO day_metrics(zone, bucket_utc_us, switches, pickups)
                    VALUES (?, ?, ?, ?)
                    ON CONFLICT(zone, bucket_utc_us)
                    DO UPDATE SET switches = switches + excluded.switches,
                                  pickups = pickups + excluded.pickups
                    """,
                    (zone, day_b, int(switches), int(pickups)),
                )
            for gap in gaps:
                self.conn.execute(
                    "INSERT INTO coverage_gap(start_utc_us, end_utc_us, reason) VALUES (?, ?, ?)",
                    (gap.start_utc_us, gap.end_utc_us, gap.reason),
                )
            if open_span is not None:
                app_id = self.ensure_app(open_span.app_key)
                self.conn.execute(
                    """
                    INSERT INTO open_span(slot, epoch_id, app_id, start_us, confirmed_through_us)
                    VALUES (1, ?, ?, ?, ?)
                    ON CONFLICT(slot) DO UPDATE SET
                      epoch_id = excluded.epoch_id,
                      app_id = excluded.app_id,
                      start_us = excluded.start_us,
                      confirmed_through_us = excluded.confirmed_through_us
                    """,
                    (epoch_id, app_id, open_span.start_us, open_span.confirmed_through_us),
                )
            else:
                self.conn.execute("DELETE FROM open_span WHERE slot = 1")
            self.conn.execute("COMMIT")
            return True
        except Exception:
            self.conn.execute("ROLLBACK")
            raise

    def recover_open_span(self, now_utc_us):
        self.conn.execute("BEGIN IMMEDIATE")
        try:
            row = self.conn.execute(
                "SELECT epoch_id, app_id, start_us, confirmed_through_us FROM open_span WHERE slot = 1"
            ).fetchone()
            if not row:
                self.conn.execute("COMMIT")
                return False
            epoch_id, app_id, start_us, confirmed_us = row
            if confirmed_us > start_us:
                self._insert_segment_tx(epoch_id, app_id, start_us, confirmed_us, "crash_recovery")
            anchor_mono, anchor_utc, _ = self._epoch_info(epoch_id)
            gap_start = anchor_utc + (confirmed_us - anchor_mono)
            if now_utc_us >= gap_start:
                self.conn.execute(
                    "INSERT INTO coverage_gap(start_utc_us, end_utc_us, reason) VALUES (?, ?, ?)",
                    (gap_start, now_utc_us, "restart_or_crash"),
                )
            self.conn.execute("DELETE FROM open_span WHERE slot = 1")
            self.conn.execute("COMMIT")
            return True
        except Exception:
            self.conn.execute("ROLLBACK")
            raise

    def prune(self, now_utc_us, *, seg_days=90, hour_days=180, day_days=400):
        seg_cut = now_utc_us - seg_days * 86_400_000_000
        hour_cut = now_utc_us - hour_days * 86_400_000_000
        day_cut = now_utc_us - day_days * 86_400_000_000
        self.conn.execute("BEGIN IMMEDIATE")
        try:
            self.conn.execute(
                """
                DELETE FROM segment
                WHERE EXISTS (
                  SELECT 1 FROM capture_epoch e
                  WHERE e.id = segment.epoch_id
                    AND (e.anchor_utc_us + (segment.end_us - e.anchor_mono_us)) < ?
                )
                """,
                (seg_cut,),
            )
            self.conn.execute("DELETE FROM app_rollup WHERE grain = 'hour' AND bucket_utc_us < ?", (hour_cut,))
            self.conn.execute("DELETE FROM app_rollup WHERE grain = 'day' AND bucket_utc_us < ?", (day_cut,))
            self.conn.execute("DELETE FROM state_rollup WHERE grain = 'hour' AND bucket_utc_us < ?", (hour_cut,))
            self.conn.execute("DELETE FROM state_rollup WHERE grain = 'day' AND bucket_utc_us < ?", (day_cut,))
            self.conn.execute("DELETE FROM agent_rollup WHERE grain = 'hour' AND bucket_utc_us < ?", (hour_cut,))
            self.conn.execute("DELETE FROM agent_rollup WHERE grain = 'day' AND bucket_utc_us < ?", (day_cut,))
            self.conn.execute("DELETE FROM day_metrics WHERE bucket_utc_us < ?", (day_cut,))
            self.conn.execute("DELETE FROM coverage_gap WHERE end_utc_us IS NOT NULL AND end_utc_us < ?", (seg_cut,))
            self.conn.execute("COMMIT")
            return True
        except Exception:
            self.conn.execute("ROLLBACK")
            raise

    def clear_all(self):
        self.conn.execute("BEGIN IMMEDIATE")
        try:
            for tbl in ("open_span", "segment", "app_rollup", "state_rollup", "agent_rollup", "day_metrics", "coverage_gap", "capture_epoch"):
                self.conn.execute(f"DELETE FROM {tbl}")
            self.conn.execute("COMMIT")
            return True
        except Exception:
            self.conn.execute("ROLLBACK")
            raise

    def _open_contribution(self):
        row = self.conn.execute(
            """
            SELECT o.epoch_id, a.key, a.category, o.start_us, o.confirmed_through_us,
                   e.anchor_mono_us, e.anchor_utc_us, e.zone
            FROM open_span o
            JOIN app a ON a.id = o.app_id
            JOIN capture_epoch e ON e.id = o.epoch_id
            WHERE o.slot = 1
            """
        ).fetchone()
        if not row:
            return None
        _, key, cat, start_us, conf_us, anchor_mono, anchor_utc, zone = row
        if conf_us <= start_us:
            return None
        start_utc = anchor_utc + (start_us - anchor_mono)
        end_utc = anchor_utc + (conf_us - anchor_mono)
        return {"key": key, "category": cat, "start_utc": start_utc, "end_utc": end_utc, "zone": zone}

    def _prior_daily_average(self, date_obj, zone_name, days=7):
        end_prev = date_obj - dt.timedelta(days=1)
        start_d = date_obj - dt.timedelta(days=days)
        start_utc, _, _ = local_day_bounds(start_d, zone_name)
        _, end_utc, _ = local_day_bounds(end_prev, zone_name)
        rows = self.conn.execute(
            """
            SELECT bucket_utc_us, SUM(used_us)
            FROM app_rollup
            WHERE zone = ? AND grain = 'day'
              AND bucket_utc_us >= ? AND bucket_utc_us < ?
            GROUP BY bucket_utc_us
            """,
            (zone_name, start_utc, end_utc),
        ).fetchall()
        if not rows:
            return 0.0
        total_s = sum(used_us for _, used_us in rows) / 1_000_000
        return round(total_s / max(1, len(rows)), 1)

    def _prior_same_time_average(self, date_obj, zone_name, now_utc_us, days=7):
        tz = ZoneInfo(zone_name)
        now_local = dt.datetime.fromtimestamp(now_utc_us / 1_000_000, tz=dt.timezone.utc).astimezone(tz)
        clock = now_local.time().replace(tzinfo=None)
        totals = []
        for back in range(1, days + 1):
            d = date_obj - dt.timedelta(days=back)
            start_utc, end_utc, _ = local_day_bounds(d, zone_name)
            recorded = self.conn.execute(
                "SELECT 1 FROM app_rollup WHERE zone = ? AND grain = 'day' AND bucket_utc_us = ? AND used_us > 0 LIMIT 1",
                (zone_name, start_utc),
            ).fetchone()
            if not recorded:
                continue
            cut_dt = dt.datetime.combine(d, clock, tzinfo=tz)
            cut = int(cut_dt.astimezone(dt.timezone.utc).timestamp() * 1_000_000)
            cut = max(start_utc, min(end_utc, cut))
            used = self.conn.execute(
                OVERLAPPING + """
                SELECT COALESCE(SUM(MIN(eu, ?2) - MAX(su, ?1)), 0) FROM spans WHERE zone = ?3
                """,
                (start_utc, cut, zone_name),
            ).fetchone()[0]
            totals.append(used / 1_000_000)
        if not totals:
            return 0.0
        return round(sum(totals) / len(totals), 1)

    def _focus_analytics(self, start_utc, end_utc, total_s, cats, hourly_series, *, zone_name, live=None):
        rows = self.conn.execute(
            OVERLAPPING + """
            SELECT a.key, a.category, su, eu
            FROM spans CROSS JOIN app a ON a.id = spans.app_id
            WHERE spans.zone = ?3
            ORDER BY su ASC
            """,
            (start_utc, end_utc, zone_name),
        ).fetchall()
        if live and live["end_utc"] > start_utc and live["start_utc"] < end_utc:
            rows.append((live["key"], live["category"], live["start_utc"], live["end_utc"]))
            rows.sort(key=lambda r: r[2])

        gap_us = DEEP_FOCUS_MERGE_GAP_S * 1_000_000
        stretches = []
        cur_key = None
        cur_start = None
        cur_end = None
        blocks = []
        blk_work = 0.0
        blk_end = None
        for key, cat, su, eu in rows:
            c_su = max(su, start_utc)
            c_eu = min(eu, end_utc)
            if c_eu <= c_su:
                continue
            if cur_key == key and cur_end is not None and (c_su - cur_end) <= gap_us:
                cur_end = max(cur_end, c_eu)
            else:
                if cur_key is not None:
                    stretches.append((cur_key, (cur_end - cur_start) / 1_000_000))
                cur_key, cur_start, cur_end = key, c_su, c_eu
            dur_s = (c_eu - c_su) / 1_000_000
            if blk_end is not None and c_su - blk_end > gap_us:
                blocks.append(blk_work)
                blk_work, blk_end = 0.0, None
            if cat in PRODUCTIVE_CATEGORIES:
                blk_work += dur_s
                blk_end = c_eu
            elif blk_end is not None:
                if dur_s > DEEP_FOCUS_MERGE_GAP_S:
                    blocks.append(blk_work)
                    blk_work, blk_end = 0.0, None
                else:
                    blk_end = c_eu
        if cur_key is not None:
            stretches.append((cur_key, (cur_end - cur_start) / 1_000_000))
        if blk_end is not None:
            blocks.append(blk_work)

        deep_blocks = [w for w in blocks if w >= DEEP_FOCUS_MIN_S]
        deep_s = round(sum(deep_blocks), 1)
        longest_key, longest_s = ("", 0.0)
        for k, dur in stretches:
            if dur > longest_s:
                longest_key, longest_s = k, dur

        productive_s = sum(sec for cat, sec in cats.items() if cat in PRODUCTIVE_CATEGORIES)
        known_s = sum(sec for cat, sec in cats.items() if cat != "uncategorized")

        peak_hour = None
        peak_s = 0.0
        for h in hourly_series:
            if h["seconds"] > peak_s:
                peak_s = h["seconds"]
                peak_hour = h["hour"]

        return {
            "score": work_share(productive_s, known_s),
            "productive_seconds": round(productive_s, 1),
            "known_seconds": round(known_s, 1),
            "deep_seconds": deep_s,
            "deep_blocks": len(deep_blocks),
            "longest_seconds": round(longest_s, 1),
            "longest_app": label_for(longest_key) if longest_key else "",
            "peak_hour": peak_hour,
        }

    def day_summary(self, date_obj, zone_name, now_utc_us=None):
        start_utc, end_utc, tz = local_day_bounds(date_obj, zone_name)
        if now_utc_us is None:
            now_utc_us = dt.datetime.now(dt.timezone.utc).timestamp() * 1_000_000
        started_tx = not self.conn.in_transaction
        if started_tx:
            self.conn.execute("BEGIN")
        try:
            return self._day_summary_tx(date_obj, zone_name, start_utc, end_utc, tz, int(now_utc_us))
        finally:
            if started_tx and self.conn.in_transaction:
                self.conn.execute("COMMIT")

    def _day_summary_tx(self, date_obj, zone_name, start_utc, end_utc, tz, now_utc_us):
        limits = self.get_limits()

        apps = {}
        hours = {}
        hour_cats = {}
        rows = self.conn.execute(
            """
            SELECT r.bucket_utc_us, a.key, a.category, r.used_us
            FROM app_rollup r
            JOIN app a ON a.id = r.app_id
            WHERE r.zone = ? AND r.grain = 'hour'
              AND r.bucket_utc_us >= ? AND r.bucket_utc_us < ?
            """,
            (zone_name, start_utc, end_utc),
        ).fetchall()
        for b_utc, key, cat, used_us in rows:
            sec = used_us / 1_000_000
            entry = apps.setdefault(key, {"key": key, "label": label_for(key), "category": cat, "seconds": 0.0})
            entry["seconds"] += sec
            hours[b_utc] = hours.get(b_utc, 0.0) + sec
            hc = hour_cats.setdefault(b_utc, {})
            hc[cat] = hc.get(cat, 0.0) + sec

        live = self._open_contribution()
        if live and live["zone"] == zone_name:
            h_buckets, _ = split_utc_by_local_buckets(live["start_utc"], live["end_utc"], zone_name)
            for b_utc, dur in h_buckets:
                if start_utc <= b_utc < end_utc:
                    sec = dur / 1_000_000
                    entry = apps.setdefault(
                        live["key"],
                        {"key": live["key"], "label": label_for(live["key"]), "category": live["category"], "seconds": 0.0},
                    )
                    entry["seconds"] += sec
                    hours[b_utc] = hours.get(b_utc, 0.0) + sec
                    hc = hour_cats.setdefault(b_utc, {})
                    hc[live["category"]] = hc.get(live["category"], 0.0) + sec

        state_totals = {s: 0.0 for s in VALID_STATES}
        hour_agents = {}
        s_rows = self.conn.execute(
            """
            SELECT bucket_utc_us, state, used_us
            FROM state_rollup
            WHERE zone = ? AND grain = 'hour'
              AND bucket_utc_us >= ? AND bucket_utc_us < ?
            """,
            (zone_name, start_utc, end_utc),
        ).fetchall()
        for b_utc, st, used_us in s_rows:
            sec = used_us / 1_000_000
            if st in state_totals:
                state_totals[st] += sec
            if st == "agent":
                hour_agents[b_utc] = hour_agents.get(b_utc, 0.0) + sec

        agent_provs = {}
        a_rows = self.conn.execute(
            """
            SELECT provider, SUM(used_us)
            FROM agent_rollup
            WHERE zone = ? AND grain = 'hour'
              AND bucket_utc_us >= ? AND bucket_utc_us < ?
            GROUP BY provider
            """,
            (zone_name, start_utc, end_utc),
        ).fetchall()
        for prov, used_us in a_rows:
            sec = round(used_us / 1_000_000, 1)
            if sec > 0:
                agent_provs[prov] = sec
        agents_list = [
            {"provider": p, "label": agent_provider_label(p), "seconds": sec}
            for p, sec in sorted(agent_provs.items(), key=lambda kv: (-kv[1], kv[0]))
        ]

        m_row = self.conn.execute(
            "SELECT switches, pickups FROM day_metrics WHERE zone = ? AND bucket_utc_us = ?",
            (zone_name, start_utc),
        ).fetchone()
        switches = int(m_row[0]) if m_row else 0
        pickups = int(m_row[1]) if m_row else 0

        gap_rows = self.conn.execute(
            """
            SELECT start_utc_us, end_utc_us, reason FROM coverage_gap
            WHERE start_utc_us < ? AND (end_utc_us IS NULL OR end_utc_us > ?)
            ORDER BY start_utc_us
            """,
            (end_utc, start_utc),
        ).fetchall()

        for a in apps.values():
            a["seconds"] = round(a["seconds"], 1)
        app_list = ranked(a for a in apps.values() if a["seconds"] > 0)
        for a in app_list:
            lim = limits.get(a["key"])
            a["limit_seconds"] = lim
            a["over_limit"] = bool(lim and a["seconds"] >= lim)
        total_s = round(sum(a["seconds"] for a in app_list), 1)
        if state_totals["active"] < total_s:
            state_totals["active"] = total_s
        states = {k: round(v, 1) for k, v in state_totals.items()}

        cats = {}
        for a in app_list:
            cats[a["category"]] = round(cats.get(a["category"], 0.0) + a["seconds"], 1)

        hourly_series = []
        for cursor, local_h in iter_local_hour_buckets(start_utc, end_utc, zone_name):
            raw_hc = hour_cats.get(cursor, {})
            by_cat = {k: round(v, 1) for k, v in sorted(raw_hc.items(), key=lambda kv: -kv[1]) if v > 0}
            hourly_series.append({
                "bucket_utc_us": cursor,
                "hour": local_h.hour,
                "offset": local_h.strftime("%z"),
                "seconds": round(hours.get(cursor, 0.0), 1),
                "agent_seconds": round(hour_agents.get(cursor, 0.0), 1),
                "by_category": by_cat,
            })

        prior_avg = self._prior_daily_average(date_obj, zone_name, days=7)
        in_progress = start_utc <= now_utc_us < end_utc
        basis_avg = self._prior_same_time_average(date_obj, zone_name, now_utc_us, days=7) if in_progress else prior_avg
        delta_pct = round(((total_s - basis_avg) / basis_avg) * 100) if basis_avg >= 60 and total_s > 0 else None
        focus = self._focus_analytics(start_utc, end_utc, total_s, cats, hourly_series, zone_name=zone_name, live=live if (live and live["zone"] == zone_name) else None)

        return {
            "date": date_obj.isoformat(),
            "zone": zone_name,
            "total_seconds": total_s,
            "daily_average_seconds": prior_avg if prior_avg > 0 else total_s,
            "delta_vs_avg_pct": delta_pct,
            "delta_basis": "same_time" if in_progress else "full_day",
            "in_progress": in_progress,
            "states": states,
            "agents": agents_list,
            "focus": focus,
            "switches": switches,
            "pickups": pickups,
            "apps": app_list,
            "categories": dict(sorted(cats.items(), key=lambda kv: (-kv[1], kv[0]))),
            "hours": hourly_series,
            "gaps": [{"start_utc_us": s, "end_utc_us": e, "reason": r} for s, e, r in gap_rows],
        }

    def week_summary(self, end_date, zone_name, days=7, today=None):
        day_rows = []
        known_seconds = 0.0
        totals_by_app = {}
        agent_totals = {}
        state_totals = {s: 0.0 for s in VALID_STATES}
        total_switches = 0
        total_pickups = 0
        deep_blocks = 0
        deep_seconds = 0.0
        productive_seconds = 0.0
        longest_s = 0.0
        longest_app = ""
        limits = self.get_limits()
        for i in range(days - 1, -1, -1):
            d = end_date - dt.timedelta(days=i)
            s = self.day_summary(d, zone_name)
            st = s["states"]
            for k in VALID_STATES:
                state_totals[k] += st.get(k, 0.0)
            for ag in s.get("agents") or ():
                agent_totals[ag["provider"]] = round(agent_totals.get(ag["provider"], 0.0) + ag["seconds"], 1)
            f = s["focus"]
            deep_blocks += f["deep_blocks"]
            deep_seconds += f["deep_seconds"]
            productive_seconds += f["productive_seconds"]
            known_seconds += f.get("known_seconds", 0.0)
            if f["longest_seconds"] > longest_s:
                longest_s = f["longest_seconds"]
                longest_app = f["longest_app"]
            total_switches += s["switches"]
            total_pickups += s["pickups"]
            day_rows.append({
                "date": s["date"],
                "total_seconds": s["total_seconds"],
                "agent_seconds": st.get("agent", 0.0),
                "idle_seconds": round(st.get("idle", 0.0) + st.get("locked", 0.0), 1),
                "by_category": s["categories"],
                "switches": s["switches"],
                "pickups": s["pickups"],
                "gap_count": len(s["gaps"]),
            })
            for a in s["apps"]:
                cur = totals_by_app.setdefault(
                    a["key"],
                    {
                        "key": a["key"],
                        "label": a["label"],
                        "category": a["category"],
                        "seconds": 0.0,
                        "limit_seconds": limits.get(a["key"]),
                        "over_limit": False,
                    },
                )
                cur["seconds"] = round(cur["seconds"] + a["seconds"], 1)
                if a.get("over_limit"):
                    cur["over_limit"] = True
        apps = ranked(totals_by_app.values())
        total = round(sum(d["total_seconds"] for d in day_rows), 1)
        score = work_share(productive_seconds, known_seconds)
        agents_list = [
            {"provider": p, "label": agent_provider_label(p), "seconds": sec}
            for p, sec in sorted(agent_totals.items(), key=lambda kv: (-kv[1], kv[0]))
        ]
        recorded = [d for d in day_rows if d["total_seconds"] > 0]
        if today is None:
            today = dt.datetime.now(ZoneInfo(zone_name)).date()
        whole = [d for d in recorded if d["date"] != today.isoformat()]
        basis = whole or recorded
        return {
            "zone": zone_name,
            "days": day_rows,
            "recorded_days": len(recorded),
            "average_days": len(basis),
            "average_includes_today": any(d["date"] == today.isoformat() for d in basis),
            "total_seconds": total,
            "daily_average_seconds": round(sum(d["total_seconds"] for d in basis) / max(1, len(basis)), 1),
            "states": {k: round(v, 1) for k, v in state_totals.items()},
            "agents": agents_list,
            "focus": {
                "score": score,
                "productive_seconds": round(productive_seconds, 1),
                "known_seconds": round(known_seconds, 1),
                "deep_seconds": round(deep_seconds, 1),
                "deep_blocks": deep_blocks,
                "longest_seconds": round(longest_s, 1),
                "longest_app": longest_app,
                "peak_hour": None,
            },
            "switches": total_switches,
            "pickups": total_pickups,
            "apps": apps,
        }

    def app_summary(self, app_key, end_date, zone_name, days=7):
        key = str(app_key or "").strip().lower()
        row = self.conn.execute("SELECT id, category FROM app WHERE key = ?", (key,)).fetchone()
        app_id = row[0] if row else None
        category = row[1] if row else category_for(key, overrides=self.overrides, desktop_dirs=self.desktop_dirs)
        limits = self.get_limits()
        lim = limits.get(key)

        today_start, today_end, tz = local_day_bounds(end_date, zone_name)
        hour_map = {}
        day_map = {}
        today_sessions = []

        if app_id is not None:
            h_rows = self.conn.execute(
                """
                SELECT bucket_utc_us, used_us
                FROM app_rollup
                WHERE zone = ? AND grain = 'hour' AND app_id = ?
                  AND bucket_utc_us >= ? AND bucket_utc_us < ?
                """,
                (zone_name, app_id, today_start, today_end),
            ).fetchall()
            for b_utc, used_us in h_rows:
                hour_map[b_utc] = hour_map.get(b_utc, 0.0) + used_us / 1_000_000

            start_d = end_date - dt.timedelta(days=days - 1)
            week_start, _, _ = local_day_bounds(start_d, zone_name)
            d_rows = self.conn.execute(
                """
                SELECT bucket_utc_us, used_us
                FROM app_rollup
                WHERE zone = ? AND grain = 'day' AND app_id = ?
                  AND bucket_utc_us >= ? AND bucket_utc_us < ?
                """,
                (zone_name, app_id, week_start, today_end),
            ).fetchall()
            for b_utc, used_us in d_rows:
                day_map[b_utc] = day_map.get(b_utc, 0.0) + used_us / 1_000_000

            cnt_row = self.conn.execute(
                OVERLAPPING + """
                SELECT COUNT(*) FROM spans
                WHERE app_id = ?3 AND zone = ?4 AND MIN(eu, ?2) - MAX(su, ?1) >= 1000000
                """,
                (today_start, today_end, app_id, zone_name),
            ).fetchone()
            total_session_count = int(cnt_row[0]) if cnt_row else 0

            seg_rows = self.conn.execute(
                OVERLAPPING + """
                SELECT su, eu FROM spans
                WHERE app_id = ?3 AND zone = ?4 ORDER BY su DESC LIMIT 20
                """,
                (today_start, today_end, app_id, zone_name),
            ).fetchall()
            for su, eu in seg_rows:
                c_su = max(su, today_start)
                c_eu = min(eu, today_end)
                dur_s = round((c_eu - c_su) / 1_000_000, 1)
                if dur_s >= 1.0:
                    sdt = dt.datetime.fromtimestamp(c_su / 1_000_000, tz=dt.timezone.utc).astimezone(tz)
                    edt = dt.datetime.fromtimestamp(c_eu / 1_000_000, tz=dt.timezone.utc).astimezone(tz)
                    today_sessions.append({
                        "start_utc_us": c_su,
                        "end_utc_us": c_eu,
                        "duration_s": dur_s,
                        "start_label": sdt.strftime("%H:%M"),
                        "end_label": edt.strftime("%H:%M"),
                    })
        else:
            total_session_count = 0

        live = self._open_contribution()
        if live and live["zone"] == zone_name and live["key"] == key:
            h_buckets, d_buckets = split_utc_by_local_buckets(live["start_utc"], live["end_utc"], zone_name)
            for b_utc, dur in h_buckets:
                if today_start <= b_utc < today_end:
                    hour_map[b_utc] = hour_map.get(b_utc, 0.0) + dur / 1_000_000
            for b_utc, dur in d_buckets:
                day_map[b_utc] = day_map.get(b_utc, 0.0) + dur / 1_000_000
            if live["end_utc"] > today_start and live["start_utc"] < today_end:
                c_su = max(live["start_utc"], today_start)
                c_eu = min(live["end_utc"], today_end)
                dur_s = round((c_eu - c_su) / 1_000_000, 1)
                if dur_s >= 1.0:
                    total_session_count += 1
                    sdt = dt.datetime.fromtimestamp(c_su / 1_000_000, tz=dt.timezone.utc).astimezone(tz)
                    edt = dt.datetime.fromtimestamp(c_eu / 1_000_000, tz=dt.timezone.utc).astimezone(tz)
                    today_sessions.insert(0, {
                        "start_utc_us": c_su,
                        "end_utc_us": c_eu,
                        "duration_s": dur_s,
                        "start_label": sdt.strftime("%H:%M"),
                        "end_label": edt.strftime("%H:%M"),
                    })

        hourly_series = []
        for cursor, local_h in iter_local_hour_buckets(today_start, today_end, zone_name):
            hourly_series.append({
                "bucket_utc_us": cursor,
                "hour": local_h.hour,
                "seconds": round(hour_map.get(cursor, 0.0), 1),
            })

        day_series = []
        for i in range(days - 1, -1, -1):
            d = end_date - dt.timedelta(days=i)
            b_utc, _, _ = local_day_bounds(d, zone_name)
            day_series.append({
                "date": d.isoformat(),
                "seconds": round(day_map.get(b_utc, 0.0), 1),
            })

        today_s = round(sum(h["seconds"] for h in hourly_series), 1)
        week_s = round(sum(x["seconds"] for x in day_series), 1)
        recorded_app_days = sum(1 for x in day_series if x["seconds"] > 0)
        return {
            "key": key,
            "label": label_for(key),
            "category": category,
            "date": end_date.isoformat(),
            "zone": zone_name,
            "limit_seconds": lim,
            "over_limit": bool(lim and today_s >= lim),
            "today_seconds": today_s,
            "week_seconds": week_s,
            "daily_average_seconds": round(week_s / max(1, recorded_app_days), 1),
            "session_count": max(total_session_count, len(today_sessions)),
            "today_sessions": today_sessions[:20],
            "hours": hourly_series,
            "days": day_series,
        }

    def export_days(self, end_date, zone_name, days=30):
        out = []
        for i in range(days - 1, -1, -1):
            d = end_date - dt.timedelta(days=i)
            s = self.day_summary(d, zone_name)
            for a in s["apps"]:
                out.append({
                    "date": s["date"],
                    "app_key": a["key"],
                    "label": a["label"],
                    "category": a["category"],
                    "seconds": a["seconds"],
                    "limit_seconds": a.get("limit_seconds") or 0,
                    "focus_score": s["focus"]["score"],
                    "agent_seconds": s["states"]["agent"],
                })
        return out
