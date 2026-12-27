import json
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "lib"))
import kuwai_soak


def test_analyze_flat_soak_passes():
    base = 1_700_000_000.0
    samples = [
        {"ts": base + i * 300, "pss_anon_mb": 260.0 + (i % 2) * 1.5, "swap_mb": 0.0, "cpu_ticks": 100 + i * 30, "clk_tck": 100}
        for i in range(10)
    ]
    res = kuwai_soak.analyze_samples(samples, budget_mb=450.0, max_growth_mb=40.0, max_slope_mb_hr=4.0)
    assert res["ok"] is True
    assert res["peak_mb"] <= 262.0
    assert abs(res["slope_mb_hr"]) < 1.0


def test_analyze_leaky_soak_fails_slope_and_growth():
    base = 1_700_000_000.0
    samples = [
        {"ts": base + i * 300, "pss_anon_mb": 250.0 + i * 10.0, "swap_mb": 0.0, "cpu_ticks": 100 + i * 10, "clk_tck": 100}
        for i in range(6)
    ]
    res = kuwai_soak.analyze_samples(samples, budget_mb=450.0, max_growth_mb=40.0, max_slope_mb_hr=4.0)
    assert res["ok"] is False
    assert any("growth" in r for r in res["reasons"])
    assert any("slope" in r for r in res["reasons"])


def test_cli_reads_fake_proc_and_writes_jsonl(tmp_path):
    proc = tmp_path / "proc" / "4242"
    proc.mkdir(parents=True)
    (proc / "smaps_rollup").write_text("Rss: 300000 kB\nPss: 280000 kB\nPss_Anon: 256000 kB\nSwap: 0 kB\n")
    (proc / "stat").write_text("4242 (qs) S 1 1 1 0 -1 0 0 0 0 0 120 30 0 0 20 0 1 0 100 0 0\n")
    out = tmp_path / "soak.jsonl"
    r = subprocess.run(
        [sys.executable, str(ROOT / "bin/kuwai-soak"), "--pid", "4242", "--proc-root", str(tmp_path / "proc"), "--duration", "0.25", "--interval", "0.1", "--out", str(out)],
        capture_output=True, text=True, timeout=10,
    )
    assert r.returncode == 0, r.stderr
    summary = json.loads(r.stdout)
    assert summary["ok"] is True and summary["samples"] >= 2 and summary["peak_mb"] == 250.0
    lines = out.read_text().strip().splitlines()
    assert len(lines) == summary["samples"]


def test_crash_after_first_sample_fails(monkeypatch, capsys):
    def sample(*args, **kwargs):
        if taken:
            raise FileNotFoundError
        taken.append(True)
        return {"ts": 1, "pss_anon_mb": 100, "cpu_ticks": 1}

    taken = []
    monkeypatch.setattr(kuwai_soak, "read_proc_sample", sample)
    monkeypatch.setattr(kuwai_soak.time, "sleep", lambda _: None)
    assert kuwai_soak.main(["--pid", "42"]) == 1
    data = json.loads(capsys.readouterr().out)
    assert data["samples"] == 1 and data["exit_reason"] == "pid-exited"
    assert not data["ok"] and data["coverage_pct"] == data["pid_changes"] == 0


def test_shell_replacement_ends_soak(monkeypatch, capsys):
    pids = iter([41, 42])
    monkeypatch.setattr(kuwai_soak, "discover_shell_pid", lambda: next(pids))
    monkeypatch.setattr(kuwai_soak, "read_proc_sample", lambda *a, **kw: {"ts": 1, "pss_anon_mb": 100})
    monkeypatch.setattr(kuwai_soak.time, "sleep", lambda _: None)
    assert kuwai_soak.main([]) == 1
    data = json.loads(capsys.readouterr().out)
    assert data["pid_changes"] == 1 and data["exit_reason"] == "pid-changed"


def test_minimum_samples_and_time_coverage():
    samples = [{"ts": i, "pss_anon_mb": 100, "cpu_ticks": 10} for i in range(3)]
    assert not kuwai_soak.analyze_samples(samples[:1])["ok"]
    assert kuwai_soak.analyze_samples(samples, target_s=4)["exit_reason"] == "insufficient-coverage"
    assert kuwai_soak.analyze_samples(samples, target_s=4, min_coverage=0.5)["ok"]


def test_pid_reuse_and_unreadable_sample_fail(monkeypatch, capsys):
    def sample(*args, **kwargs):
        tick = next(ticks)
        if tick is None:
            raise PermissionError
        return {"ts": 1, "pss_anon_mb": 100, "start_ticks": tick}

    monkeypatch.setattr(kuwai_soak, "read_proc_sample", sample)
    monkeypatch.setattr(kuwai_soak.time, "sleep", lambda _: None)
    for tick, reason in ((2, "pid-changed"), (None, "unreadable")):
        ticks = iter([1, tick])
        assert kuwai_soak.main(["--pid", "23"]) == 1
        assert json.loads(capsys.readouterr().out)["exit_reason"] == reason


def test_clock_step_cannot_hide_growth_or_distort_cpu(monkeypatch, capsys):
    elapsed = 0
    readings = iter([0, 1, 2])

    def sample(*args, **kwargs):
        nonlocal elapsed
        i = next(readings)
        elapsed = 300 * i
        return {"ts": 1700000000 + 300 * i - (3600 if i else 0),
                "pss_anon_mb": 100 + i, "cpu_ticks": 3000 * i, "clk_tck": 100}

    monkeypatch.setattr(kuwai_soak, "read_proc_sample", sample)
    monkeypatch.setattr(kuwai_soak.time, "monotonic", lambda: elapsed)
    monkeypatch.setattr(kuwai_soak.time, "sleep", lambda _: None)
    status = kuwai_soak.main(["--pid", "42", "--duration", "600", "--interval", "300"])
    data = json.loads(capsys.readouterr().out)
    assert data["duration_s"] == 600
    assert data["slope_mb_hr"] == 12
    assert data["median_cpu_pct"] == 10
    assert status == 1
