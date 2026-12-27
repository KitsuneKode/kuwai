"""kuwai-clip store: a password manager's copy never reaches history or disk, text and images keep budgets of their own, and an oversized copy is drained, not kept."""
import io
import os
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "lib"))
import kuwai_clipstore as cs  # noqa: E402

PNG = b"\x89PNG\r\n\x1a\n" + b"\x00" * 64


def stubs(tmp_path, types="text/plain;charset=utf-8\ntext/plain\n"):
    bindir = tmp_path / "bin"
    bindir.mkdir(exist_ok=True)
    db = tmp_path / "db"
    db.mkdir(exist_ok=True)
    (tmp_path / "types").write_text(types)
    scripts = {
        "wl-paste": f'[ "$1" = --list-types ] && cat "{tmp_path}/types"',
        "cliphist": f"""db="{db}"
case "$1" in
  store) n=$(( $(ls "$db" | wc -l) + 1 )); while [ -e "$db/$n" ]; do n=$((n + 1)); done; cat > "$db/$n" ;;
  list) ls "$db" | sort -rn | while read -r i; do printf '%s\\tpreview\\n' "$i"; done ;;
  delete) read -r line; rm -f "$db/${{line%%	*}}" ;;
  wipe) rm -f "$db"/* ;;
esac""",
    }
    for name, body in scripts.items():
        p = bindir / name
        p.write_text("#!/bin/bash\n" + body + "\n")
        p.chmod(0o755)
    env = {"HOME": str(tmp_path / "home"), "PATH": f"{bindir}:/usr/bin:/bin"}
    return env, db


def store(env, data, state=None):
    e = dict(env)
    if state:
        e["CLIPBOARD_STATE"] = state
    return subprocess.run([str(ROOT / "bin/kuwai-clip"), "store"], input=data, env=e, capture_output=True, timeout=20)


def everything_under(path):
    out = b""
    for d, _dirs, files in os.walk(path):
        for f in files:
            try:
                out += Path(d, f).read_bytes()
            except OSError:
                pass
    return out


def test_a_password_managers_copy_is_never_stored_or_written(tmp_path):
    secret = b"hunter2-correct-horse-battery"
    env, db = stubs(tmp_path, types="text/plain\nx-kde-passwordManagerHint\n")
    r = store(env, secret)
    assert r.returncode == 0
    assert list(db.iterdir()) == []
    assert secret not in everything_under(tmp_path / "home"), "not even a temporary file"
    assert b"secret" in r.stderr


def test_wl_paste_saying_sensitive_is_enough_without_asking_for_types(tmp_path):
    env, db = stubs(tmp_path)
    (tmp_path / "bin/wl-paste").write_text("#!/bin/sh\nexit 1\n")
    assert store(env, b"sk-test-123", state="sensitive").returncode == 0
    assert store(env, b"anything", state="clear").returncode == 0
    assert list(db.iterdir()) == []


def test_ordinary_copies_are_stored_once_and_blank_ones_never(tmp_path):
    env, db = stubs(tmp_path)
    store(env, b"hello")
    store(env, b"hello")
    store(env, b"   \n\t ")
    store(env, b"")
    assert [p.read_bytes() for p in db.iterdir()] == [b"hello"]


def test_unavailable_mime_types_never_allow_a_private_copy_through(tmp_path):
    env, db = stubs(tmp_path, types="")
    assert store(env, b"private").returncode == 0
    (tmp_path / "bin/wl-paste").write_text("#!/bin/sh\nexit 1\n")
    assert store(env, b"private").returncode == 0
    assert not list(db.iterdir())


def test_types_that_mark_a_secret():
    assert cs.is_secret(["text/plain", "x-kde-passwordManagerHint"])
    assert cs.is_secret(["application/x-password-manager"])
    assert cs.is_secret([], "sensitive") and cs.is_secret([], "CLEAR\n")
    assert not cs.is_secret(["text/plain", "UTF8_STRING", "image/png"], "data")
    assert not cs.is_secret([], "")


def test_an_oversized_copy_is_drained_without_being_kept(tmp_path):
    env, db = stubs(tmp_path)
    big = b"a" * (cs.BUDGETS["text"]["item"] + 10)
    r = store(env, big)
    assert r.returncode == 0 and b"too-big" in r.stderr
    assert list(db.iterdir()) == []
    data, total = cs.read_capped(io.BytesIO(b"x" * 1000), cap=100)
    assert len(data) == 101 and total == 1000
    assert cs.drain(io.BytesIO(b"y" * 5000)) == 5000
    assert cs.read_capped(io.BytesIO(b"z" * 10), cap=-1) == (b"", 10)


def test_an_image_may_be_larger_than_any_text():
    assert cs.fits("image", cs.BUDGETS["text"]["item"] * 4)
    assert not cs.fits("text", cs.BUDGETS["text"]["item"] + 1)
    assert not cs.fits("image", cs.BUDGETS["image"]["item"] + 1)
    assert not cs.fits("text", 0)
    assert cs.READ_CAP == cs.BUDGETS["image"]["item"]


