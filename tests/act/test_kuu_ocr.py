import io
import json
import subprocess
import sys
from pathlib import Path

import pytest

from common import ROOT

pytest.importorskip("PIL")
from PIL import Image, ImageDraw, ImageFont
import kuwai_kuu_ocr as ocr


def run(png, width=480, height=160):
    result = subprocess.run(
        [sys.executable, "-I", str(ROOT / "lib/kuwai_kuu_ocr.py"), str(width), str(height)],
        input=png, capture_output=True, env={}, timeout=7, check=True,
    )
    assert not result.stderr
    return json.loads(result.stdout)["items"]


def encode(image):
    stream = io.BytesIO()
    image.save(stream, "PNG")
    return stream.getvalue()


def test_lines_filter_noise_rejoin_fragments_and_scale_outwards():
    tsv = """5\t1\t1\t1\t1\t1\t11\t21\t40\t16\t95.5\tError:
5\t1\t2\t1\t1\t1\t56\t20\t52\t16\t91\tmodule
5\t1\t2\t1\t1\t2\t114\t20\t61\t19\t90\tmissing
5\t1\t2\t1\t1\t3\t190\t20\t9\t16\t5\tnoise
5\t1\t3\t1\t1\t1\t300\t20\t60\t16\t90\tRetry
5\t1\t3\t1\t2\t1\t300\t40\t60\t16\t46\tunsure
5\t1\t4\t1\t1\t1\t-2\t60\t80\t16\t90\toutside
5\t1\t4\t1\t1\t2\t390\t60\t80\t16\t90\toutside
5\t1\t4\t1\t1\t3\t0\t60\t80\t16\tnan\tinvalid
5\t1\t4\t1\t1\t4\t0\t60\t80\t16\toops\tinvalid"""
    assert ocr.lines(tsv, (400, 100), (200, 75)) == [
        {"text": "Error: module missing", "role": "line", "rect": [5, 15, 83, 15]},
        {"text": "Retry", "role": "line", "rect": [150, 15, 30, 12]},
    ]


def test_bad_input_and_hidden_pixels():
    assert run(b"not a PNG") == []
    assert run(encode(Image.new("L", (ocr.MAX_SIDE + 1, 8)))) == []
    image = Image.new("RGBA", (480, 160))
    ImageDraw.Draw(image).text((10, 20), "Invisible", fill=(255, 255, 255, 0))
    assert run(encode(image)) == []


@pytest.mark.parametrize("background, ink, scale", [(245, 30, 1), (24, 220, 2)])
def test_synthetic_window(background, ink, scale):
    if not all(Path("/usr/bin", name).exists() for name in ("setpriv", "tesseract")):
        pytest.skip("local OCR unavailable")
    langs = subprocess.check_output(["/usr/bin/tesseract", "--list-langs"], env={}, timeout=3)
    if b"eng" not in langs.splitlines():
        pytest.skip("English model unavailable")
    image = Image.new("L", (480 * scale, 160 * scale), background)
    draw = ImageDraw.Draw(image)
    font = ImageFont.load_default(size=16 * scale)
    draw.text((40 * scale, 20 * scale), "Error: module missing", font=font, fill=ink)
    draw.text((80 * scale, 90 * scale), "Open settings", font=font, fill=ink)
    items = run(encode(image))
    for phrase, left, top in [("module missing", 40, 20), ("Open settings", 80, 90)]:
        item = next(item for item in items if phrase in item["text"])
        x, y, w, h = item["rect"]
        assert abs(x - left) <= 3 and top <= y <= top + 7
        assert 80 <= w <= 200 and 10 <= h <= 22
