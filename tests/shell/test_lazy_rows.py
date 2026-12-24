import json
import shutil
import subprocess
import tempfile
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[2]
NEEDS = ("qs", "bwrap", "dbus-run-session")


@pytest.mark.skipif(any(shutil.which(b) is None for b in NEEDS), reason="needs qs, bwrap and dbus-run-session")
@pytest.mark.parametrize("scale", ["1", "2"])
def test_rows_not_made_yet_answer_tab_scroll_search_and_a_jump(scale):
    with tempfile.TemporaryDirectory(prefix="kuwai-lazy-") as out:
        run = subprocess.run([str(ROOT / "bin/kuwai-ui-test"), "--case", "lazy-rows", "--text-scale", scale, "--output", out],
                             capture_output=True, text=True, timeout=480)
        if run.returncode == 2:
            pytest.skip("sandbox unqualified: " + run.stdout.strip())
        verdict = json.loads(run.stdout.strip().splitlines()[-1])
        log = (Path(out) / "runtime.log").read_text() if (Path(out) / "runtime.log").exists() else ""
        assert verdict["status"] == "PASS", log[-2000:]
