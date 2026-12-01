"""SQLite WAL persistence, timezone-safe bucket rollups, crash recovery, and queries."""
import datetime as dt
import os
import sqlite3
from pathlib import Path
from zoneinfo import ZoneInfo

from .identity import category_for, label_for

SCHEMA = """
CREATE TABLE IF NOT EXISTS app (
  id INTEGER PRIMARY KEY,
  key TEXT NOT NULL UNIQUE,
  category TEXT NOT NULL DEFAULT 'uncategorized'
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

CREATE TABLE IF NOT EXISTS coverage_gap (
  id INTEGER PRIMARY KEY,
  start_utc_us INTEGER NOT NULL,
  end_utc_us INTEGER,
  reason TEXT NOT NULL,
  CHECK (end_utc_us IS NULL OR end_utc_us >= start_utc_us)
) STRICT;
"""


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
        next_local = (day_start.date() + dt.timedelta(days=1))
        next_day_dt = dt.datetime(next_local.year, next_local.month, next_local.day, 0, 0, 0, tzinfo=tz)
        next_day_utc = int(next_day_dt.astimezone(dt.timezone.utc).timestamp() * 1_000_000)
        if next_day_utc <= cur:
            next_day_utc = cur + 86_400_000_000
        step_end = min(end_utc_us, next_day_utc)
        day_buckets.append((day_start_utc, step_end - cur))
        cur = step_end

    return hour_buckets, day_buckets


