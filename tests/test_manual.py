"""The manual shows only commands that exist, and links only to pages and headings that exist."""
import functools
import os
import re
import subprocess
import sys
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[1]
PAGES = sorted((ROOT / "docs/manual").glob("*.md"))
READER_PAGES = [p for p in PAGES if p.name != "security.md"]
FENCE = re.compile(r"^```.*?^```", re.S | re.M)
KUWAI = re.compile(r"(?<![\w./-])(?<!--label )(?<!service )(?:bin/)?kuwai ([a-z][a-z0-9-]*)(?: ([a-z][a-z0-9_-]*)(?![A-Za-z=]))?")
HELPER = re.compile(r"(?:bin/)?(kuwai-[a-z0-9-]+)")
SHOWN = {"kuwai-setup": "it runs before there is a kuwai command",
         "kuwai-session": "the login session, for a machine without a login screen",
         "kuwai-verify": "named once, as what the package installs",
         "kuwai-update-root": "a path root owns, in the list of what runs as root",
         "kuwai-usage": "the label of a T3 Code token", "kuwai-preview": "a folder"}


def code_of(page):
    text = page.read_text()
    return FENCE.findall(text) + re.findall(r"`([^`\n]+)`", FENCE.sub("", text))

FREE = {"uncover": "a command of your own", "binds": "a word to look for", "set": "a setting", "get": "a setting", "release": "a version", "keyboard": "a layout", "settings": "a section"}


@functools.cache
def words():
    """Every word a dispatcher in bin/ or its helpers compares an argument with."""
    top, below = set(), {}
    for name in ("kuwai", "kuwai-ctl"):
        text = (ROOT / "bin" / name).read_text()
        main = text[text.index('\ncase "${1:-') if '\ncase "${1:-' in text else text.rindex("\ncase "):]
        for arm in re.finditer(r"^    ([a-z][A-Za-z0-9|-]*)\)(.*?)(?=^    [a-z*][A-Za-z0-9|*-]*\)|^esac)", main, re.S | re.M):
            for word in arm[1].split("|"):
                top.add(word)
                below[word] = below.get(word, "") + arm[2]
    return top, below


@functools.cache
def source(helper):
    found = ROOT / "bin" / helper
    if not found.is_file():
        return ""
    parts = [found.read_text(errors="ignore")]
    parts += [(ROOT / "lib" / f"{m}.py").read_text() for m in re.findall(r"(?:from|import) (kuwai_\w+)", parts[0]) if (ROOT / "lib" / f"{m}.py").is_file()]
    return "\n".join(parts)


def knows(command, argument):
    _, below = words()
    body = below[command]
    if command == "feature":
        body += (ROOT / "hypr/kuwai/features.lua").read_text()
    shell = "\n".join((ROOT / "bin" / n).read_text() for n in ("kuwai", "kuwai-ctl"))
    for name in re.findall(r"\b(cmd_\w+|notifs|collect|bar|appearance)\b", body):
        if made := re.search(rf"^{name}\(\) \{{.*?^\}}", shell, re.S | re.M):
            body += made[0]
    for name in re.findall(r"\$\{?([A-Z]+)\b", body):
        body += "".join(re.findall(rf"^{name}=.*$", shell, re.M))
    body += "".join(source(h) for h in re.findall(r"(kuwai-[a-z0-9-]+)", body))
    return re.search(rf"(?<!\w)(?<!kuwai-){re.escape(argument)}(?![\w-])", body) is not None


@pytest.mark.parametrize("page", PAGES, ids=lambda p: p.stem)
def test_every_command_in_the_manual_exists(page):
    top, _ = words()
    wrong = []
    for code in code_of(page):
        for command, argument in KUWAI.findall(code):
            if command not in top:
                wrong.append(f"kuwai {command}")
            elif argument and command not in FREE and not knows(command, argument):
                wrong.append(f"kuwai {command} {argument}")
    assert not wrong, f"{page.name} shows commands kuwai doesn't have: {', '.join(sorted(set(wrong)))}"


@pytest.mark.parametrize("page", READER_PAGES, ids=lambda p: p.stem)
def test_the_manual_names_no_helpers(page):
    text = page.read_text()
    helpers = {p.name for p in (ROOT / "bin").glob("kuwai-*")}
    named = {m[1] for m in HELPER.finditer(text) if m[1] in helpers and not re.match(r"\.(service|timer)", text[m.end():])}
    assert named <= SHOWN.keys(), f"{page.name} names {', '.join(sorted(named - SHOWN.keys()))}; show the kuwai command instead"


def anchors(page):
    seen = set()
    for heading in re.findall(r"^#{1,4} (.+)$", FENCE.sub("", page.read_text()), re.M):
        seen.add(re.sub(r"[^\w\- ]", "", re.sub(r"\[([^\]]+)\]\([^)]+\)", r"\1", heading).lower()).strip().replace(" ", "-"))
    return seen


@pytest.mark.parametrize("page", PAGES, ids=lambda p: p.stem)
def test_links_between_pages_lead_somewhere(page):
    lost = []
    for href in re.findall(r"\]\(([^)\s]+)\)", FENCE.sub("", page.read_text())):
        if re.match(r"[a-z]+:", href):
            continue
        path, _, anchor = href.partition("#")
        target = (page.parent / path).resolve() if path else page
        if not target.exists() or (anchor and target.suffix == ".md" and target.parent == page.parent and anchor not in anchors(target)):
            lost.append(href)
    assert not lost, f"{page.name} links to {', '.join(lost)}"


def test_every_page_is_in_the_index_and_the_site():
    index = (ROOT / "docs/manual/README.md").read_text()
    site = (ROOT / "site/src/lib/docs.ts").read_text()
    for page in PAGES:
        if page.name == "README.md":
            continue
        assert f"({page.name})" in index, f"docs/manual/README.md leaves out {page.name}"
        assert re.search(rf'^  "?{page.stem}"?: \{{ section:', site, re.M), f"site/src/lib/docs.ts has no section for {page.stem}"


def test_themes_and_settings_sections_match_the_code():
    offered = [t.parent.name for t in (ROOT / "themes").glob("*/theme.toml") if not re.search(r"^personal\s*=\s*true", t.read_text(), re.M)]
    looks = (ROOT / "docs/manual/looks.md").read_text()
    assert f"kuwai offers {len(offered)} " in looks
    assert all(f"| `{name}` |" in looks for name in offered)
