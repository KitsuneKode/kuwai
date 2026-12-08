"""Lyrics for what is playing, from LRCLIB (https://lrclib.net), asked for only
when the Lyrics view in Now Playing is open.

`kuwai-lyrics --title T --artist A [--album B] [--duration S]` prints one JSON
line: `{"status": "found"|"none"|"error", "synced": LRC, "plain": text,
"instrumental": bool, "source": "cache"|"lrclib"}`.

Answers are kept in `$XDG_CACHE_HOME/kuwai/lyrics/` under a hash of the track:
found ones for 30 days, "none" for one day, an error never. The folder is held
to 400 files and 8 MB, oldest first out. The network is asked over https only,
with a 5 s timeout and a 512 KB cap on what it reads; the track reaches the
query string only through urlencode.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import os
import sys
import time
import urllib.error
import urllib.parse
import urllib.request

API = "https://lrclib.net/api"
UA = "kuwai-lyrics/1.0 (https://github.com/KitsuneKode/kuwai)"
TIMEOUT = 5
MAX_READ = 512 * 1024
FOUND_TTL = 30 * 86400
NONE_TTL = 86400
MAX_FILES = 400
MAX_BYTES = 8 * 1024 * 1024
MAX_FIELD = 300


def cache_dir(env=None) -> str:
    env = os.environ if env is None else env
    base = env.get("XDG_CACHE_HOME") or os.path.join(env.get("HOME") or "/nonexistent", ".cache")
    return os.path.join(base, "kuwai", "lyrics")


def clean(value) -> str:
    if not isinstance(value, str):
        return ""
    text = "".join(ch for ch in value if ch == "\t" or ch >= " ").strip()
    return text[:MAX_FIELD]


def track_key(title: str, artist: str, album: str, duration: int) -> str:
    raw = "\x1f".join([title.casefold(), artist.casefold(), album.casefold(), str(duration)])
    return hashlib.sha256(raw.encode("utf-8")).hexdigest()


def query_url(path: str, params: dict) -> str:
    pairs = [(k, v) for k, v in params.items() if v not in ("", None, 0)]
    return API + "/" + path + "?" + urllib.parse.urlencode(pairs)


def get_url(title: str, artist: str, album: str, duration: int) -> str:
    return query_url("get", {"track_name": title, "artist_name": artist, "album_name": album, "duration": duration})


def search_url(title: str, artist: str) -> str:
    return query_url("search", {"track_name": title, "artist_name": artist})


def fetch_json(url: str, opener=None, timeout: float = TIMEOUT):
    if not url.startswith("https://"):
        raise ValueError("https only")
    opener = opener or urllib.request.urlopen
    req = urllib.request.Request(url, headers={"User-Agent": UA, "Accept": "application/json"})
    try:
        with opener(req, timeout=timeout) as resp:
            body = resp.read(MAX_READ + 1)
    except urllib.error.HTTPError as e:
        if e.code == 404:
            return None
        raise
    if len(body) > MAX_READ:
        raise ValueError("answer too large")
    return json.loads(body.decode("utf-8"))


def shape(record) -> dict:
    if not isinstance(record, dict):
        return {"status": "none", "synced": "", "plain": "", "instrumental": False}
    synced = record.get("syncedLyrics") if isinstance(record.get("syncedLyrics"), str) else ""
    plain = record.get("plainLyrics") if isinstance(record.get("plainLyrics"), str) else ""
    instrumental = record.get("instrumental") is True
    found = bool(synced.strip() or plain.strip() or instrumental)
    return {"status": "found" if found else "none", "synced": synced[:MAX_READ], "plain": plain[:MAX_READ], "instrumental": instrumental}


def best_match(results, duration: int):
    if not isinstance(results, list):
        return None
    usable = [r for r in results[:50] if isinstance(r, dict) and (r.get("syncedLyrics") or r.get("plainLyrics") or r.get("instrumental"))]
    if not usable:
        return None

    def rank(r):
        d = r.get("duration")
        off = abs(float(d) - duration) if duration and isinstance(d, (int, float)) else 0.0
        return (0 if r.get("syncedLyrics") else 1, off)

    pick = min(usable, key=rank)
    d = pick.get("duration")
    if duration and isinstance(d, (int, float)) and abs(float(d) - duration) > 10:
        return None
    return pick


def lookup(title: str, artist: str, album: str, duration: int, opener=None) -> dict:
    record = fetch_json(get_url(title, artist, album, duration), opener)
    answer = shape(record)
    if answer["status"] == "found" and (answer["synced"] or answer["instrumental"]):
        return answer
    found = shape(best_match(fetch_json(search_url(title, artist), opener), duration))
    if found["status"] == "found":
        return found
    return answer


def read_cache(folder: str, key: str, now: float):
    path = os.path.join(folder, key + ".json")
    try:
        with open(path, encoding="utf-8") as f:
            entry = json.load(f)
    except (OSError, ValueError):
        return None
    if not isinstance(entry, dict) or not isinstance(entry.get("at"), (int, float)):
        return None
    ttl = FOUND_TTL if entry.get("status") == "found" else NONE_TTL
    if now - entry["at"] > ttl or entry["at"] > now + 60:
        return None
    try:
        os.utime(path, (now, now))
    except OSError:
        pass
    return entry


def write_cache(folder: str, key: str, answer: dict, now: float) -> None:
    os.makedirs(folder, mode=0o700, exist_ok=True)
    path = os.path.join(folder, key + ".json")
    tmp = path + ".tmp"
    with open(tmp, "w", encoding="utf-8") as f:
        json.dump(dict(answer, at=now), f)
    os.replace(tmp, path)


def evict(folder: str, max_files: int = MAX_FILES, max_bytes: int = MAX_BYTES) -> list:
    try:
        names = [n for n in os.listdir(folder) if n.endswith(".json")]
    except OSError:
        return []
    files = []
    for n in names:
        p = os.path.join(folder, n)
        try:
            st = os.stat(p)
        except OSError:
            continue
        files.append((st.st_mtime, st.st_size, p))
    files.sort()
    total = sum(f[1] for f in files)
    gone = []
    while files and (len(files) > max_files or total > max_bytes):
        _, size, p = files.pop(0)
        try:
            os.unlink(p)
        except OSError:
            continue
        total -= size
        gone.append(p)
    return gone


def answer_for(title: str, artist: str, album: str = "", duration: int = 0, folder: str | None = None, opener=None, now: float | None = None) -> dict:
    title, artist, album = clean(title), clean(artist), clean(album)
    duration = duration if isinstance(duration, int) and 0 < duration < 86400 else 0
    if not title or not artist:
        return {"status": "none", "synced": "", "plain": "", "instrumental": False, "source": ""}
    folder = folder or cache_dir()
    now = time.time() if now is None else now
    key = track_key(title, artist, album, duration)
    hit = read_cache(folder, key, now)
    if hit is not None:
        hit.pop("at", None)
        return dict(hit, source="cache")
    try:
        answer = lookup(title, artist, album, duration, opener)
    except (OSError, ValueError, urllib.error.URLError, TimeoutError):
        return {"status": "error", "synced": "", "plain": "", "instrumental": False, "source": "lrclib"}
    try:
        write_cache(folder, key, answer, now)
        evict(folder)
    except OSError:
        pass
    return dict(answer, source="lrclib")


def main(argv=None) -> int:
    ap = argparse.ArgumentParser(prog="kuwai-lyrics", description="Lyrics for a track from LRCLIB, cached.")
    ap.add_argument("--title", required=True)
    ap.add_argument("--artist", required=True)
    ap.add_argument("--album", default="")
    ap.add_argument("--duration", type=int, default=0)
    args = ap.parse_args(argv)
    out = answer_for(args.title, args.artist, args.album, args.duration)
    sys.stdout.write(json.dumps(out) + "\n")
    return 0