def test_kinds_come_from_the_bytes():
    assert cs.kind_of(PNG[:16]) == "image"
    assert cs.kind_of(b"\xff\xd8\xff\xe0rest") == "image"
    assert cs.kind_of(b"RIFF\x00\x00\x00\x00WEBPVP8 ") == "image"
    assert cs.kind_of(b"\x00\x00\x00\x1cftypavif") == "image"
    assert cs.kind_of(b"just some words") == "text"


def test_budgets_evict_oldest_of_a_kind_and_never_the_other_kind():
    budgets = {"text": {"item": 10, "total": 10}, "image": {"item": 100, "total": 150}}
    ledger = {"9": ("image", 100), "8": ("text", 4), "7": ("image", 100), "6": ("text", 4), "5": ("text", 4), "4": ("image", 10)}
    live = ["9", "8", "7", "6", "5", "4", "3"]
    assert cs.evict(live, ledger, budgets) == ["7", "5"], "newest kept; the second image and the third text go; the small old image still fits"
    assert cs.evict(["3", "2"], ledger, budgets) == [], "entries the ledger doesn't know count as nothing"


def test_screenshots_never_push_text_out_of_history(tmp_path, monkeypatch):
    monkeypatch.setattr(cs, "BUDGETS", {"text": {"item": 1000, "total": 3000}, "image": {"item": 5000, "total": 9000}})
    monkeypatch.setattr(cs, "READ_CAP", 5000)
    env, db = stubs(tmp_path)
    monkeypatch.setenv("PATH", env["PATH"])
    monkeypatch.delenv("CLIPBOARD_STATE", raising=False)
    cache = tmp_path / "cache"
    ledger = tmp_path / "data" / "sizes.tsv"
    thumbs = cache / "thumbs"
    thumbs.mkdir(parents=True)
    for n in range(3):
        assert cs.store(io.BytesIO(f"line {n} ".encode() * 50), str(cache), str(ledger), env={}) == "stored"
    for n in range(4):
        result = cs.store(io.BytesIO(PNG + bytes([n]) * 4000), str(cache), str(ledger), env={})
        assert result.startswith("stored")
    kinds = sorted(cs.kind_of(p.read_bytes()[:16]) for p in db.iterdir())
    assert kinds.count("text") == 3, "every line of text survived the screenshots"
    assert kinds.count("image") == 2, "only as many images as their own budget holds"
    rows = ledger.read_text().splitlines()
    assert all(len(r.split("\t")) == 3 for r in rows) and len(rows) == 5
    assert oct(ledger.stat().st_mode & 0o777) == "0o600"


def test_eviction_removes_the_evicted_entrys_thumbnails(tmp_path, monkeypatch):
    monkeypatch.setattr(cs, "BUDGETS", {"text": {"item": 1000, "total": 3000}, "image": {"item": 5000, "total": 5000}})
    monkeypatch.setattr(cs, "READ_CAP", 5000)
    env, db = stubs(tmp_path)
    monkeypatch.setenv("PATH", env["PATH"])
    cache = tmp_path / "cache"
    (cache / "thumbs").mkdir(parents=True)
    ledger = tmp_path / "sizes.tsv"
    cs.store(io.BytesIO(PNG + b"a" * 4000), str(cache), str(ledger), env={})
    first = next(db.iterdir()).name
    (cache / "thumbs" / f"{first}.png").write_bytes(b"thumb")
    (cache / "thumbs" / f"{first}1.png").write_bytes(b"other entry")
    assert cs.store(io.BytesIO(PNG + b"b" * 4000), str(cache), str(ledger), env={}) == "stored evicted 1"
    assert not (cache / "thumbs" / f"{first}.png").exists()
    assert (cache / "thumbs" / f"{first}1.png").exists()


def test_a_ledger_with_junk_lines_is_read_safely(tmp_path):
    p = tmp_path / "sizes.tsv"
    p.write_text("1\ttext\t10\n../x\ttext\t5\n2\tvideo\t9\n3\timage\tbig\n4\timage\t20\n")
    assert cs.read_ledger(str(p)) == {"1": ("text", 10), "4": ("image", 20)}
    assert cs.read_ledger(str(tmp_path / "missing")) == {}


def test_wipe_forgets_the_ledger(tmp_path):
    env, db = stubs(tmp_path)
    store(env, b"hello")
    ledger = tmp_path / "home/.local/share/kuwai-data/clipboard/sizes.tsv"
    assert ledger.exists()
    subprocess.run([str(ROOT / "bin/kuwai-clip"), "wipe"], env=env, timeout=10)
    assert not ledger.exists()


