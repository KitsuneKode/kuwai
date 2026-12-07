"""kuwai-ocr: the text in an image or a PDF, read by tools it is handed (all fakes here)."""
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
