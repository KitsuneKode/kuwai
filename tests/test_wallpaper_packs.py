import hashlib
import json
import os
import shutil
import subprocess
import sys
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "lib"))
from look import packs


@pytest.fixture
def pack_environment(tmp_path, monkeypatch):
    repo = tmp_path / "repo"
    for name in ("bin", "themes"):
        (repo / name).mkdir(parents=True)
    (repo / "lib").symlink_to(ROOT / "lib", target_is_directory=True)
    helper = repo / "bin/kuwai-wallpacks"
    shutil.copy2(ROOT / "bin/kuwai-wallpacks", helper)
    data_root = tmp_path / "data"
    fake_bin = tmp_path / "bin"
    fake_bin.mkdir()
    monkeypatch.setenv("XDG_DATA_HOME", str(data_root))
    monkeypatch.setenv("PATH", f"{fake_bin}:{os.environ['PATH']}")
    monkeypatch.setenv("PACK_DATA", str(data_root))
    stub = fake_bin / "curl"
    stub.write_text("""#!/usr/bin/env python3
import os
import sys
from pathlib import Path

args = sys.argv[1:]
assert args[0] == "--disable"
assert args[args.index("--proto") + 1] == "=https"
assert "--location" not in args
output = Path(args[args.index("--output") + 1])
root = Path(os.environ["PACK_DATA"]) / "kuwai-data/wallpaper-packs"
assert not list(root.glob("test-pack-*"))
if args[-1].endswith("/two.jpg") and os.getenv("FAKE_CURL") == "interrupt":
    output.write_bytes(b"w")
    sys.exit(18)
output.write_bytes(b"wrong" if os.getenv("FAKE_CURL") == "mismatch" else b"wall!")
""")
    stub.chmod(0o755)

    pack = {"id": "test-pack", "name": "Test pack", "images": [
        {"file": f"{name}.jpg", "name": name, "bytes": 5, "sha256": hashlib.sha256(b"wall!").hexdigest(),
         "url": f"https://upload.wikimedia.org/wikipedia/commons/a/ab/{name}.jpg",
         "page": f"https://commons.wikimedia.org/wiki/File:{name}.jpg", "licence": "PD", "author": "NASA"}
        for name in ("one", "two")
    ]}
    manifest = repo / packs.MANIFEST
    manifest.write_text(json.dumps([pack]))

    def invoke(*args):
        return subprocess.run([str(helper), *args], capture_output=True, text=True, timeout=10)

    return repo, pack, invoke


@pytest.mark.parametrize("failure", ["mismatch", "interrupt"])
def test_pack_visibility_is_atomic_and_download_can_retry(pack_environment, monkeypatch, failure):
    repo, pack, invoke = pack_environment
    assert not json.loads(invoke("list").stdout)[0]["installed"]
    monkeypatch.setenv("FAKE_CURL", failure)
    failed = invoke("download", pack["id"])
    assert failed.returncode == 1
    assert not packs.install_path(pack).exists()
    assert packs.installed_walls(repo) == []
    assert not list(packs.data_dir().glob(".test-pack-*/"))

    monkeypatch.delenv("FAKE_CURL")
    success = invoke("download", pack["id"])
    assert success.returncode == 0, success.stderr
    assert [json.loads(line)["done"] for line in success.stdout.splitlines()] == [0, 1, 2]
    assert json.loads(invoke("list").stdout)[0]["installed"]
    assert [wall["name"] for wall in packs.installed_walls(repo)] == ["one", "two"]
    assert "NASA (PD)" in (packs.install_path(pack) / "CREDITS.txt").read_text()
    assert invoke("download", pack["id"]).returncode == 0


@pytest.mark.parametrize("field,value", [
    ("licence", "personal"),
    ("url", "https://wallhaven.cc/w/unknown"),
    ("url", "http://upload.wikimedia.org/wikipedia/commons/a/ab/one.jpg"),
    ("sha256", "a" * 40),
])
def test_invalid_asset_cannot_be_listed_or_downloaded(pack_environment, field, value):
    repo, pack, invoke = pack_environment
    pack["images"][0][field] = value
    (repo / packs.MANIFEST).write_text(json.dumps([pack]))
    listed = invoke("list")
    assert listed.returncode == 1
    assert listed.stdout == ""
    assert invoke("download", pack["id"]).returncode == 1
    assert not packs.data_dir().exists()


PAIRS = ("Curves", "Kanazawa", "Moon reeds", "Mountain", "Paper fold", "Water eaves")
SINGLES = {"Chikugo evening": "night", "Mount Fuji": "day", "Small waves": "day", "Steppe night": "night", "Susuki grass": "day"}


def test_the_pictures_that_come_with_kuwai():
    walls = packs.own_walls(ROOT)
    assert {w["name"]: w["variant"] for w in walls} == {
        **{f"{name}, {phase}": phase for name in PAIRS for phase in ("day", "night")}, **SINGLES}
    paths = [Path(w["path"]) for w in walls]
    assert all(p.read_bytes()[8:12] == b"WEBP" and p.stat().st_size < 500_000 for p in paths)
    assert sum(p.stat().st_size for p in paths) < 7_000_000
    assert packs.installed_walls(ROOT)[:len(walls)] == walls


def test_every_picture_that_comes_with_kuwai_is_credited():
    folder = ROOT / packs.OWN
    ours, others = (folder / "CREDITS.txt").read_text().split("By other people")
    entries = {block.split()[0]: block for block in others.split("\n\n") if block.strip("\n").startswith("  ")}
    stems = {p.stem.rpartition("-")[0] for p in folder.glob("*.webp")}
    assert {"paper-fold", "water-eaves", "moon-reeds"} | set(entries) == stems
    assert all(name in ours for name in stems - set(entries))
    for name, block in entries.items():
        assert " by " in block and "Licence" in block and "https://" in block.split("Source", 1)[1], name
    for name, licence in (("mountain", "by-sa/4.0"), ("curves", "by-sa/3.0")):
        assert licence in entries[name] and "Changed" in entries[name] and "The changed pictures are under CC BY-SA" in entries[name]


def test_a_picture_without_its_other_half_has_no_day_or_night_in_its_name(tmp_path):
    folder = tmp_path / packs.OWN
    folder.mkdir(parents=True)
    for name in ("mount-fuji-light", "old-pond-dark", "tide-dark", "tide-light", "notes"):
        (folder / f"{name}.webp").touch()
    assert [(w["name"], w["variant"]) for w in packs.own_walls(tmp_path)] == [
        ("Mount Fuji", "day"), ("Old pond", "night"), ("Tide, night", "night"), ("Tide, day", "day")]
