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


def test_saving_or_moving_a_link_again_keeps_its_words(store):
    from kuwai_bucket_job import run
    run(dict(op="save", text="Great type https://a.test"), store)
    run(dict(op="save", text="Ask about the price https://a.test"), store)
    run(dict(op="save", text="Ask about the price https://a.test"), store)
    item, = store.read()["items"]
    assert item["text"] == "Great type https://a.test\n\nAsk about the price https://a.test"
    run(dict(op="save", key="replicate", text="https://a.test"), store)
    with store.edit() as s:
        s["items"][1]["note"] = "Mine"
    sent = {item["id"]: store.read()["items"][1]["when"]}
    run({"op": "move", "from": "inbox", "key": "replicate", "ids": sent}, store)
    item, = store.read()["items"]
    assert item["bucket"] == "replicate" and "Great type" in item["text"] and item["note"] == "Mine"
    big = "\n\n".join(f"{n}" + "a" * 40000 for n in range(2))
    for part in big.split("\n\n"):
        run(dict(op="save", key="replicate", text=part + " https://a.test"), store)
    everything = "".join(i["text"] for i in store.read()["items"])
    assert all(part in everything for part in big.split("\n\n")) and "Great type" in everything


def test_undo_after_saving_the_same_link_again(store):
    from kuwai_bucket_job import run
    uid, = run(dict(op="save", text="Menu https://a.test"), store)["ids"]
    run(dict(op="change", action="note", key="inbox", id=uid, value="Precious"), store)
    run(dict(op="change", action="delete", key="inbox", id=uid), store)
    run(dict(op="save", text="https://a.test"), store)
    run(dict(op="change", action="undo", key="inbox"), store)
    item, = store.read()["items"]
    assert item["note"] == "Precious" and item["text"] == "Menu https://a.test"
    assert not store.read().get("trash")


def test_a_list_of_links_is_only_links(store):
    from kuwai_bucket_job import run
    links = "\n".join(f"https://site{n}.test/post" for n in range(30))
    assert run(dict(op="save", text=links), store)["label"] == "30 links → Inbox"
    assert not any(i["text"] for i in store.read()["items"])
    assert run(dict(op="page", query="site17"), store)["total"] == 1
    run(dict(op="save", text="Compare:\nhttps://one.test\nhttps://two.test"), store)
    assert store.read()["items"][1]["text"].startswith("Compare")


def test_phone_pictures(store, tmp_path):
    from PIL import Image
    import kuwai_bucket_job as job
    photo, mark = tmp_path / "a.jpg", tmp_path / "b.png"
    Image.new("RGB", (4284, 5712), "teal").save(photo)
    ink = Image.new("RGBA", (40, 40))
    ink.paste("black", (10, 10, 30, 30))
    ink.save(mark)
    job.run(dict(op="save", paths=[str(photo), str(mark)]), store)
    saved, big = (Image.open(store.picture(i["picture"])) for i in store.read()["items"])
    assert max(big.size) == 1600
    assert min(saved.getpixel((1, 1))) > 240 and max(saved.getpixel((20, 20))) < 20
    with pytest.raises(b.Told, match="20 pictures"):
        job.run(dict(op="save", paths=[str(mark)] * 21), store)


def test_an_interrupted_save_leaves_nothing_behind(store, monkeypatch):
    with store.edit() as s:
        b.add(s, "inbox", [dict(picture=store.save_picture(b"kept"))], "Test")
    names = {p.name for p in store.media.iterdir()}
    original = b.atomic
    def cut(path, content):
        if path == store.path:
            os._exit(0)
        original(path, content)
    child = os.fork()
    if not child:
        b.atomic = cut
        with store.edit() as s:
            b.add(s, "inbox", [dict(picture=store.save_picture(b"half"))], "Test")
    os.waitpid(child, 0)
    (store.root / ".tmphalf").write_bytes(b"x")
    (store.media / "holiday.jpg").write_bytes(b"theirs")
    (store.media / ("a" * 64 + ".jpg")).write_bytes(b"from an older copy")
    with store.edit():
        pass
    assert {p.name for p in store.media.iterdir()} == names | {"holiday.jpg", "a" * 64 + ".jpg"}
    assert not list(store.root.glob(".tmp*")) and store.read()["items"]


def test_previews_leave_room_for_saving(store, monkeypatch):
    import kuwai_bucket_job as job
    import kuwai_bucket_preview as p
    monkeypatch.setattr(b, "LIMIT", 40000)
    monkeypatch.setattr(p, "timed", lambda url: (dict(title="T", description="D", readable="word " * 3200), None))
    with store.edit() as s:
        s["fetch"] = True
        rows = b.add(s, "inbox", [dict(url=f"https://a{n}.test") for n in range(8)], "Phone")
    for row in rows:
        job.preview(store, row["id"])
    items = store.read()["items"]
    assert all(i["title"] == "T" for i in items) and 0 < sum(bool(i["readable"]) for i in items) < 8
    job.run(dict(op="save", text="Still room " + "a" * 3000), store)


