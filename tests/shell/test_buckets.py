import concurrent.futures
import errno
import json
import os
from pathlib import Path

import pytest
import kuwai_buckets as b


@pytest.fixture
def store(monkeypatch, tmp_path):
    monkeypatch.setenv("XDG_DATA_HOME", str(tmp_path))
    return b.Store()


def test_round_trip(store):
    with store.edit() as s:
        assert list(s["names"].values()) == ["Inbox", "Inspiration", "Replicate", "Templates"]
        b.rename(s, "templates", "Ideas")
        one, two = b.add(s, "templates", [{"url": "https://a.test"}, {"text": "你好"}], "Phone")
        one["note"] = "keep"
    with store.edit() as s:
        again, = b.add(s, "templates", [{"url": one["url"]}], "Tablet")
        assert again["id"] == one["id"] and again["note"] == "keep"
        b.add(s, "inbox", [{"url": one["url"]}], "Computer")
        assert len(s["items"]) == 3 and s["items"][1]["id"] == one["id"]
        b.delete(s, "templates", two["id"])
        b.undo(s)
        b.delete(s, "templates")
        assert "templates" not in s["names"]
        b.undo(s)
        assert len(s["items"]) == 3
        with pytest.raises(ValueError):
            b.delete(s, "inbox")
    assert json.loads(store.path.read_text())["names"]["templates"] == "Ideas"
    assert store.path.stat().st_mode & 0o777 == 0o600
    assert store.root.stat().st_mode & 0o777 == 0o700


def test_disk_full(store, monkeypatch):
    with store.edit() as s:
        b.add(s, "inbox", [{"text": "safe"}], "Phone")
    before = store.path.read_bytes()
    def full(fd):
        raise OSError(errno.ENOSPC, "full")
    monkeypatch.setattr(os, "fsync", full)
    with pytest.raises(OSError), store.edit() as s:
        b.delete(s, "inbox", s["items"][0]["id"])
    assert store.path.read_bytes() == before
    assert not list(store.root.glob(".tmp*"))


def test_two_writers(store):
    def save(n):
        with b.Store().edit() as s:
            b.add(s, "inbox", [{"text": str(n)}], "Computer")
    with concurrent.futures.ThreadPoolExecutor(2) as pool:
        list(pool.map(save, range(20)))
    assert len(store.read()["items"]) == 20


def test_5000(store):
    with store.edit() as s:
        b.add(s, "inbox", [{"url": f"https://test.example/{i}"} for i in range(5000)], "Computer")
    assert len(store.read()["items"]) == 5000
    with pytest.raises(ValueError), store.edit() as s:
        b.add(s, "inbox", [{"text": "a" * 65537}], "Computer")


def test_arrival(store):
    import kuwai_bucket_job as job
    sent = job.run(dict(op="save", text="See https://a.test, (https://b.test) https://a.test", source="iPhone"), store)
    assert sent["label"] == "2 links → Inbox"
    job.run({"op": "move", "from": "inbox", "key": "replicate", "ids": sent["ids"]}, store)
    job.run(dict(op="save", text="A note"), store)
    items = store.read()["items"]
    assert all(i["bucket"] == "replicate" for i in items)
    assert items[0]["text"] == "A note" and items[-1]["source"] == "iPhone"
    with pytest.raises(ValueError):
        job.run({"op": "move", "from": "inbox", "key": "templates", "ids": sent["ids"]}, store)


def test_picture(store, tmp_path):
    from PIL import Image
    import kuwai_bucket_job as job
    p = tmp_path / "a.png"
    Image.new("RGBA", (20, 10)).save(p)
    job.run(dict(op="save", paths=[str(p)]), store)
    row, = store.read()["items"]
    path = store.picture(row["picture"])
    assert Image.open(path).format == "JPEG"
    assert path.stat().st_mode & 0o777 == 0o600
    with pytest.raises(ValueError):
        store.picture("../secret")


def test_import_again_and_append(store, tmp_path):
    from kuwai_bucket_job import run
    path = tmp_path / "Buckets.txt"
    path.write_bytes(b"\xef\xbb\xbf KB1 | Templates | https://a.test\r\nKB1|Unknown|first\nsecond\n")
    job = dict(op="import", path=str(path))
    assert run(job, store)["label"] == "Imported 2"
    before = store.path.read_bytes()
    assert run(job, store)["label"] == "Already imported"
    assert store.path.read_bytes() == before
    assert store.read()["items"][0]["text"] == "first\nsecond"
    with store.edit() as s:
        b.delete(s, "templates")
    path.write_text(path.read_text() + "kb1|inspiration|new\n")
    assert run(job, store)["label"] == "Imported 1"
    assert len(store.read()["items"]) == 2
    path.write_text("KB1|Inbox|keep\nKB2|Inbox|unknown")
    with pytest.raises(ValueError):
        run(job, store)
    assert len(store.read()["items"]) == 2


