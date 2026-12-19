"""kuwai perf judges frame pacing per screen (missed refreshes, longest gap, coverage), records how long each GPU was awake, and compares cases by medians, spread and what else differed."""
import importlib.machinery
import importlib.util
import json
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]


def load(name, path):
    spec = importlib.util.spec_from_file_location(name, path, loader=importlib.machinery.SourceFileLoader(name, str(path)))
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


fixture = load("perf_fixture_pacing", HERE / "test_kuwai_perf.py")
perf_mod = load("kuwai_perf_mod", ROOT / "bin/kuwai-perf")


def screen(intervals, refresh=5.0, seconds=None, **extra):
    data = {"refresh_ms": refresh, "intervals_ms": intervals, "presented_ms": [], "seconds": seconds or sum(intervals) / 1000.0}
    data.update(extra)
    return data


def test_steady_frames_pass_and_missed_refreshes_are_counted():
    good = perf_mod.pacing(screen([5.0] * 1000), 5.0)
    assert good["verdict"] == "pass" and good["missed"] == 0 and good["coverage_pct"] == 100.0
    jittery = perf_mod.pacing(screen([5.0] * 950 + [10.2] * 50), 5.25)
    assert jittery["missed"] == 50 and jittery["verdict"] == "fail" and jittery["missed_pct"] > 1.0
    assert perf_mod.pacing(screen([5.0] * 950 + [10.2] * 50), 5.25, max_missed_pct=10)["verdict"] == "pass"


def test_one_long_gap_fails_even_when_few_refreshes_were_missed():
    j = perf_mod.pacing(screen([5.0] * 4000 + [80.0]), 20.0)
    assert j["missed_pct"] < 1.0 and j["longest_ms"] == 80.0 and j["verdict"] == "fail"


def test_a_gap_over_a_second_fails_and_low_coverage_is_unmeasured_not_passed():
    stall = perf_mod.pacing(screen([5.0] * 20000 + [1500.0]), 101.5)
    assert stall["verdict"] == "fail" and stall["blank"] == 1 and "screen was off" in stall["why"]
    dark = perf_mod.pacing(screen([5.0] * 1000, seconds=30.0), 30.0)
    assert dark["verdict"] == "unmeasured" and dark["coverage_pct"] < 90
    assert perf_mod.pacing(screen([]), 10.0)["verdict"] == "unmeasured"
    assert perf_mod.pacing(screen([5.0] * 10, refresh=0.0), 0.05)["verdict"] == "unmeasured"


def test_presented_gaps_are_the_basis_only_when_most_frames_came_back_timed():
    timed = screen([5.0] * 200, presented_ms=[5.0] * 150 + [15.0] * 49, timings={"presented": 200, "untimed": 0, "aged": 0})
    j = perf_mod.pacing(timed, 1.0)
    assert j["basis"] == "presented" and j["missed"] == 98
    few = screen([5.0] * 200, presented_ms=[15.0] * 40, timings={"presented": 41, "untimed": 0, "aged": 159})
    assert perf_mod.pacing(few, 1.0)["basis"] == "callbacks"


def test_strict_pacing_needs_dense_presentations_and_full_time_coverage():
    data = screen([5.0] * 200, presented_ms=[5.0] * 199, timings={"presented": 200})
    assert perf_mod.pacing(data, require_presented=True)["verdict"] == "pass"
    data["timings"]["aged"] = 12
    assert perf_mod.pacing(data, require_presented=True)["verdict"] == "unmeasured"
    data["timings"]["aged"] = 0
    data["presented_ms"] = [5.0] * 189
    assert perf_mod.pacing(data, require_presented=True)["verdict"] == "unmeasured"


def probe_with(env, monitors):
    Path(env["KUWAI_PERF_PROBE"]).write_text(
        "import json, signal, sys, time\n"
        f"OUT = {json.dumps(json.dumps({'monitors': monitors, 'error': ''}))}\n"
        "signal.signal(signal.SIGTERM, lambda *a: (print(OUT), sys.stdout.flush(), sys.exit(0)))\n"
        "time.sleep(60)\n")


def test_gate_exits_by_verdict_and_the_report_says_why(tmp_path):
    env = fixture.machine(tmp_path / "pass")
    probe_with(env, {"DP-3": screen([5.0] * 600, seconds=3.0)})
    ok = fixture.perf(env, "run", "steady", "--seconds", "0.5", "--interval", "0.25", "--gate")
    assert ok.returncode == 0, ok.stderr
    strict = fixture.perf(env, "pacing", ok.stdout.strip(), "--require-presented")
    assert strict.returncode == 3 and "need presentation timestamps" in strict.stdout
    text, s = fixture.summary(ok.stdout.strip())
    assert s["frames.DP_3.pacing"] == "pass" and s["frames.DP_3.missed"] == "0"
    assert "[pacing]\nDP-3: pass · 0% estimated callback intervals missed (0 of 600)" in text
    assert "pacing_limits: 1% missed, 50 ms longest gap" in text and "DP-3: pass" in ok.stderr

    env = fixture.machine(tmp_path / "fail")
    probe_with(env, {"DP-3": screen([5.0] * 590 + [162.0], seconds=3.2)})
    bad = fixture.perf(env, "run", "stalls", "--seconds", "0.5", "--interval", "0.25", "--gate")
    assert bad.returncode == 1
    path = bad.stdout.strip()
    assert "DP-3: fail" in Path(path).read_text()
    again = fixture.perf(env, "pacing", path, "--max-gap-ms", "200", "--max-missed-pct", "10")
    assert again.returncode == 0 and "DP-3: pass" in again.stdout, again.stdout
    assert fixture.perf(env, "pacing", path).returncode == 1

    env = fixture.machine(tmp_path / "dark")
    probe_with(env, {"DP-3": screen([], seconds=3.0)})
    assert fixture.perf(env, "run", "dark", "--seconds", "0.5", "--interval", "0.25", "--gate").returncode == 3
    assert fixture.perf(env, "run", "x", "--seconds", "0.3", "--no-frames", "--gate").returncode == 2


