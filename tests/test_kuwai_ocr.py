"""kuwai-ocr: the text in an image or a PDF, read by tools it is handed (all fakes here)."""
import shutil
import subprocess
import sys
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[1]
OCR = ROOT / "bin/kuwai-ocr"


def tool(tools, name, body):
    p = tools / name
    p.write_text("#!/bin/sh\n" + body)
    p.chmod(0o755)


@pytest.fixture
def box(tmp_path):
    tools = tmp_path / "tools"
    tools.mkdir()
    log = tmp_path / "calls.log"
    tool(tools, "file", 'case "$4" in *.png) echo image/png;; *.pdf) echo application/pdf;; *) echo text/plain;; esac\n')
    tool(tools, "timeout", f'echo "timeout $1" >> {log}\nshift\nexec "$@"\n')
    tool(tools, "nice", f'echo "nice $1 $2" >> {log}\nshift 2\nexec "$@"\n')
    env = {"PATH": str(tools), "HOME": str(tmp_path), "TMPDIR": str(tmp_path), "LANG": "C.UTF-8"}
    return tmp_path, tools, env, log


def ocr(env, path):
    return subprocess.run([sys.executable, str(OCR), str(path)], env=env, capture_output=True, text=True, timeout=20)


def test_an_image_is_read_by_tesseract_under_a_time_limit_and_low_priority(box):
    home, tools, env, log = box
    tool(tools, "tesseract", f'echo "tesseract $*" >> {log}\necho "Hello from a picture"\n')
    shot = home / "shot one.png"
    shot.write_bytes(b"png")
    r = ocr(env, shot)
    assert r.returncode == 0, r.stderr
    assert r.stdout == "Hello from a picture\n"
    calls = log.read_text()
    assert "timeout 30" in calls and "nice -n 10" in calls
    assert f"tesseract {shot} -" in calls


def test_a_pdf_with_text_is_not_drawn(box):
    home, tools, env, log = box
    tool(tools, "pdftotext", f'echo "pdftotext $*" >> {log}\necho "Page text"\n')
    tool(tools, "pdftoppm", f'echo pdftoppm >> {log}\n')
    tool(tools, "tesseract", f'echo tesseract >> {log}\n')
    doc = home / "doc.pdf"
    doc.write_bytes(b"%PDF")
    r = ocr(env, doc)
    assert r.returncode == 0
    assert r.stdout == "Page text\n"
    calls = log.read_text()
    assert f"pdftotext -layout -l 20 {doc} -" in calls
    assert "pdftoppm" not in calls and "tesseract" not in calls


def test_a_scanned_pdf_is_drawn_and_read_and_its_pages_go(box):
    home, tools, env, log = box
    tool(tools, "pdftotext", "exit 0\n")
    tool(tools, "pdftoppm", f'echo "pdftoppm $*" >> {log}\nfor n in 1 2; do : > "$7-$n.png"; done\necho "$7" > {home}/prefix\n')
    tool(tools, "tesseract", 'case "$1" in *-1.png) echo "first page";; *) echo "second page";; esac\n')
    doc = home / "scan.pdf"
    doc.write_bytes(b"%PDF")
    r = ocr(env, doc)
    assert r.returncode == 0, r.stderr
    assert r.stdout == "first page\nsecond page\n"
    assert "pdftoppm -r 300 -png -l 5" in log.read_text()
    pages = Path((home / "prefix").read_text().strip()).parent
    assert not pages.exists()


def test_no_text_is_exit_4(box):
    home, tools, env, _ = box
    tool(tools, "tesseract", "echo '   '\n")
    shot = home / "blank.png"
    shot.write_bytes(b"png")
    r = ocr(env, shot)
    assert r.returncode == 4 and r.stdout == ""


def test_a_missing_reader_is_exit_3(box):
    home, _, env, _ = box
    shot = home / "a.png"
    shot.write_bytes(b"png")
    assert ocr(env, shot).returncode == 3
    doc = home / "a.pdf"
    doc.write_bytes(b"%PDF")
    assert ocr(env, doc).returncode == 3


def test_other_files_are_exit_5(box):
    home, tools, env, _ = box
    tool(tools, "tesseract", "echo text\n")
    note = home / "note.txt"
    note.write_text("hi")
    assert ocr(env, note).returncode == 5
    assert ocr(env, home / "gone.png").returncode == 5


def test_usage_is_exit_2(box):
    _, _, env, _ = box
    r = subprocess.run([sys.executable, str(OCR)], env=env, capture_output=True, text=True, timeout=20)
    assert r.returncode == 2


def load_ocr():
    from importlib.machinery import SourceFileLoader
    from importlib.util import module_from_spec, spec_from_loader
    loader = SourceFileLoader("kuwai_ocr", str(OCR))
    mod = module_from_spec(spec_from_loader("kuwai_ocr", loader))
    loader.exec_module(mod)
    return mod