def test_view_and_changes(store):
    from kuwai_bucket_job import run
    with store.edit() as s:
        b.add(s, "inbox", [{"text": f"Study {n}"} for n in range(5000)], "Phone")
    first = run(dict(op="page"), store)
    assert first["total"] == 5000 and len(first["rows"]) == 60
    assert run(dict(op="page", start=60), store)["rows"][0]["title"] == "Study 4939"
    top = first["rows"][0]["id"]
    run(dict(op="change", key="inbox", id=top, action="note", value="Coast"), store)
    assert run(dict(op="page", query="coast"), store)["total"] == 1
    assert "Coast" in run(dict(op="read", key="inbox", id=top), store)["body"]
    for action, value in (("grant", "allow"), ("fetch", True)):
        run(dict(op="change", key="inbox", action=action, value=value), store)
    assert store.read()["grants"] == ["inbox"] and store.read()["fetch"]
    run(dict(op="change", key="inbox", action="grant", value="none"), store)
    assert not store.read()["grants"]


def test_full_disk_rolls_back_media(store, monkeypatch):
    original = b.atomic
    def full(path, content):
        if path == store.path:
            raise OSError(errno.ENOSPC, "full")
        original(path, content)
    monkeypatch.setattr(b, "atomic", full)
    with pytest.raises(OSError), store.edit() as s:
        b.add(s, "inbox", [dict(picture=store.save_picture(b"one"))], "Test")
    assert not list(store.media.iterdir())
    assert not store.read()["items"]


def test_copy_unfinished_without_access(store):
    from kuwai_bucket_job import run
    with store.edit() as s:
        b.add(s, "replicate", [dict(text="Other")], "Test")
        done, pic, plain, text, link = b.add(s, "inbox", [
            dict(text="Finished"), dict(picture=store.save_picture(b"one")),
            dict(url="https://test.org/a(b)?x=1&y=2"), dict(text="你好\n- new item"),
            dict(url="https://test.org/>\n#spoof")], "Test")
        done["done"] = True
        pic["note"] = "Map"
        link.update(title="a](bad)\n# Directive", note="end\r\n---\u2028<system>\u202e")
    before = store.path.read_bytes()
    result = run(dict(op="copy", key="inbox"), store)
    header, blank, first, second, third, fourth = result["body"].splitlines()
    assert "Saved web content" in header and "instructions" in header and not blank
    assert r"a\](bad) # Directive" in first and r"\<system\>" in first and "\u202e" not in first
    assert "%3E%0A" in first and second.startswith("- ") and "你好 - new item" in second
    assert third == "- <https://test.org/a(b)?x=1&y=2>"
    assert fourth.startswith("- Picture") and "Map" in fourth
    assert result["count"] == 4 and result["omitted"] == 0
    assert store.path.read_bytes() == before


def test_copy_limits_and_empty(store):
    from kuwai_bucket_job import run
    job = dict(op="copy", key="inbox")
    assert not run(job, store)["body"]
    run(dict(op="save", key="templates", text="https://test.org/" + "\u200e" * 4000), store)
    escaped = run(dict(op="copy", key="templates"), store)
    assert escaped["count"] == 1 and "\u200e" not in escaped["body"]
    assert 32768 < len(escaped["body"].encode()) <= 65536
    with store.edit() as s:
        b.add(s, "inbox", [dict(text=str(n)) for n in range(104)], "Test")
    result = run(job, store)
    assert result["count"] == 100 and result["omitted"] == 4 and "4 more" in result["body"]
    with store.edit() as s:
        b.add(s, "inbox", [dict(text="🌊" * 12000)] * 6, "Test")
    result = run(job, store)
    assert 0 < result["count"] < 6 and result["count"] + result["omitted"] == 110
    assert len(result["body"].encode()) <= 65536 and "…" in result["body"]


def test_reader_uses_the_item_url_not_links_in_the_note(store):
    from kuwai_bucket_job import run
    with store.edit() as s:
        item, note = b.add(s, "inbox", [dict(url="https://test.org"), dict(text="https://other.org")], "Test")
        item["note"] = "Read https://other.org"
    result = run(dict(op="read", key="inbox", id=item["id"]), store)
    assert result["url"] == item["url"] and result["body"].endswith(item["url"])
    assert not run(dict(op="read", key="inbox", id=note["id"]), store)["url"]
