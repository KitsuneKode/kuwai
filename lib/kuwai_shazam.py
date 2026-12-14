"""Keep one row per SongRec track without discarding its detection count."""
import fcntl
import hashlib
import json
import os
from pathlib import Path
import sys
import tempfile


def entry_id(row):
    track = row["track"]
    raw = f"{row.get('timestamp', 0)}:{track.get('key', '')}:{track.get('subtitle', 'Unknown')}:{track.get('title', 'Unknown')}"
    return row.get("id") or hashlib.sha256(raw.encode()).hexdigest()


def compact(rows):
    by_key = {}
    for row in sorted(rows, key=lambda r: r.get("timestamp", 0)):
        row["id"] = entry_id(row)
        key = str(row["track"].get("key") or "").strip().lower()
        key = ("song", key) if key else ("unkeyed", len(by_key))
        older = by_key.get(key)
        if older:
            row["count"] = older.get("count", 1) + row.get("count", 1)
            for field in ("track", "original"):
                previous = older.get(field) or {}
                if previous:
                    row[field] = {**previous, **{k: v for k, v in (row.get(field) or {}).items() if v}}
            if (older.get("original") or {}).get("track"):
                current = row["original"].get("track") or {}
                row["original"]["track"] = {**older["original"]["track"], **{k: v for k, v in current.items() if v}}
        by_key[key] = row
    return sorted(by_key.values(), key=lambda r: r.get("timestamp", 0))


def change(path, action, arg):
    with path.with_suffix(".lock").open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        original = path.read_bytes()
        rows = [json.loads(line) for line in original.splitlines() if line.strip()]
        before = len(rows)
        if action == "save":
            new = json.load(sys.stdin)
            window = int(arg)
            if window and any(r["track"].get("key") == new["track"]["key"]
                              and 0 <= new["timestamp"] - r.get("timestamp", 0) <= window for r in rows):
                return 2
            rows.append(new)
        result = compact(rows)
        if action == "delete":
            result = [r for r in result if r["id"] != arg]
        elif action == "prune":
            print(f"History: {before} -> {len(result)} songs")
        elif action != "save":
            raise ValueError("unknown history action")
        data = b"".join((json.dumps(row, ensure_ascii=False, separators=(",", ":")) + "\n").encode() for row in result)
        if data == original:
            return 0
        if action == "prune" and original:
            with tempfile.NamedTemporaryFile(dir=path.parent, prefix="history-before-", suffix=".jsonl.bak", delete=False) as backup:
                backup.write(original)
                backup.flush()
                os.fsync(backup.fileno())
                print(f"Original: {backup.name}")
        with tempfile.NamedTemporaryFile(dir=path.parent, delete=False) as tmp:
            tmp.write(data)
            tmp.flush()
            os.fsync(tmp.fileno())
        try:
            if path.read_bytes() != original:
                raise RuntimeError("history changed; retry")
            os.replace(tmp.name, path)
        finally:
            Path(tmp.name).unlink(missing_ok=True)
        return 0


if __name__ == "__main__":
    sys.exit(change(Path(sys.argv[1]), sys.argv[2], sys.argv[3] if len(sys.argv) > 3 else ""))