def test_the_copy_time_stamp_skips_a_secret(tmp_path):
    env, db = stubs(tmp_path)
    e = dict(env, CLIPBOARD_STATE="sensitive")
    r = subprocess.run([str(ROOT / "bin/kuwai-clip"), "stamp"], input=b"pw", env=e, capture_output=True, timeout=10)
    assert r.returncode == 0
    assert not (tmp_path / "home/.local/share/kuwai-data/clipboard/times.tsv").exists()


def test_short_prefix_reads_keep_images_and_cap_text():
    class ShortPrefix(io.BytesIO):
        def read(self, n):
            return super().read(1 if self.tell() < 16 else n)

    for prefix in (b"RIFF0000WEBP", b"not an image"):
        data = prefix + b"x" * (2 << 20)
        stream = ShortPrefix(data)
        kept, size = cs.read_capped(stream)
        assert size == stream.tell() == len(data)
        assert kept == (data if prefix.startswith(b"RIFF") else data[:(1 << 20) + 1])


def test_batch_delete_validates_first_and_retries_single_line_cliphist(tmp_path):
    env, db = stubs(tmp_path)
    thumbs = Path(env["HOME"]) / ".cache/kuwai/clip/thumbs"
    thumbs.mkdir(parents=True)
    for key in ("1", "2", "10"):
        (db / key).touch()
        (thumbs / (key + ".png")).touch()
    cmd = [ROOT / "bin/kuwai-clip", "delete", "1"]
    assert subprocess.run(cmd + ["bad"], env=env).returncode == 2
    assert (db / "1").exists()
    subprocess.run(cmd + ["2"], env=env, check=True)
    assert sorted(p.name for p in db.iterdir()) == ["10"]
    assert sorted(p.name for p in thumbs.iterdir()) == ["10.png"]


def test_sweep_throttles_and_ignores_symlinks(tmp_path):
    for folder in ("thumbs", "open", "edit"):
        (tmp_path / folder).mkdir()
    old = tmp_path / "thumbs/old.png"
    old.touch()
    os.utime(old, (1, 1))
    link = tmp_path / "open/link"
    link.symlink_to(old)
    (tmp_path / "edit").rename(tmp_path / "outside")
    (tmp_path / "edit").symlink_to(tmp_path / "outside")
    saved = tmp_path / "outside/keep"
    saved.touch()
    os.utime(saved, (1, 1))
    cs.sweep(tmp_path)
    assert saved.exists() and link.is_symlink() and not old.exists()
    old.touch()
    os.utime(old, (1, 1))
    cs.sweep(tmp_path)
    assert old.exists()


def test_eviction_falls_back_for_single_line_cliphist(tmp_path, monkeypatch):
    env, db = stubs(tmp_path)
    monkeypatch.setenv("PATH", env["PATH"])
    for key in ("1", "2", "3"):
        (db / key).touch()
    assert cs.delete_entries(["1", "2"]) == {"1", "2"}
    assert [p.name for p in db.iterdir()] == ["3"]


def test_store_stamps_only_successful_copies_and_retries_after_failure(tmp_path):
    env, db = stubs(tmp_path)
    tool = tmp_path / "bin/cliphist"
    body = tool.read_text()
    tool.write_text("#!/bin/sh\nexit 1\n")
    history = tmp_path / "home/.local/share/kuwai-data/clipboard/times.tsv"
    store(env, b"demo")
    assert not history.exists()
    tool.write_text(body)
    store(env, b"demo")
    store(env, b"demo")
    store(env, b"private", state="sensitive")
    store(env, PNG)
    assert len(list(db.iterdir())) == 2
    stamps = [row.split("\t") for row in history.read_text().splitlines()]
    assert [k for k, _ in stamps] == ["1", "2"]
    assert all(t.isdigit() and len(t) == 13 for _, t in stamps)
    assert history.stat().st_mode & 0o777 == 0o600
    unit = (ROOT / "systemd/kuwai-clipboard.service").read_text()
    assert unit.count("--watch") == 2 and '" stamp' not in unit


def test_two_stores_cannot_stamp_the_same_head(tmp_path):
    env, db = stubs(tmp_path)
    tool = tmp_path / "bin/cliphist"
    tool.write_text(tool.read_text().replace('list) ls', 'list) sleep 0.15; ls'))
    copies = [subprocess.Popen([ROOT / "bin/kuwai-clip", "store"], stdin=subprocess.PIPE, env=env) for _ in range(2)]
    for p, data in zip(copies, (b"one", PNG)):
        p.stdin.write(data)
        p.stdin.close()
    assert all(p.wait(timeout=10) == 0 for p in copies)
    folder = tmp_path / "home/.local/share/kuwai-data/clipboard"
    assert {row.split("\t")[0] for row in (folder / "times.tsv").read_text().splitlines()} == {"1", "2"}
    assert {k: v[0] for k, v in cs.read_ledger(folder / "sizes.tsv").items()} == {
        file.name: cs.kind_of(file.read_bytes()) for file in db.iterdir()}
