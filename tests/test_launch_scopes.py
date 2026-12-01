import re
import shutil
import subprocess
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[1]
EXEC_ONLY = ("OOMScoreAdjust", "Nice", "WorkingDirectory", "Environment", "StandardOutput", "StandardError")


def test_no_scope_launch_passes_an_exec_property():
    bad = []
    for path in sorted((ROOT / "bin").iterdir()):
        if not path.is_file():
            continue
        text = path.read_text(errors="ignore").replace("\\\n", " ")
        for call in re.findall(r"systemd-run[^\n]*", text):
            if "--scope" in call and any(f"{p}=" in call for p in EXEC_ONLY):
                bad.append(f"{path.name}: {call.strip()}")
    assert not bad, "scopes have no exec context; systemd rejects these and nothing launches:\n" + "\n".join(bad)


@pytest.mark.skipif(not shutil.which("luac"), reason="needs luac")
def test_no_lua_global_is_shadowed_by_a_later_local():
    bad = []
    for path in sorted(p for d in ("hypr", "greeter") for p in (ROOT / d).rglob("*.lua")):
        listing = subprocess.run(["luac", "-p", "-l", "-l", str(path)], capture_output=True, text=True).stdout
        text = path.read_text()
        for name in sorted(set(re.findall(r'_ENV "([A-Za-z_]\w*)"', listing))):
            if re.search(rf"^\s*local\s+(function\s+)?{name}\b", text, re.M):
                bad.append(f"{path.relative_to(ROOT)}: {name}")
    assert not bad, "read as a nil global before its local is declared:\n" + "\n".join(bad)
