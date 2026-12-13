"""Unit tests for bin/kuwai-bench snapshot, A/B diff, RAPL wrap, thermal throttles, and sleep drain."""
import json
import os
import subprocess
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
BIN = ROOT / "bin/kuwai-bench"
KUWAI = ROOT / "bin/kuwai"


def fake_hw(tmp_path, nv_status="suspended", nv_state="D3cold"):
    sysfs = tmp_path / "sys"
    proc = tmp_path / "proc"
    (proc / "pressure").mkdir(parents=True)
    for r in ("cpu", "memory", "io"):
        (proc / "pressure" / r).write_text("some avg10=0.00 avg60=0.00 avg300=0.00 total=1000\nfull avg10=0.00 avg60=0.00 avg300=0.00 total=500\n")
    (proc / "vmstat").write_text("pswpin 100\npswpout 50\ncompact_stall 20\n")
    (proc / "uptime").write_text("1234.56 4000.00\n")
    (proc / "swaps").write_text("Filename Type Size Used Priority\n")
    (proc / "sys/vm").mkdir(parents=True)
    (proc / "sys/vm/swappiness").write_text("60\n")
    (proc / "sys/net/ipv4").mkdir(parents=True)
    (proc / "sys/net/ipv4/tcp_congestion_control").write_text("bbr\n")
    (proc / "sys/net/core").mkdir(parents=True)
    (proc / "sys/net/core/default_qdisc").write_text("fq\n")
    (sysfs / "class/powercap/intel-rapl:0").mkdir(parents=True)
    (sysfs / "class/powercap/intel-rapl:0/name").write_text("package-0\n")
    (sysfs / "class/powercap/intel-rapl:0/energy_uj").write_text("95000000\n")
    (sysfs / "class/powercap/intel-rapl:0/max_energy_range_uj").write_text("100000000\n")
    tt = sysfs / "devices/system/cpu/cpu0/thermal_throttle"
    tt.mkdir(parents=True)
    (tt / "package_throttle_count").write_text("10\n")
    (tt / "core_throttle_count").write_text("4\n")
    hw = sysfs / "class/hwmon/hwmon0"
    hw.mkdir(parents=True)
    (hw / "name").write_text("coretemp\n")
    (hw / "temp1_input").write_text("62000\n")
    nv = sysfs / "bus/pci/devices/0000:01:00.0"
    (nv / "power").mkdir(parents=True)
    (nv / "power/runtime_status").write_text(nv_status + "\n")
    (nv / "power/control").write_text("auto\n")
    (nv / "power_state").write_text(nv_state + "\n")
    pdir = proc / "driver/nvidia/gpus/0000:01:00.0"
    pdir.mkdir(parents=True)
    (pdir / "power").write_text("Runtime D3 status: Enabled (fine-grained)\nVideo Memory: Off\n")
    return sysfs, proc


