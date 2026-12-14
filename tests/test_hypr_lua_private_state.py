import os
import shutil
import subprocess
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[1]
TESTS = sorted((ROOT / "tests/hypr").glob("test_*.lua"))
SENTINEL = "sharing=0\nwsbase.DP-3=10\nworkspace_model=global\n"


@pytest.mark.skipif(not shutil.which("lua"), reason="needs lua")
@pytest.mark.parametrize("test", TESTS, ids=lambda p: p.name)
def test_a_hypr_lua_test_never_writes_the_owners_state(test, tmp_path):
    home = tmp_path / "home"
    xdg = {k: home / sub for k, sub in (("XDG_STATE_HOME", ".local/state"), ("XDG_CONFIG_HOME", ".config"), ("XDG_CACHE_HOME", ".cache"))}
    for d in xdg.values():
        (d / "kuwai").mkdir(parents=True)
    state = xdg["XDG_STATE_HOME"] / "kuwai/state"
    state.write_text(SENTINEL)
    env = {"PATH": os.environ.get("PATH", "/usr/bin:/bin"), "HOME": str(home), "LANG": "C.UTF-8", "TMPDIR": str(tmp_path)}
    env.update({k: str(v) for k, v in xdg.items()})
    r = subprocess.run(["lua", str(test.relative_to(ROOT))], cwd=ROOT, env=env, capture_output=True, text=True, timeout=60)
    assert r.returncode == 0, r.stdout + r.stderr
    assert state.read_text() == SENTINEL, f"{test.name} rewrote $XDG_STATE_HOME/kuwai/state"
