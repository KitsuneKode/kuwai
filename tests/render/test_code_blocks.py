"""bin/kuwai-render --code: Notes' fenced blocks, highlighted from escaped text only, Mermaid drawn only with mmdc."""
import html
import json
import re
import subprocess
import sys
from pathlib import Path

import pytest

pytest.importorskip("pygments")

BIN = Path(__file__).resolve().parents[2] / "bin" / "kuwai-render"
SAFE = re.compile(r'<span style="color:#[0-9a-f]{6}">|</span>|<br>')
PNG = bytes.fromhex("89504e470d0a1a0a0000000d4948445200000001000000010806000000"
                    "1f15c4890000000d49444154789c6360000002000154a24f5d0000000049454e44ae426082")


def run(requests, tmp_path, path_dirs=()):
    env = {"PATH": ":".join([*map(str, path_dirs), "/usr/bin", "/bin"]), "HOME": str(tmp_path),
           "XDG_CACHE_HOME": str(tmp_path / "cache"), "LANG": "C.UTF-8"}
    feed = "".join((r if isinstance(r, str) else json.dumps(r)) + "\n" for r in requests)
    r = subprocess.run([sys.executable, "-I", str(BIN), "--code"], input=feed, capture_output=True, text=True,
                       timeout=60, env=env)
    assert r.returncode == 0, r.stderr
    return [json.loads(line) for line in r.stdout.splitlines()]


def shown(markup):
    return html.unescape(SAFE.sub(lambda m: "\n" if m.group(0) == "<br>" else "", markup))


def test_code_is_coloured_spans_over_the_same_escaped_characters(tmp_path):
    text = 'def f(x):\n\treturn "<b>" & 1  # é 😀 </span><script>\n'
    out = run([{"id": "a", "lang": "python", "text": text}], tmp_path)
    assert out[0]["id"] == "a" and out[0]["name"] == "Python"
    markup = out[0]["html"]
    assert "<span style=\"color:#" in markup
    assert not re.search(r"[<>]", SAFE.sub("", markup)), markup
    assert shown(markup) == text


def test_every_language_and_none_keep_the_text(tmp_path):
    cases = [("sh", 'echo "$HOME" | grep -v x > /dev/null'), ("", "import os\nprint(os.getcwd())\n"),
             ("nonsense-lang", "a <b> & c"), ("", "just words"), ("json", '{"a": [1, 2]}'), ("qml", "Item { id: x }"),
             ("python", "a\r\nb\r\n")]
    out = run([{"id": str(i), "lang": lang, "text": text} for i, (lang, text) in enumerate(cases)], tmp_path)
    assert [o["id"] for o in out] == [str(i) for i in range(len(cases))]
    for o, (lang, text) in zip(out, cases):
        assert shown(o["html"]) == text.replace("\r", ""), (lang, o)
        assert not re.search(r"[<>]", SAFE.sub("", o["html"]))
    assert out[0]["name"] == "Bash"
    assert out[1]["name"] == "Python"
    assert out[2]["name"] == "" and out[2]["html"] == "a &lt;b&gt; &amp; c"
    assert out[3]["name"] == ""


def test_bad_lines_are_skipped_and_huge_blocks_stay_plain(tmp_path):
    big = "x = 1\n" * 20000
    out = run(["not json", "[1]", {"id": "big", "lang": "python", "text": big}], tmp_path)
    assert len(out) == 1
    assert out[0]["name"] == "" and "<span" not in out[0]["html"]
    assert shown(out[0]["html"]) == big


def test_mermaid_without_mmdc_is_highlighted_source_and_no_image(tmp_path):
    src = "graph TD\n  A[Start] --> B{Ok?}\n  B -->|yes| C"
    out = run([{"id": "m", "lang": "mermaid", "text": src}, {"id": "g", "lang": "", "text": src}], tmp_path)
    assert [o["id"] for o in out] == ["m", "g"]
    for o in out:
        assert o["name"] == "Mermaid"
        assert "image" not in o
        assert shown(o["html"]) == src
        assert "<span" in o["html"]
    assert not (tmp_path / "cache").exists()


def test_mermaid_with_mmdc_draws_the_diagram_after_the_highlights(tmp_path):
    fake = tmp_path / "fakebin"
    fake.mkdir()
    log = tmp_path / "mmdc.log"
    (fake / "mmdc").write_text(
        "#!/usr/bin/env python3\nimport sys\nargs = sys.argv[1:]\n"
        f"open({str(log)!r}, 'a').write(' '.join(args) + '\\n')\n"
        "out = args[args.index('-o') + 1]\n"
        f"open(out, 'wb').write({PNG!r})\n")
    (fake / "mmdc").chmod(0o755)
    src = "flowchart LR\n  a --> b"
    out = run([{"id": "m", "lang": "mermaid", "text": src}, {"id": "p", "lang": "python", "text": "x = 1"}], tmp_path, [fake])
    assert [o["id"] for o in out] == ["m", "p", "m"]
    assert out[0]["name"] == "Mermaid" and shown(out[0]["html"]) == src
    image = Path(out[2]["image"])
    assert image.is_file() and image.read_bytes().startswith(b"\x89PNG")
    assert image.parent == tmp_path / "cache" / "kuwai" / "clip" / "render"
    assert "-i" in log.read_text()
    again = run([{"id": "m2", "lang": "mermaid", "text": src}], tmp_path, [fake])
    assert again[1] == {"id": "m2", "image": str(image)}
    assert len(log.read_text().splitlines()) == 1


def test_a_failing_mmdc_leaves_the_source(tmp_path):
    fake = tmp_path / "fakebin"
    fake.mkdir()
    (fake / "mmdc").write_text("#!/bin/sh\nexit 3\n")
    (fake / "mmdc").chmod(0o755)
    out = run([{"id": "m", "lang": "mermaid", "text": "graph TD\n  a --> b"}], tmp_path, [fake])
    assert len(out) == 1 and out[0]["name"] == "Mermaid"


def test_the_clipboard_preview_still_works(tmp_path):
    r = subprocess.run([sys.executable, "-I", str(BIN)], input="def f():\n    return 1\n", capture_output=True, text=True,
                       timeout=30, env={"PATH": "/usr/bin:/bin", "HOME": str(tmp_path), "XDG_CACHE_HOME": str(tmp_path / "c")})
    assert r.returncode == 0, r.stderr
    assert json.loads(r.stdout)["kind"] == "code"


def test_the_rehearsal_scenes_hold_what_the_helper_makes_today(tmp_path):
    scenes = json.loads((BIN.parents[1] / "tests" / "ui" / "scenes.json").read_text())["scenes"]
    takes = [call[1] for s in scenes for step in s.get("steps", []) for call in step.get("calls", []) if call[0] == "highlighter.take"]
    assert len(takes) >= 3
    out = run([{"id": str(i), "lang": lang, "text": text} for i, (lang, text, _) in enumerate(takes)], tmp_path)
    for o, (lang, text, shade) in zip(out, takes):
        assert {"name": o["name"], "html": o["html"]} == shade, (lang, text[:40])