def test_bench_snapshot_diff_rapl_wrap_and_suspended_gpu_safety(tmp_path):
    sysfs, proc = fake_hw(tmp_path)
    fake_bin = tmp_path / "bin"
    fake_bin.mkdir()
    smi_flag = tmp_path / "smi-called"
    (fake_bin / "nvidia-smi").write_text(f"#!/bin/sh\ntouch '{smi_flag}'\necho 'P0, 10, 50, 100'\n")
    (fake_bin / "nvidia-smi").chmod(0o755)
    env = {
        "PATH": f"{fake_bin}:{os.environ['PATH']}",
        "HOME": str(tmp_path),
        "XDG_STATE_HOME": str(tmp_path / "state"),
        "KUWAI_BENCH_SYS": str(sysfs),
        "KUWAI_BENCH_PROC": str(proc),
    }
    snap = subprocess.run([str(BIN), "snapshot", "base", "--json"], env=env, capture_output=True, text=True, check=True)
    payload = json.loads(snap.stdout)
    assert Path(payload["path"]).is_file()
    assert not smi_flag.exists()
    assert payload["snapshot"]["rapl"]["intel-rapl:0"]["max_energy_range_uj"] == 100_000_000
    assert payload["snapshot"]["thermals"]["throttles"] == {"package": 10, "core": 4}

    a = tmp_path / "a.json"
    b = tmp_path / "b.json"
    a.write_text(json.dumps({
        "label": "before",
        "ts": 1000.0,
        "rapl": {"intel-rapl:0": {"name": "package-0", "energy_uj": 95_000_000, "max_energy_range_uj": 100_000_000}},
        "psi": {"memory": {"some": {"total": 100_000}, "full": {"total": 50_000}}},
        "vmstat": {"pswpin": 100, "compact_stall": 20},
        "thermals": {"throttles": {"package": 10, "core": 4}},
    }))
    b.write_text(json.dumps({
        "label": "after",
        "ts": 1010.0,
        "rapl": {"intel-rapl:0": {"name": "package-0", "energy_uj": 15_000_000, "max_energy_range_uj": 100_000_000}},
        "psi": {"memory": {"some": {"total": 250_000}, "full": {"total": 80_000}}},
        "vmstat": {"pswpin": 400, "compact_stall": 50},
        "thermals": {"throttles": {"package": 13, "core": 6}},
    }))
    diff = subprocess.run([str(BIN), "diff", str(a), str(b), "--json"], env=env, capture_output=True, text=True, check=True)
    res = json.loads(diff.stdout)
    assert res["elapsed_s"] == 10.0
    assert res["avg_watts"]["package-0"] == 2.0
    assert res["psi_stall_ms"]["memory"] == {"some": 150.0, "full": 30.0}
    assert res["vmstat"]["pswpin"] == {"delta": 300, "per_min": 1800.0}
    assert res["throttle_delta"] == {"package": 3, "core": 2}


def test_sleep_report_summarizes_battery_drain_ac_sleeps_and_s0ix(tmp_path):
    hist = tmp_path / "sleep-history.tsv"
    hist.write_text(
        "when\tmode\tseconds\ton_ac\tbattery_pct\tbattery_wh\tpct_per_hour\twatts\ts0ix_pct\n"
        "1796544827\tdeep\t437\t1\t-\t-\t-\t-\t-\n"
        "1796600000\tdeep\t28800\t0\t5.00\t2.880\t0.63\t0.36\t-\n"
        "1796700000\tdeep\t14400\t0\t3.00\t1.720\t0.75\t0.43\t-\n"
        "1796800000\ts2idle\t3600\t0\t3.20\t1.800\t3.20\t1.80\t65\n"
    )
    env = {"PATH": os.environ["PATH"], "HOME": str(tmp_path)}
    out = subprocess.run([str(KUWAI), "sleep", "stats", "--file", str(hist), "--json"], env=env, capture_output=True, text=True, check=True)
    rep = json.loads(out.stdout)
    assert rep["total"] == 4 and rep["acSleeps"] == 1 and rep["batterySleeps"] == 3 and rep["measuredBatterySleeps"] == 3
    assert rep["modes"]["deep"]["wattsMedian"] == 0.4
    assert rep["modes"]["deep"]["wattsMax"] == 0.43
    assert rep["modes"]["s2idle"]["s0ixMean"] == 65.0
    assert any("S0ix" in n for n in rep["notes"])
    assert any("s2idle median drain" in n for n in rep["notes"])

    ac_only = tmp_path / "ac-only.tsv"
    ac_only.write_text(
        "when\tmode\tseconds\ton_ac\tbattery_pct\tbattery_wh\tpct_per_hour\twatts\ts0ix_pct\n"
        "1796544827\tdeep\t437\t1\t-\t-\t-\t-\t-\n"
    )
    out2 = subprocess.run([str(BIN), "sleep", "--file", str(ac_only), "--json"], env=env, capture_output=True, text=True, check=True)
    rep2 = json.loads(out2.stdout)
    assert rep2["measuredBatterySleeps"] == 0
    assert any("no battery sleeps >= 5 min" in n for n in rep2["notes"])
