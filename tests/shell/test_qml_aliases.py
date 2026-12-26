"""An alias into another folder's component passes everything here and is refused by `kuwai promote`."""
import subprocess
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[2]
LINT = Path("/usr/lib/qt6/bin/qmllint")


@pytest.mark.skipif(not LINT.exists(), reason="qmllint isn't installed")
def test_aliases_resolve_the_way_promote_checks_them():
    files = [str(p) for p in sorted((ROOT / "shell").rglob("*.qml")) if "property alias" in p.read_text(encoding="utf-8")]
    assert files
    out = subprocess.run([str(LINT), "--bare", "-I", "/usr/lib/qt6/qml", *files], capture_output=True, text=True, timeout=110, check=False)
    assert [line for line in (out.stdout + out.stderr).splitlines() if "[unresolved-alias]" in line] == []
