"""Which coding agents are working right now, judged from their own fresh signals."""
import datetime as dt
import json
from functools import lru_cache
import os
import sqlite3
from pathlib import Path

from .identity import normalize_agent_provider

HOOK_QUIET_S = 600
KITTYMUX_MAX_AGE_S = 60
T3_QUIET_S = 300
T3_ACTIVE = ("preparing", "starting", "running")
T3_WAIT_TOOLS = ("*t3_thread_wait", "*delegate_task")


def parse_timestamp(val):
    if val is None or val == "":
        return None
    if isinstance(val, (int, float)):
        v = float(val)
        return v / 1000.0 if v > 1e12 else v
    if isinstance(val, str):
        try:
            v = float(val)
            return v / 1000.0 if v > 1e12 else v
        except ValueError:
            pass
        try:
            iso = val[:-1] + "+00:00" if val.endswith("Z") else val
            return dt.datetime.fromisoformat(iso).timestamp()
        except ValueError:
            return None
    return None


def process_started(pid):
    try:
        st = Path(f"/proc/{int(pid)}/stat").read_text()
        return int(st[st.rindex(")") + 2:].split()[19])
    except (OSError, ValueError, IndexError, TypeError):
        return None


def hook_entry_alive(item):
    pid, start = item.get("pid"), item.get("pid_start")
    if not isinstance(pid, int) or not isinstance(start, int):
        return True
    return process_started(pid) == start


def hook_providers(doc, now_s, max_age_s):
    found = set()
    if not isinstance(doc, dict):
        return found
    for item in doc.get("agents") or []:
        if not isinstance(item, dict) or item.get("state") != "working":
            continue
        ts = parse_timestamp(item.get("updated_at") or item.get("published_at") or doc.get("t"))
        if ts is None or not 0 <= now_s - ts <= max_age_s:
            continue
        if not hook_entry_alive(item):
            continue
        found.add(normalize_agent_provider(item.get("agent") or item.get("provider") or "agent"))
    return found


def t3_server_alive(userdata):
    try:
        pid = int(json.loads((Path(userdata) / "server-runtime.json").read_text()).get("pid"))
        os.kill(pid, 0)
        return True
    except (OSError, ValueError, TypeError, AttributeError):
        return False


T3_QUERY = """
SELECT r.provider,
       COALESCE(json_extract(r.payload_json, '$.workStartedAt'), json_extract(r.payload_json, '$.startedAt'), r.requested_at),
       (SELECT MAX(ti.updated_at) FROM orchestration_v2_projection_turn_items ti WHERE ti.run_id = r.run_id),
       EXISTS (SELECT 1 FROM orchestration_v2_projection_turn_items ti
               WHERE ti.run_id = r.run_id AND ti.status = 'running'
                 AND NOT (ti.type = 'dynamic_tool' AND (json_extract(ti.payload_json, '$.toolName') GLOB ?
                                                     OR json_extract(ti.payload_json, '$.toolName') GLOB ?))),
       EXISTS (SELECT 1 FROM orchestration_v2_projection_turn_items ti
               WHERE ti.run_id = r.run_id AND ti.status IN ('running', 'waiting') AND ti.type = 'dynamic_tool'
                 AND (json_extract(ti.payload_json, '$.toolName') GLOB ? OR json_extract(ti.payload_json, '$.toolName') GLOB ?))
FROM orchestration_v2_projection_runs r
WHERE r.status IN ('preparing', 'starting', 'running')
  AND COALESCE(json_extract(r.payload_json, '$.silent'), 0) != 1
"""


def _file_version(path):
    try:
        st = path.stat()
    except FileNotFoundError:
        return None
    return st.st_dev, st.st_ino, st.st_size, st.st_mtime_ns, st.st_ctime_ns


@lru_cache(maxsize=1)
def _active_runs(db, version):
    conn = sqlite3.connect(f"{db.absolute().as_uri()}?mode=ro", uri=True, timeout=2)
    try:
        return tuple(conn.execute(T3_QUERY, T3_WAIT_TOOLS + T3_WAIT_TOOLS))
    finally:
        conn.close()


def t3_providers(userdata, now_s, quiet_s=T3_QUIET_S):
    found = set()
    db = Path(userdata) / "statev2.sqlite"
    if not db.is_file() or not t3_server_alive(userdata):
        return found
    try:
        version = tuple(_file_version(db.with_name(db.name + suffix)) for suffix in ("", "-wal", "-journal"))
        rows = _active_runs(db, version)
    except (OSError, sqlite3.Error):
        return found
    for provider, started, last_item, busy, waiting_on_child in rows:
        if waiting_on_child and not busy:
            continue
        stamps = [t for t in (parse_timestamp(started), parse_timestamp(last_item)) if t is not None]
        if not stamps or now_s - max(stamps) > quiet_s:
            continue
        found.add(normalize_agent_provider(provider or "t3"))
    return found


def working_providers(state_home, t3_userdata, now_s):
    found = set()
    for rel, max_age in (("kittymux/agents.json", KITTYMUX_MAX_AGE_S), ("kuwai/desktop-agents.json", HOOK_QUIET_S)):
        p = Path(state_home) / rel
        try:
            found |= hook_providers(json.loads(p.read_text()), now_s, max_age)
        except (OSError, ValueError, TypeError):
            continue
    found |= t3_providers(t3_userdata, now_s)
    return sorted(found)
