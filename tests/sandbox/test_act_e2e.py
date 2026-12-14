"""kuwai act on a real headless Hyprland + Quickshell: the act-nav scenario (owner's example pass^5, refusals,
injection, undo, panels, lock gate). Needs a user manager, so it runs only with KUWAI_SBX_E2E=1 (see docs/AGENT-OS.md)."""
import os
import sys
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "lib"))

pytestmark = pytest.mark.skipif(os.environ.get("KUWAI_SBX_E2E") != "1", reason="real sandbox: KUWAI_SBX_E2E=1")


def test_act_nav_scenario(tmp_path):
    import kuwai_sandbox_scenarios as scenarios
    res = scenarios.run("act-nav", worktree=str(ROOT), out_dir=str(tmp_path / "act-nav"))
    assert res.get("ok"), res.get("error")
    report = next(s for s in res["steps"] if s["step"] == "report")
    assert report["pass_5"] is True
    assert report["latency_ms"]["owner_example_apply"]["p95"] < 2000
