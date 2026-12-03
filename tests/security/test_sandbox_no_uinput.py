"""Sandbox input helpers must never use ydotool, dotool, or /dev/uinput."""
import re
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
BANNED = re.compile(r"\b(?:ydotool|dotool|uinput)\b", re.I)
TARGETS = (
    "bin/kuwai-sandbox-session",
    "lib/kuwai_sandbox_session.py",
    "lib/kuwai_vinput.py",
    "lib/kuwai_wl_host.py",
    "lib/kuwai_probe_surface.py",
    "lib/kuwai_sandbox_scenarios.py",
)


def test_sandbox_never_references_uinput_or_host_input_tools():
    hits = []
    for rel in TARGETS:
        path = ROOT / rel
        assert path.is_file(), f"missing sandbox file: {rel}"
        for lineno, line in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
            if BANNED.search(line):
                hits.append(f"{rel}:{lineno}: {line.strip()}")
    assert not hits, "uinput/ydotool/dotool reach the host session and are banned:\n" + "\n".join(hits)
