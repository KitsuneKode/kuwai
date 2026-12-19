import hashlib
import os
import runpy
import subprocess
import time
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[2]


@pytest.fixture
def cover():
    return runpy.run_path(str(ROOT / "bin/kuwai-cover"))


def test_cover_fetch_verifies_content_and_replaces_bad_cached_data(tmp_path, monkeypatch, cover):
    from PIL import Image
    source = "https://is1-ssl.mzstatic.com/music/{w}x{h}bb.jpg"
    key = hashlib.md5(source.encode(),usedforsecurity=False).hexdigest()
    (tmp_path / key).write_text("<html>expired</html>")
    called = []
    def run(argv,**opts):
        called.append(argv)
        assert argv[-1].endswith("/600x600bb.jpg")
        assert "--max-filesize" in argv and "--proto" in argv
        Image.new("RGB",(16,16),"red").save(argv[argv.index("--output")+1],"PNG")
        return subprocess.CompletedProcess(argv,0,b"200")
    monkeypatch.setattr(subprocess,"run",run)
    assert cover["fetch"](source,tmp_path) == tmp_path / key
    assert cover["fetch"](source,tmp_path) == tmp_path / key
    assert len(called) == 1
    assert not cover["source"]("file:///private")
    for userinfo in ("user", "user:pw", ":pw"):
        assert not cover["source"](f"https://{userinfo}@example.invalid/a")


def test_budget_retains_newest_and_does_not_prune_unrelated_files(tmp_path, cover):
    assert cover["CAP"] == 50 * 1024 * 1024
    for key, size, seconds in [("a",2,90),("b",cover["CAP"]-1,60),("c",1,0)]:
        file = tmp_path / (key * 32)
        with file.open("wb") as stream:
            stream.truncate(size)
        os.utime(file,(time.time(),time.time()-seconds))
    (tmp_path/"personal").touch()
    cover["prune"](tmp_path)
    assert sorted(p.name for p in tmp_path.iterdir()) == ["b"*32,"c"*32,"personal"]


def test_failed_requests_never_install_an_error_page(tmp_path, cover, monkeypatch):
    calls = []
    def send(argv,**kwargs):
        calls.append(argv)
        Path(argv[argv.index("--output")+1]).write_bytes(b"<html>broken</html>")
        return subprocess.CompletedProcess(argv,0,b"200")
    monkeypatch.setattr(subprocess,"run",send)
    monkeypatch.setattr(time,"sleep",lambda delay: None)
    assert cover["fetch"]("https://example.org/cover",tmp_path) is None
    assert len(calls)==2 and not list(tmp_path.iterdir())