def test_the_plan_inverts_dark_pictures_and_enlarges_small_ones():
    plan = load_ocr().plan
    assert plan(1920, 1080, 200) == (False, 1)
    assert plan(1920, 1080, 40) == (True, 1)
    assert plan(300, 300, 200) == (False, 2)
    assert plan(1600, 200, 200) == (False, 2)
    assert plan(900, 40, 30) == (True, 3)
    assert plan(3000, 60, 200) == (False, 1)
    assert plan(1800, 60, 200) == (False, 2)
    assert plan(0, 0, 10) == (True, 1)


def spy_tesseract(tools, log, home):
    tool(tools, "tesseract", f'echo "tesseract $* $OMP_THREAD_LIMIT $OPENBLAS_NUM_THREADS" >> {log}\n{shutil.which("cp")} "$1" {home}/seen.png\necho "Read"\n')


def test_a_dark_strip_is_inverted_enlarged_and_bordered_and_the_copy_goes(box):
    from PIL import Image, ImageStat
    home, tools, env, log = box
    spy_tesseract(tools, log, home)
    shot = home / "dark.png"
    Image.new("RGB", (300, 50), (18, 18, 24)).save(shot)
    r = ocr(env, shot)
    assert r.returncode == 0, r.stderr
    call = log.read_text().split()
    assert call[call.index("tesseract") + 1] != str(shot)
    assert call[-2:] == ["2", "1"]
    with Image.open(home / "seen.png") as seen:
        assert seen.size == (300 * 3 + 32, 50 * 3 + 32)
        assert seen.mode == "L"
        assert ImageStat.Stat(seen).mean[0] > 200
    assert not list(home.glob("kuwai-ocr-*"))


def test_a_large_light_picture_is_read_as_it_is(box):
    from PIL import Image
    home, tools, env, log = box
    spy_tesseract(tools, log, home)
    shot = home / "light.png"
    Image.new("RGB", (800, 600), (250, 250, 250)).save(shot)
    assert ocr(env, shot).returncode == 0
    assert f"tesseract {shot} - 2 1" in log.read_text()


def test_a_small_light_picture_is_enlarged_two_times(box):
    from PIL import Image
    home, tools, env, log = box
    spy_tesseract(tools, log, home)
    shot = home / "small.png"
    Image.new("RGB", (350, 300), (250, 250, 250)).save(shot)
    assert ocr(env, shot).returncode == 0
    with Image.open(home / "seen.png") as seen:
        assert seen.size == (700 + 32, 600 + 32)


def test_without_pillow_or_magick_the_original_is_read(box):
    home, tools, env, log = box
    blocker = home / "nopil" / "PIL"
    blocker.mkdir(parents=True)
    (blocker / "__init__.py").write_text("raise ImportError('blocked')\n")
    tool(tools, "tesseract", f'echo "tesseract $*" >> {log}\necho "Plain"\n')
    shot = home / "any.png"
    shot.write_bytes(b"png")
    r = ocr({**env, "PYTHONPATH": str(home / "nopil")}, shot)
    assert r.returncode == 0 and r.stdout == "Plain\n"
    assert f"tesseract {shot} -" in log.read_text()
    assert not list(home.glob("kuwai-ocr-*"))


def test_without_pillow_magick_draws_the_clearer_copy(box):
    home, tools, env, log = box
    blocker = home / "nopil" / "PIL"
    blocker.mkdir(parents=True)
    (blocker / "__init__.py").write_text("raise ImportError('blocked')\n")
    tool(tools, "magick", f'''echo "magick $*" >> {log}
if [ "$1" = identify ]; then echo "300 50 0.1"; exit 0; fi
for a; do last=$a; done
echo img > "${{last#png:}}"
''')
    tool(tools, "tesseract", f'echo "tesseract $*" >> {log}\necho "Magicked"\n')
    shot = home / "dark.png"
    shot.write_bytes(b"png")
    r = ocr({**env, "PYTHONPATH": str(home / "nopil")}, shot)
    assert r.returncode == 0 and r.stdout == "Magicked\n"
    calls = log.read_text()
    assert f"magick identify -format %w %h %[fx:mean] {shot}[0]" in calls
    assert "-colorspace Gray -negate -filter Lanczos -resize 300% -bordercolor white -border 16" in calls
    assert f"tesseract {shot} -" not in calls
    assert not list(home.glob("kuwai-ocr-*"))


def test_an_empty_first_read_is_tried_once_more_as_a_block(box):
    home, tools, env, log = box
    tool(tools, "tesseract", f'echo "tesseract $*" >> {log}\ncase "$*" in *"--psm 6"*) echo "Found it";; *) echo " ";; esac\n')
    shot = home / "odd.png"
    shot.write_bytes(b"png")
    r = ocr(env, shot)
    assert r.returncode == 0 and r.stdout == "Found it\n"
    assert log.read_text().count("tesseract ") == 2


def test_a_picture_with_no_text_after_both_reads_is_exit_4(box):
    home, tools, env, log = box
    tool(tools, "tesseract", f'echo "tesseract $*" >> {log}\n')
    shot = home / "empty.png"
    shot.write_bytes(b"png")
    assert ocr(env, shot).returncode == 4
    assert "--psm 6" in log.read_text()
