"""Unit tests for bin/kuwai-bench snapshot and A/B diff calculations."""
import json
import os
import subprocess
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
BIN = ROOT / "bin/kuwai-bench"


def test_bench_snapshot_and_diff_compute_watts_psi_and_vmstat_rates(tmp_path):
    env = dict(os.environ, XDG_STATE_HOME=str(tmp_path / "state"))
    snap = subprocess.run([str(BIN), "snapshot", "base", "--json"], env=env, capture_output=True, text=True, check=True)
    payload = json.loads(snap.stdout)
    assert Path(payload["path"]).is_file()
    assert "vmstat" in payload["snapshot"] and "psi" in payload["snapshot"]

    a = tmp_path / "a.json"
    b = tmp_path / "b.json"
    a.write_text(json.dumps({
        "label": "before",
        "ts": 1000.0,
        "rapl": {"intel-rapl:0": {"name": "package-0", "energy_uj": 10_000_000}},
        "psi": {"memory": {"some": {"total": 100_000}, "full": {"total": 50_000}}},
        "vmstat": {"pswpin": 100, "compact_stall": 20},
    }))
    b.write_text(json.dumps({
        "label": "after",
        "ts": 1060.0,
        "rapl": {"intel-rapl:0": {"name": "package-0", "energy_uj": 1_210_000_000}},
        "psi": {"memory": {"some": {"total": 250_000}, "full": {"total": 80_000}}},
        "vmstat": {"pswpin": 400, "compact_stall": 50},
    }))
    diff = subprocess.run([str(BIN), "diff", str(a), str(b), "--json"], env=env, capture_output=True, text=True, check=True)
    res = json.loads(diff.stdout)
    assert res["elapsed_s"] == 60.0
    assert res["avg_watts"]["package-0"] == 20.0
    assert res["psi_stall_ms"]["memory"] == {"some": 150.0, "full": 30.0}
    assert res["vmstat"]["pswpin"] == {"delta": 300, "per_min": 300.0}