class ScreenTimeStore:
    def __init__(self, path=None, *, overrides=None, desktop_dirs=None):
        self.path = Path(path) if path else default_db_path()
        self.overrides = overrides or {}
        self.desktop_dirs = desktop_dirs
        self.path.parent.mkdir(parents=True, exist_ok=True)
        os.chmod(self.path.parent, 0o700)
        self.conn = sqlite3.connect(str(self.path), isolation_level=None)
        if self.path.exists():
            os.chmod(self.path, 0o600)
        self.conn.execute("PRAGMA foreign_keys = ON")
        self.conn.execute("PRAGMA journal_mode = WAL")
        self.conn.execute("PRAGMA synchronous = FULL")
        self.conn.execute("PRAGMA busy_timeout = 5000")
        self.conn.executescript(SCHEMA)

    def close(self):
        self.conn.close()

    def ensure_app(self, app_key):
        row = self.conn.execute("SELECT id FROM app WHERE key = ?", (app_key,)).fetchone()
        if row:
            return row[0]
        cat = category_for(app_key, overrides=self.overrides, desktop_dirs=self.desktop_dirs)
        cur = self.conn.execute("INSERT OR IGNORE INTO app(key, category) VALUES (?, ?)", (app_key, cat))
        if cur.lastrowid and cur.rowcount:
            return cur.lastrowid
        return self.conn.execute("SELECT id FROM app WHERE key = ?", (app_key,)).fetchone()[0]

    def set_category(self, app_key, category):
        with self.conn:
            app_id = self.ensure_app(app_key)
            self.conn.execute("UPDATE app SET category = ? WHERE id = ?", (category, app_id))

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
        start_utc = anchor_utc + (start_us - anchor_mono)
        end_utc = anchor_utc + (end_us - anchor_mono)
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
        return True

    def commit_batch(self, epoch_id, closed_segments, gaps, open_span):
        self.conn.execute("BEGIN IMMEDIATE")
        try:
            for seg in closed_segments:
                app_id = self.ensure_app(seg.app_key)
                self._insert_segment_tx(epoch_id, app_id, seg.start_us, seg.end_us, seg.end_reason)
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
                WHERE rowid IN (
                  SELECT s.rowid FROM segment s
                  JOIN capture_epoch e ON e.id = s.epoch_id
                  WHERE (e.anchor_utc_us + (s.end_us - e.anchor_mono_us)) < ?
                )
                """,
                (seg_cut,),
            ) if False else self.conn.execute(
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
            self.conn.execute("DELETE FROM coverage_gap WHERE end_utc_us IS NOT NULL AND end_utc_us < ?", (seg_cut,))
            self.conn.execute("COMMIT")
        except Exception:
            self.conn.execute("ROLLBACK")
            raise

    def clear_all(self):
        self.conn.execute("BEGIN IMMEDIATE")
        try:
            for tbl in ("open_span", "segment", "app_rollup", "coverage_gap", "capture_epoch"):
                self.conn.execute(f"DELETE FROM {tbl}")
            self.conn.execute("COMMIT")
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

    def day_summary(self, date_obj, zone_name):
        tz = ZoneInfo(zone_name)
        day_start = dt.datetime(date_obj.year, date_obj.month, date_obj.day, 0, 0, 0, tzinfo=tz)
        next_date = date_obj + dt.timedelta(days=1)
        day_end = dt.datetime(next_date.year, next_date.month, next_date.day, 0, 0, 0, tzinfo=tz)
        start_utc = int(day_start.astimezone(dt.timezone.utc).timestamp() * 1_000_000)
        end_utc = int(day_end.astimezone(dt.timezone.utc).timestamp() * 1_000_000)

        apps = {}
        hours = {}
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
            entry = apps.setdefault(key, {"key": key, "label": label_for(key), "category": cat, "seconds": 0.0})
            entry["seconds"] += used_us / 1_000_000
            hours[b_utc] = hours.get(b_utc, 0.0) + used_us / 1_000_000

        live = self._open_contribution()
        if live and live["zone"] == zone_name:
            h_buckets, _ = split_utc_by_local_buckets(live["start_utc"], live["end_utc"], zone_name)
            for b_utc, dur in h_buckets:
                if start_utc <= b_utc < end_utc:
                    entry = apps.setdefault(
                        live["key"],
                        {"key": live["key"], "label": label_for(live["key"]), "category": live["category"], "seconds": 0.0},
                    )
                    entry["seconds"] += dur / 1_000_000
                    hours[b_utc] = hours.get(b_utc, 0.0) + dur / 1_000_000

        gap_rows = self.conn.execute(
            """
            SELECT start_utc_us, end_utc_us, reason FROM coverage_gap
            WHERE start_utc_us < ? AND (end_utc_us IS NULL OR end_utc_us > ?)
            ORDER BY start_utc_us
            """,
            (end_utc, start_utc),
        ).fetchall()

        app_list = sorted(apps.values(), key=lambda x: -x["seconds"])
        for a in app_list:
            a["seconds"] = round(a["seconds"], 1)
        total_s = round(sum(a["seconds"] for a in app_list), 1)
        cats = {}
        for a in app_list:
            cats[a["category"]] = round(cats.get(a["category"], 0.0) + a["seconds"], 1)

        hourly_series = []
        cursor = start_utc
        while cursor < end_utc:
            local_h = dt.datetime.fromtimestamp(cursor / 1_000_000, tz=dt.timezone.utc).astimezone(tz)
            hourly_series.append({
                "bucket_utc_us": cursor,
                "hour": local_h.hour,
                "offset": local_h.strftime("%z"),
                "seconds": round(hours.get(cursor, 0.0), 1),
            })
            cursor += 3_600_000_000

        return {
            "date": date_obj.isoformat(),
            "zone": zone_name,
            "total_seconds": total_s,
            "apps": app_list,
            "categories": dict(sorted(cats.items(), key=lambda kv: -kv[1])),
            "hours": hourly_series,
            "gaps": [{"start_utc_us": s, "end_utc_us": e, "reason": r} for s, e, r in gap_rows],
        }

    def week_summary(self, end_date, zone_name, days=7):
        day_rows = []
        totals_by_app = {}
        for i in range(days - 1, -1, -1):
            d = end_date - dt.timedelta(days=i)
            s = self.day_summary(d, zone_name)
            day_rows.append({"date": s["date"], "total_seconds": s["total_seconds"], "gap_count": len(s["gaps"])})
            for a in s["apps"]:
                cur = totals_by_app.setdefault(
                    a["key"], {"key": a["key"], "label": a["label"], "category": a["category"], "seconds": 0.0}
                )
                cur["seconds"] = round(cur["seconds"] + a["seconds"], 1)
        apps = sorted(totals_by_app.values(), key=lambda x: -x["seconds"])
        total = round(sum(d["total_seconds"] for d in day_rows), 1)
        return {
            "zone": zone_name,
            "days": day_rows,
            "total_seconds": total,
            "daily_average_seconds": round(total / max(1, days), 1),
            "apps": apps,
        }
