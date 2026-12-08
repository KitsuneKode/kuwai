"""kuwai-lyrics: LRCLIB asked only over https with a timeout, the track only through urlencode, answers cached with a TTL and a bounded folder, and a calm "none" or "error" instead of a crash."""
import io
import json
import os
import socket
import time
import subprocess
import sys
import urllib.error
import urllib.parse
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "lib"))
import kuwai_lyrics as ly  # noqa: E402

SYNCED = {"id": 1, "trackName": "Slow Tide", "artistName": "Lanterns", "duration": 243, "instrumental": False,
          "plainLyrics": "one\ntwo", "syncedLyrics": "[00:01.00]one\n[00:02.00]two"}


class FakeResponse:
    def __init__(self, body: bytes):
        self.body = io.BytesIO(body)

    def read(self, n=-1):
        return self.body.read(n)

    def __enter__(self):
        return self

    def __exit__(self, *exc):
        return False


class Opener:
    def __init__(self, answers):
        self.answers = list(answers)
        self.calls = []

    def __call__(self, req, timeout=None):
        self.calls.append((req.full_url, timeout, dict(req.header_items())))
        a = self.answers.pop(0)
        if isinstance(a, BaseException):
            raise a
        return FakeResponse(json.dumps(a).encode() if not isinstance(a, bytes) else a)


def http404(url="https://lrclib.net/api/get"):
    return urllib.error.HTTPError(url, 404, "Not Found", {}, None)


def test_queries_are_https_urlencoded_and_drop_empty_fields():
    url = ly.get_url("Rock & Roll?", "AC/DC", "", 0)
    assert url.startswith("https://lrclib.net/api/get?")
    q = urllib.parse.parse_qs(urllib.parse.urlsplit(url).query)
    assert q == {"track_name": ["Rock & Roll?"], "artist_name": ["AC/DC"]}
    url = ly.get_url("a", "b", "c", 243)
    assert urllib.parse.parse_qs(urllib.parse.urlsplit(url).query)["duration"] == ["243"]
    assert "&x=1" not in ly.search_url("t&x=1", "a")


def test_fetch_refuses_plain_http_and_oversized_answers():
    with pytest.raises(ValueError):
        ly.fetch_json("http://lrclib.net/api/get", Opener([{}]))
    with pytest.raises(ValueError):
        ly.fetch_json("https://lrclib.net/api/get", Opener([b"x" * (ly.MAX_READ + 10)]))


def test_fetch_passes_the_five_second_timeout_and_a_user_agent():
    op = Opener([SYNCED])
    ly.fetch_json(ly.get_url("a", "b", "", 0), op)
    url, timeout, headers = op.calls[0]
    assert timeout == ly.TIMEOUT == 5
    assert headers.get("User-agent", "").startswith("kuwai-lyrics/")


def test_404_is_none_not_an_error():
    assert ly.fetch_json("https://lrclib.net/api/get", Opener([http404()])) is None


def test_synced_answer_from_get(tmp_path):
    op = Opener([SYNCED])
    out = ly.answer_for("Slow Tide", "Lanterns", "", 243, folder=str(tmp_path), opener=op, now=1000)
    assert out["status"] == "found" and out["synced"].startswith("[00:01.00]") and out["source"] == "lrclib"
    assert len(op.calls) == 1


def test_plain_only_get_still_tries_search_for_a_synced_one(tmp_path):
    plain = dict(SYNCED, syncedLyrics=None)
    op = Opener([plain, [dict(SYNCED, duration=600), dict(SYNCED, duration=244)]])
    out = ly.answer_for("Slow Tide", "Lanterns", "", 243, folder=str(tmp_path), opener=op, now=1000)
    assert out["synced"]
    assert len(op.calls) == 2 and "/api/search?" in op.calls[1][0]


def test_search_ignores_a_different_length_and_falls_back_to_plain(tmp_path):
    plain = dict(SYNCED, syncedLyrics=None)
    op = Opener([plain, [dict(SYNCED, duration=600)]])
    out = ly.answer_for("Slow Tide", "Lanterns", "", 243, folder=str(tmp_path), opener=op, now=1000)
    assert out["status"] == "found" and out["synced"] == "" and out["plain"] == "one\ntwo"


def test_nothing_anywhere_is_none(tmp_path):
    op = Opener([http404(), []])
    out = ly.answer_for("Unknown", "Nobody", "", 0, folder=str(tmp_path), opener=op, now=1000)
    assert out["status"] == "none"


def test_instrumental_is_found():
    assert ly.shape({"instrumental": True})["status"] == "found"


def test_timeout_and_network_errors_are_error_and_never_cached(tmp_path):
    for exc in (socket.timeout("timed out"), TimeoutError(), urllib.error.URLError("down"), OSError("reset")):
        out = ly.answer_for("a", "b", "", 0, folder=str(tmp_path), opener=Opener([exc]), now=1000)
        assert out["status"] == "error"
    assert not list(tmp_path.glob("*.json"))


