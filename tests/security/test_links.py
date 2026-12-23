"""A link from outside the shell opens only once it is known to be the web.

xdg-open hands a file:// path or an app's own scheme (vscode://, t3code://)
to whatever claims it. A panel that opens a link it read from a helper, a
feed or a reply goes through services/links.mjs (`Links.safeLink`) first.
This finds the shape that skipped it before: a link taken from data
(`modelData.link`, `….url`) passed straight to xdg-open or
Qt.openUrlExternally, or Apps.open (which hands it to xdg-open).
"""
import re
import subprocess
from pathlib import Path

REPO = Path(__file__).resolve().parents[2]
OPENS = re.compile(r"""(?:execDetached\(\[\s*"xdg-open",\s*|openUrlExternally\(|Apps\.open\()\s*([\w.]+(?:\.(?:link|url|href))\b)""")


def unchecked(path):
    for i, line in enumerate(path.read_text().split("\n"), 1):
        for m in OPENS.finditer(line):
            if "safeLink(" not in line and "webLink(" not in line:
                yield f"{path.relative_to(REPO)}:{i}: {m.group(1)}"


def test_links_from_data_are_checked_before_they_open():
    found = [hit for f in sorted((REPO / "shell").rglob("*.qml")) for hit in unchecked(f)]
    assert not found, "a link from data opened without Links.safeLink:\n" + "\n".join(found)


HELPERS_OPEN = re.compile(r"""["' ]xdg-open["' ]\s*,?\s*["$\w]""")


def bare_opens(name, text):
    """Each xdg-open a helper runs itself: whatever it starts then lives, and dies, with the helper's caller."""
    for m in HELPERS_OPEN.finditer(text):
        before = text[max(0, m.start() - 260):m.start()]
        if "kuwai-launch" not in before.rsplit("\n", 1)[-1] and "systemd-run" not in before:
            yield f"{name}:{text.count(chr(10), 0, m.start()) + 1}"


def test_helpers_open_things_outside_the_shell():
    found = []
    for f in sorted((REPO / "bin").iterdir()):
        if f.is_file() and not f.is_symlink() and f.name != "kuwai-shots-index":
            found += bare_opens(f.name, f.read_text(errors="replace"))
    assert not found, "opened inside the caller's own unit, so a shell restart closes it: " + ", ".join(found)


def clip_open(tmp_path, text):
    tools = tmp_path / "tools"
    tools.mkdir(exist_ok=True)
    opened = tmp_path / "opened"
    opened.unlink(missing_ok=True)
    (tmp_path / "text").write_text(text)
    for name, body in {"cliphist": f'[ "$1" = decode ] && cat "{tmp_path}/text"',
                       "xdg-open": f'printf "%s" "$1" > "{opened}"', "gdbus": "exit 1"}.items():
        (tools / name).write_text("#!/bin/sh\n" + body + "\n")
        (tools / name).chmod(0o755)
    subprocess.run([REPO / "bin/kuwai-clip", "open", "7"], capture_output=True, text=True, timeout=20,
                   env={"PATH": f"{tools}:/usr/bin:/bin", "HOME": str(tmp_path), "KUWAI_NO_SCOPE": "1",
                        "XDG_CACHE_HOME": str(tmp_path / "cache"), "XDG_RUNTIME_DIR": str(tmp_path)})
    return opened.read_text() if opened.exists() else ""


def test_a_copied_path_opens_but_never_starts_a_program(tmp_path):
    folder = tmp_path / "Downloads"
    folder.mkdir()
    note, entry, script = folder / "note.pdf", folder / "Invoice.desktop", folder / "setup.sh"
    for f in (note, entry, script):
        f.write_text("x")
    script.chmod(0o755)
    (folder / "bill.pdf").symlink_to(entry)
    assert clip_open(tmp_path, "https://example.com/a") == "https://example.com/a"
    assert clip_open(tmp_path, str(note)) == str(note)
    assert clip_open(tmp_path, str(folder)) == str(folder)
    for program in (entry, script, folder / "bill.pdf"):
        assert clip_open(tmp_path, str(program)) == str(folder)
    assert clip_open(tmp_path, "ftp://example.com/a").endswith(".txt")