def test_a_full_or_damaged_library_says_so(store, monkeypatch):
    import subprocess
    import sys
    import kuwai_bucket_job as job
    def said(**request):
        done = subprocess.run([sys.executable, job.__file__], input=json.dumps(request) + "\n", capture_output=True, text=True)
        return json.loads(done.stdout)["label"]
    monkeypatch.setattr(b, "LIMIT", 100)
    with pytest.raises(b.Told, match="full"):
        job.run(dict(op="save", text="a" * 200), store)
    monkeypatch.undo()
    monkeypatch.setenv("XDG_DATA_HOME", str(store.root.parent.parent))
    monkeypatch.setenv("PYTHONPATH", os.path.dirname(b.__file__))
    assert said(op="save", text=" ".join(f"https://a{n}.test" for n in range(201))) == "Save up to 200 links at a time."
    store.path.write_bytes(b'{"version":1,"items":[{"id"')
    assert said(op="page") == "Couldn’t open Buckets."
    assert said(op="import", path="/nonexistent") == "Couldn’t import. Check the file."
    assert said(op="save", text="More").startswith("Couldn’t save.")
    assert store.path.read_bytes() == b'{"version":1,"items":[{"id"'


def test_moving_one_item_keeps_where_new_ones_go(store):
    from kuwai_bucket_job import run
    ids = run(dict(op="save", text="https://a.test"), store)["ids"]
    row, = run(dict(op="page"), store)["rows"]
    assert ids == {row["id"]: row["when"]}
    run({"op": "move", "from": "inbox", "key": "templates", "ids": ids, "once": True}, store)
    assert store.read()["last"] == "inbox" and store.read()["items"][0]["bucket"] == "templates"


def test_a_title_stays_on_one_line_in_reading_order(store):
    from kuwai_bucket_job import run
    with store.edit() as s:
        item, = b.add(s, "inbox", [dict(url="https://a.test")], "Tab\u202elet")
        item.update(title="One\u2028two\u2029three\x0b\u202egnp.exe\u2066", note="up\u0085down")
    row, = run(dict(op="page"), store)["rows"]
    assert row["title"] == "One two three gnp.exe" and row["note"] == "up down"


def test_the_panel_by_keyboard():
    import shutil
    import subprocess
    import tempfile
    if any(shutil.which(name) is None for name in ("qs", "bwrap", "dbus-run-session")):
        pytest.skip("needs qs, bwrap and dbus-run-session")
    tool = Path(__file__).resolve().parents[2] / "bin/kuwai-ui-test"
    with tempfile.TemporaryDirectory(prefix="kuwai-buckets-") as out:
        run = subprocess.run([str(tool), "--case", "buckets", "--backend", "x11", "--output", out], capture_output=True, text=True, timeout=240)
        if run.returncode == 2:
            pytest.skip("sandbox unqualified: " + run.stdout.strip())
        assert run.returncode == 0, (Path(out) / "runtime.log").read_text()[-2000:]


def test_receiving_text_needs_a_link_or_a_click(store):
    from kuwai_bucket_job import run
    message = dict(op="receive", text="example-pass-193!", source="Phone")
    assert not run(message, store).get("ids")
    assert not store.path.exists()
    saved = run(dict(message, op="save"), store)
    assert "note" in saved["label"] and store.read()["items"][0]["text"] == message["text"]


def test_only_each_links_line_is_automatic(store):
    from kuwai_bucket_job import run
    with store.edit() as state:
        state["last"] = "templates"
    text = "private\r\nSea https://a.test https://b.test\nprivate\u2028Sky https://c.test\nprivate"
    result = run(dict(op="receive", text=text), store)
    assert result["moreText"] and "3 links" in result["label"] and "Templates" in result["label"]
    assert "private" not in store.path.read_text()
    sky, sea, other = store.read()["items"]
    assert sky["text"] == "Sky https://c.test"
    assert sea["text"] == other["text"] == "Sea https://a.test https://b.test"
    run(dict(op="save", text=text, key=result["key"]), store)
    assert any(text in i["text"] for i in store.read()["items"])


@pytest.mark.parametrize("ext", ["HEIC", "heif"])
def test_phone_heif(store, tmp_path, ext):
    import shutil
    import subprocess
    from PIL import Image
    from kuwai_bucket_job import run
    if not shutil.which("heif-enc"):
        pytest.skip("heif-enc is needed to make an iPhone picture")
    source, photo = tmp_path / "source.jpg", tmp_path / ("holiday." + ext)
    frame = Image.new("RGB", (120, 64), "red")
    frame.paste("blue", (60, 0, 120, 64))
    exif = Image.Exif()
    exif[270] = "private caption"
    frame.save(source, exif=exif)
    subprocess.run(["heif-enc", "--rotate-cw", "90", str(source), "-o", str(photo)],
                   capture_output=True, timeout=15, check=True)
    assert b"private caption" in photo.read_bytes()
    run(dict(op="save", paths=[str(photo)]), store)
    item, = store.read()["items"]
    saved = store.picture(item["picture"])
    assert b"private caption" not in saved.read_bytes()
    with Image.open(saved) as image:
        assert image.size == (64, 120) and image.format == "JPEG"
        assert image.getpixel((32, 10))[0] > 200 and image.getpixel((32, 110))[2] > 200
        assert not image.getexif() and "icc_profile" not in image.info


