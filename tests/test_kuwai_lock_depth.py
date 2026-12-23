import json
import os
from pathlib import Path
import stat
import subprocess
import sys

import pytest

np = pytest.importorskip("numpy")
Image = pytest.importorskip("PIL.Image")
from PIL import ImageDraw  # noqa: E402

ROOT = Path(__file__).resolve().parents[1]
TOOL = ROOT / "bin/kuwai-lock-depth"


def cut(picture, cache):
    r = subprocess.run([sys.executable, str(TOOL), str(picture)], env={"PATH": "/usr/bin", "HOME": str(cache), "XDG_CACHE_HOME": str(cache)},
                       capture_output=True, text=True, timeout=60)
    assert r.returncode == 0, r.stderr
    assert len(r.stdout.splitlines()) == 1
    return json.loads(r.stdout)


def hill(path, bird=False, wire=False):
    px = Image.new("RGB", (640, 360))
    d = ImageDraw.Draw(px)
    for y in range(360):
        d.line((0, y, 640, y), fill=(120 + y // 6, 160 + y // 8, 210))
    d.polygon([(0, 360), (0, 300), (200, 260), (320, 120), (440, 260), (640, 290), (640, 360)], fill=(30, 40, 30))
    if bird:
        d.ellipse((90, 60, 104, 66), fill=(10, 10, 10))
    if wire:
        d.line((500, 0, 500, 300), fill=(20, 20, 20), width=1)
    px.save(path)
    return path


def test_a_hill_against_the_sky_is_cut_out(tmp_path):
    got = cut(hill(tmp_path / "hill.png"), tmp_path / "c")
    assert got["ok"] and len(got["cover"]) == 36 and {len(r) for r in got["cover"]} == {64}
    assert got["cover"][30][32] == "9" and got["cover"][3][32] == "0" and got["cover"][16][5] == "0"
    with Image.open(got["mask"]) as mask:
        alpha = np.asarray(mask.getchannel("A"))
    h, w = alpha.shape
    assert alpha[int(h * .9), w // 2] == 255 and alpha[int(h * .1), w // 2] == 0


def test_a_bird_in_the_sky_never_covers_the_clock(tmp_path):
    got = cut(hill(tmp_path / "bird.png", bird=True, wire=True), tmp_path / "c")
    assert got["ok"]
    assert "".join(got["cover"][:10]).strip("0") == ""


@pytest.mark.parametrize("why", ["flat", "busy"])
def test_a_picture_with_nothing_or_everything_in_front_says_so(tmp_path, why):
    if why == "flat":
        px = Image.new("RGB", (640, 360), (40, 60, 90))
    else:
        px = Image.fromarray(np.random.default_rng(4).integers(0, 255, (360, 640, 3), dtype=np.uint8))
    px.save(tmp_path / "p.png")
    assert cut(tmp_path / "p.png", tmp_path / "c") == {"ok": False, "why": why}


def test_a_broken_or_missing_file_is_unreadable_not_a_crash(tmp_path):
    (tmp_path / "bad.jpg").write_bytes(b"\xff\xd8 not a picture")
    assert cut(tmp_path / "bad.jpg", tmp_path / "c")["why"] == "unreadable"
    assert cut(tmp_path / "gone.jpg", tmp_path / "c")["why"] == "unreadable"


def test_the_answer_is_kept_and_a_changed_picture_is_cut_again(tmp_path):
    p, c = hill(tmp_path / "hill.png"), tmp_path / "c"
    first = cut(p, c)
    mask = Path(first["mask"])
    made = mask.stat().st_mtime_ns
    assert cut(p, c) == first and mask.stat().st_mtime_ns == made
    assert stat.S_IMODE(mask.parent.stat().st_mode) == 0o700
    os.utime(p, ns=(1, 1))
    assert cut(p, c)["mask"] != first["mask"]
    Path(first["mask"]).unlink()