def test_each_graphics_cards_awake_share_comes_from_runtime_pm_counters(tmp_path):
    env = fixture.machine(tmp_path)
    power = Path(env["KUWAI_PERF_SYS"]) / "class/drm/card0/device/power"
    power.mkdir(parents=True)
    (power.parent / "vendor").write_text("0x10de\n")
    (power / "runtime_status").write_text("active\n")
    (power / "runtime_active_time").write_text("1000\n")
    (power / "runtime_suspended_time").write_text("5000\n")
    bump = f"sleep 0.2; echo 1250 > '{power}/runtime_active_time'; echo 5750 > '{power}/runtime_suspended_time'; sleep 0.2"
    out = fixture.perf(env, "run", "wake", "--interval", "0.1", "--no-frames", "--", "sh", "-c", bump)
    assert out.returncode == 0, out.stderr
    text, s = fixture.summary(out.stdout.strip())
    assert s["gpu.card0_nvidia.awake_pct"] == "25.0"
    assert "gpu_card: card0 nvidia active" in text


def report(path, case, summary, **heads):
    rows = [f"# kuwai perf · {case}", f"case: {case}"] + [f"{k}: {v}" for k, v in heads.items()]
    rows += ["", "[summary]"] + [f"{k} = {v}" for k, v in summary.items()]
    path.write_text("\n".join(rows) + "\n")
    return str(path)


def test_compare_uses_medians_marks_only_separated_cases_and_names_confounders(tmp_path):
    env = fixture.machine(tmp_path)
    files = [report(tmp_path / f"{i}.txt", case, {"workload.seconds": secs, "frames.DP_3.p99_ms": p99, "workload.exit": code},
                    gpu_sync="stock", ac_online=ac)
             for i, (case, secs, p99, code, ac) in enumerate((
                 ("igpu", 10.0, 6.0, 0, "1"), ("dgpu", 7.0, 9.0, 0, "1"), ("dgpu", 7.2, 5.0, 0, "1"),
                 ("igpu", 10.4, 8.0, 0, "1"), ("igpu", 99.0, 5.0, 2, "1"), ("igpu", 10.2, 7.0, 0, "1")))]
    out = fixture.perf(env, "compare", *files)
    assert out.returncode == 0, out.stderr
    lines = out.stdout.splitlines()
    secs = next(l for l in lines if l.startswith("workload.seconds"))
    assert "10.20 (n=3)" in secs and "7.10 (n=2)" in secs and secs.rstrip().endswith("-3.10 *")
    p99 = next(l for l in lines if l.startswith("frames.DP_3.p99_ms"))
    assert not p99.rstrip().endswith("*"), "overlapping runs are inside the spread"
    assert "note: left out 4.txt (igpu): its workload exited 2" in out.stdout
    assert "differ in" not in out.stdout
    files.append(report(tmp_path / "6.txt", "dgpu", {"workload.seconds": 7.1}, gpu_sync="stock", ac_online="0"))
    mixed = fixture.perf(env, "compare", *files).stdout
    assert "note: dgpu mixes runs with different ac_online: 0 / 1" in mixed
    plugged = [report(tmp_path / "a.txt", "a", {"workload.seconds": 1}, ac_online="1", monitor="DP-3 2560x1440@200.0 vrr=0"),
               report(tmp_path / "b.txt", "b", {"workload.seconds": 2}, ac_online="0", monitor="DP-3 2560x1440@60.0 vrr=0")]
    apart = fixture.perf(env, "compare", *plugged).stdout
    assert "note: the cases differ in ac_online: a 1; b 0" in apart
    assert "note: the cases differ in monitor" in apart and "a case has one run" in apart


def test_sysfs_sources_are_found_once_and_one_package_counter_is_read(tmp_path):
    sysd = tmp_path / "sys"
    for cpu, core in ((0, 0), (1, 0), (2, 1), (3, 1)):
        d = sysd / f"devices/system/cpu/cpu{cpu}"
        (d / "topology").mkdir(parents=True)
        (d / "topology/physical_package_id").write_text("0\n")
        (d / "topology/core_id").write_text(f"{core}\n")
        (d / "thermal_throttle").mkdir()
        (d / "thermal_throttle/package_throttle_count").write_text("7\n")
        (d / "thermal_throttle/core_throttle_count").write_text(f"{core}\n")
    old = perf_mod.SYS
    try:
        perf_mod.SYS = sysd
        perf_mod.throttle_files.cache_clear()
        assert perf_mod.thermal_throttles() == {"package": {"cpu0": 7}, "core": {"cpu0": 0, "cpu2": 1}}
        (sysd / "devices/system/cpu/cpu5").mkdir()
        perf_mod.thermal_throttles()
        assert perf_mod.throttle_files.cache_info().misses == 1
    finally:
        perf_mod.SYS = old
        perf_mod.throttle_files.cache_clear()