def test_bad_json_is_an_error(tmp_path):
    out = ly.answer_for("a", "b", "", 0, folder=str(tmp_path), opener=Opener([b"<html>"]), now=1000)
    assert out["status"] == "error"


def test_cache_hit_skips_the_network(tmp_path):
    ly.answer_for("Slow Tide", "Lanterns", "", 243, folder=str(tmp_path), opener=Opener([SYNCED]), now=1000)
    op = Opener([])
    out = ly.answer_for("slow tide", "LANTERNS", "", 243, folder=str(tmp_path), opener=op, now=2000)
    assert out["source"] == "cache" and out["synced"] and not op.calls
    assert "at" not in out


def test_cache_ttl_found_vs_none(tmp_path):
    ly.answer_for("a", "b", "", 0, folder=str(tmp_path), opener=Opener([http404(), []]), now=0)
    op = Opener([SYNCED])
    out = ly.answer_for("a", "b", "", 0, folder=str(tmp_path), opener=op, now=ly.NONE_TTL + 1)
    assert op.calls and out["status"] == "found"
    op = Opener([SYNCED])
    ly.answer_for("a", "b", "", 0, folder=str(tmp_path), opener=op, now=ly.NONE_TTL + 2 + ly.FOUND_TTL - 10)
    assert not op.calls
    op = Opener([SYNCED])
    ly.answer_for("a", "b", "", 0, folder=str(tmp_path), opener=op, now=ly.NONE_TTL + 2 + ly.FOUND_TTL)
    assert op.calls


def test_a_corrupt_or_future_cache_entry_is_a_miss(tmp_path):
    key = ly.track_key("a", "b", "", 0)
    (tmp_path / (key + ".json")).write_text("{not json")
    op = Opener([SYNCED])
    ly.answer_for("a", "b", "", 0, folder=str(tmp_path), opener=op, now=1000)
    assert op.calls
    (tmp_path / (key + ".json")).write_text(json.dumps(dict(ly.shape(SYNCED), at=10 ** 12)))
    op = Opener([SYNCED])
    ly.answer_for("a", "b", "", 0, folder=str(tmp_path), opener=op, now=1000)
    assert op.calls


def test_eviction_keeps_the_newest_within_both_bounds(tmp_path):
    for i in range(10):
        p = tmp_path / f"{i:02d}.json"
        p.write_text("x" * 100)
        os.utime(p, (i, i))
    gone = ly.evict(str(tmp_path), max_files=6, max_bytes=10 ** 6)
    assert sorted(Path(g).name for g in gone) == [f"{i:02d}.json" for i in range(4)]
    gone = ly.evict(str(tmp_path), max_files=100, max_bytes=250)
    assert sorted(p.name for p in tmp_path.glob("*.json")) == ["08.json", "09.json"]
    assert ly.evict(str(tmp_path / "missing")) == []


def test_cache_folder_follows_xdg_and_is_private(tmp_path):
    assert ly.cache_dir({"XDG_CACHE_HOME": "/c", "HOME": "/h"}) == "/c/kuwai/lyrics"
    assert ly.cache_dir({"HOME": "/h"}) == "/h/.cache/kuwai/lyrics"
    folder = tmp_path / "kuwai" / "lyrics"
    ly.answer_for("a", "b", "", 0, folder=str(folder), opener=Opener([SYNCED]), now=1)
    assert oct(folder.stat().st_mode & 0o777) == "0o700"


def test_fields_are_cleaned_and_bounded_and_need_title_and_artist(tmp_path):
    assert ly.clean("a\x00b\x1bc") == "abc"
    assert len(ly.clean("x" * 1000)) == ly.MAX_FIELD
    op = Opener([])
    assert ly.answer_for("", "b", folder=str(tmp_path), opener=op)["status"] == "none"
    assert ly.answer_for("a", "  ", folder=str(tmp_path), opener=op)["status"] == "none"
    assert not op.calls


def test_the_command_prints_one_json_line_without_touching_the_network(tmp_path):
    env = {"PATH": "/usr/bin:/bin", "HOME": str(tmp_path), "XDG_CACHE_HOME": str(tmp_path / "cache")}
    folder = tmp_path / "cache" / "kuwai" / "lyrics"
    folder.mkdir(parents=True)
    key = ly.track_key("Slow Tide", "Lanterns", "", 243)
    (folder / (key + ".json")).write_text(json.dumps(dict(ly.shape(SYNCED), at=time.time())))
    out = subprocess.run([sys.executable, "-I", str(ROOT / "bin/kuwai-lyrics"), "--title", "Slow Tide", "--artist", "Lanterns", "--duration", "243"],
                         env=env, capture_output=True, text=True, timeout=20)
    assert out.returncode == 0, out.stderr
    line = json.loads(out.stdout)
    assert line["source"] == "cache" and line["status"] == "found"