def test_heif_decoder_missing(store, tmp_path, monkeypatch):
    import shutil
    from kuwai_bucket_job import run
    path = tmp_path / "missing.heic"
    path.write_bytes(b"1234ftypheic")
    monkeypatch.setattr(shutil, "which", lambda name: None)
    with pytest.raises(b.Told, match="imagemagick"):
        run(dict(op="save", paths=[str(path)]), store)
    assert not store.path.exists()


def test_heif_rejects_excess_pixels_and_untrusted_output(monkeypatch):
    from types import SimpleNamespace
    import kuwai_bucket_heif as decoder
    monkeypatch.setattr(decoder.shutil, "which", lambda name: name)
    monkeypatch.setattr(decoder, "Path", lambda path: SimpleNamespace(is_file=lambda: True))
    monkeypatch.setattr(decoder, "decode", lambda source, probe: b"8000 7000" if probe else pytest.fail("decoded"))
    with pytest.raises(b.Told, match="megapixels"):
        decoder.convert(b"")
    for bad in (b"P6\n2000 1\n255\n", b"P6\n2 2\n255\nabc", b"not pixels"):
        monkeypatch.setattr(decoder, "decode", lambda source, probe: b"120 64" if probe else bad)
        with pytest.raises(ValueError):
            decoder.convert(b"")


@pytest.mark.parametrize("header", ["", "KB1|Templates|"])
def test_import_skips_large_records_and_keeps_following_links(store, tmp_path, header):
    from kuwai_bucket_job import run
    path = tmp_path / "links.txt"
    path.write_text(f"{header}https://a.test https://b.test\n{header}" + "x" * 65537 + f"\n{header}https://c.test")
    job = dict(op="import", path=str(path))
    result = run(job, store)
    assert result["skipped"] == 1 and "Imported 3" in result["label"] and "1 skipped" in result["label"]
    assert all(i["bucket"] == ("templates" if header else "inbox") for i in store.read()["items"])
    assert run(job, store)["skipped"] == 1 and len(store.read()["items"]) == 3


def test_plain_import_does_not_turn_unrelated_lines_into_notes(store, tmp_path):
    from kuwai_bucket_job import run
    path = tmp_path / "links.txt"
    path.write_text("private\nSee https://a.test https://b.test\nhttps://c.test")
    with store.edit() as state:
        state["last"] = "templates"
    result = run(dict(op="import", path=str(path)), store)
    assert result["skipped"] == 1 and "private" not in store.path.read_text()
    assert len(store.read()["items"]) == 3 and all(i["bucket"] == "templates" for i in store.read()["items"])


def test_cleanup_refuses_links_and_paths_outside_downloads(monkeypatch, tmp_path):
    import kuwai_phone as phone
    from kuwai_bucket_job import remove_copies
    folder = tmp_path / "incoming"
    folder.mkdir(mode=0o700)
    monkeypatch.setattr(phone, "downloads", lambda: folder)
    outside = tmp_path / "a.txt"
    outside.write_text("keep")
    alias = folder / "a.txt"
    alias.symlink_to(outside)
    copies = [dict(name="../a.txt", stamp=phone.copy_stamp(outside.stat())),
              dict(name=alias.name, stamp=phone.copy_stamp(alias.lstat()))]
    assert remove_copies(copies)["remaining"] == 2
    assert alias.is_symlink() and outside.read_text() == "keep"


@pytest.mark.parametrize("existing", [True, False])
def test_undo_one_move_restores_both_buckets(store, existing):
    from kuwai_bucket_job import run
    if existing:
        run(dict(op="save", text="Original https://a.test", key="templates"), store)
    ids = run(dict(op="save", text="New https://a.test"), store)["ids"]
    with store.edit() as s:
        s["items"][0].update(note="Mine", done=True)
    before = store.read()
    run({"op": "move", "from": "inbox", "key": "templates", "ids": ids, "once": True}, store)
    assert run(dict(op="page"), store)["undo"]
    assert run(dict(op="change", action="undo", key="inbox"), store)["key"] == "inbox"
    assert store.read() == before


def test_receipt_confirms_full_text_after_explicit_save(store):
    from kuwai_bucket_job import run
    text = "extra\nSee https://a.test"
    first = run(dict(op="receive", text=text), store)
    assert first["moreText"] and "extra" not in store.path.read_text()
    saved = run(dict(op="save", key=first["key"], text=text, fullText=True), store)
    assert saved["label"] == "1 link → Inbox · Full text saved"
    assert store.read()["items"][0]["text"] == text
