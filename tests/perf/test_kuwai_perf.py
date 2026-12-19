"""kuwai perf: a fixed-length record of pressure, swap, reclaim and frame times, and A/B runs in alternating order."""
import json
import os
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
BIN = ROOT / "bin/kuwai-perf"


def machine(tmp_path):
    proc, sysd, cg = tmp_path / "proc", tmp_path / "sys", tmp_path / "cgroup"
    (proc / "pressure").mkdir(parents=True)
    for r in ("cpu", "memory", "io"):
        (proc / "pressure" / r).write_text("some avg10=0.00 avg60=0.00 avg300=0.00 total=1000\n"
                                           "full avg10=0.00 avg60=0.00 avg300=0.00 total=500\n")
    (proc / "vmstat").write_text("pswpin 10\npswpout 20\nallocstall_normal 3\nallocstall_movable 4\npgscan_direct 9\nnr_free_pages 1\n")
    (proc / "meminfo").write_text("MemTotal: 24000000 kB\nMemAvailable: 8000000 kB\nSwapTotal: 25000000 kB\nSwapFree: 20000000 kB\n")
    (proc / "swaps").write_text("Filename Type Size Used Priority\n/dev/nvme1n1p7 partition 14884860 0 -1\n")
    (proc / "sys/vm").mkdir(parents=True)
    (proc / "sys/vm/swappiness").write_text("60\n")
    (proc / "sys/kernel").mkdir(parents=True)
    (proc / "sys/kernel/osrelease").write_text("7.3.6-zen1\n")
    hypr = proc / "4242"
    hypr.mkdir()
    (hypr / "comm").write_text("Hyprland\n")
    (hypr / "cgroup").write_text("0::/user.slice/user-1000.slice/session-4.scope\n")
    uid = os.getuid()
    for rel in ("user.slice/user-1000.slice/session-4.scope", f"user.slice/user-{uid}.slice/user@{uid}.service/session.slice"):
        d = cg / rel
        d.mkdir(parents=True, exist_ok=True)
        (d / "memory.pressure").write_text("some avg10=0.00 avg60=0.00 avg300=0.00 total=0\nfull avg10=0.00 avg60=0.00 avg300=0.00 total=0\n")
        (d / "cpu.pressure").write_text("some avg10=0.00 avg60=0.00 avg300=0.00 total=0\n")
        (d / "memory.events").write_text("low 0\nhigh 2\nmax 0\noom 0\noom_kill 0\n")
        (d / "memory.current").write_text(str(300 << 20) + "\n")
        (d / "memory.swap.current").write_text("0\n")
        (d / "memory.swap.max").write_text("0\n")
    sysd.mkdir()
    bin_dir = tmp_path / "bin"
    bin_dir.mkdir()
    (bin_dir / "systemctl").write_text("#!/bin/sh\nexit 1\n")
    (bin_dir / "systemctl").chmod(0o755)
    probe = tmp_path / "probe.py"
    probe.write_text("import json, signal, sys, time\n"
                     "signal.signal(signal.SIGTERM, lambda *a: (print(json.dumps({'monitors': {'DP-3': {'refresh_ms': 5.0, "
                     "'presented_ms': [5.0, 9.0], 'intervals_ms': [5.0] * 98 + [17.0, 162.0]}}, 'error': ''})), sys.stdout.flush(), sys.exit(0)))\n"
                     "time.sleep(60)\n")
    env = {"PATH": f"{bin_dir}:{os.environ['PATH']}", "HOME": str(tmp_path / "home"), "KUWAI_PERF_PROC": str(proc),
           "KUWAI_PERF_SYS": str(sysd), "KUWAI_PERF_CGROUP": str(cg), "KUWAI_PERF_PROBE": str(probe),
           "WAYLAND_DISPLAY": "wayland-test", "XDG_RUNTIME_DIR": os.environ["XDG_RUNTIME_DIR"]}
    (tmp_path / "home").mkdir()
    return env


def perf(env, *args):
    return subprocess.run([sys.executable, str(BIN), *args], env=env, capture_output=True, text=True, timeout=60, stdin=subprocess.DEVNULL)


def summary(path):
    text = Path(path).read_text()
    block = text.split("[summary]\n", 1)[1].split("\n\n", 1)[0]
    return text, dict(line.split(" = ", 1) for line in block.splitlines())


def test_a_run_records_pressure_swap_reclaim_and_frame_tails_into_power_runs(tmp_path):
    env = machine(tmp_path)
    out = perf(env, "run", "zswap 60", "--seconds", "1", "--interval", "0.25")
    assert out.returncode == 0, out.stderr
    path = Path(out.stdout.strip())
    assert path.parent == tmp_path / "home/power-runs" and path.name.endswith("-zswap-60.txt")
    text, s = summary(path)
    assert "case: zswap 60" in text and "swappiness: 60" in text
    assert "cgroup.hyprland: " in text and "cgroup.session.memory.swap.max: 0" in text
    assert "turbostat: skipped (needs root" in text, "no root unless asked, and it says so"
    for key in ("psi.memory.full_pct", "psi.cpu.some_pct", "vm.pswpin", "vm.pswpout", "vm.allocstall", "vm.pgscan_direct",
                "hyprland.memory.full_pct", "session.events.high"):
        assert key in s, key
    assert s["frames.DP_3.late_callbacks"] == "2"
    assert s["frames.DP_3.presented_n"] == "2" and s["frames.DP_3.presented_p95_ms"] == "9.0"
    assert s["frames.DP_3.p50_ms"] == "5.0" and s["frames.DP_3.max_ms"] == "162.0"
    assert s["frames.DP_3.over_50ms"] == "1" and s["frames.DP_3.over_2x_median"] == "2"
    again = perf(env, "run", "zswap 60", "--seconds", "0.5", "--interval", "0.25", "--no-frames")
    assert Path(again.stdout.strip()).name.endswith("-zswap-60-2.txt"), "a second run never overwrites the first"
    assert "frames: skipped (--no-frames)" in Path(again.stdout.strip()).read_text()


def test_with_a_workload_it_records_until_the_workload_ends_and_keeps_its_status(tmp_path):
    env = machine(tmp_path)
    out = perf(env, "run", "build", "--interval", "0.2", "--no-frames", "--", "sh", "-c", "sleep 0.5; exit 3")
    assert out.returncode == 0, out.stderr
    text, s = summary(out.stdout.strip())
    assert s["workload.exit"] == "3"
    assert 0.3 < float(s["workload.seconds"]) < 5
    assert "workload: sh -c 'sleep 0.5; exit 3'" in text


def test_ab_alternates_the_order_and_switches_with_the_owners_commands(tmp_path):
    env = machine(tmp_path)
    log = tmp_path / "switched"
    out = perf(env, "ab", "swap100", "swap60", "--rounds", "2", "--settle", "0", "--seconds", "0.4", "--interval", "0.2",
               "--no-frames", "--set-a", f"echo A >> {log}", "--set-b", f"echo B >> {log}")
    assert out.returncode == 0, out.stderr
    assert log.read_text().split() == ["A", "B", "B", "A"]
    files = sorted((tmp_path / "home/power-runs").glob("*.txt"))
    assert len(files) == 4
    assert "swap100" in out.stdout and "swap60" in out.stdout and "(n=2)" in out.stdout


def test_ab_without_a_switch_command_or_a_terminal_refuses_instead_of_guessing(tmp_path):
    env = machine(tmp_path)
    out = perf(env, "ab", "a", "b", "--seconds", "0.2", "--no-frames")
    assert out.returncode == 1 and "--set-a" in out.stderr
    assert not (tmp_path / "home/power-runs").exists() or not list((tmp_path / "home/power-runs").glob("*.txt"))


def test_it_reads_and_never_writes_outside_its_report(tmp_path):
    env = machine(tmp_path)
    before = {p: p.read_bytes() for p in (tmp_path / "proc").rglob("*") if p.is_file()}
    before.update({p: p.read_bytes() for p in (tmp_path / "cgroup").rglob("*") if p.is_file()})
    assert perf(env, "run", "x", "--seconds", "0.3", "--interval", "0.1", "--no-frames").returncode == 0
    after = {p: p.read_bytes() for p in before}
    assert before == after
    text = BIN.read_text()
    assert "write_text" not in text and ".write(" in text
    for verb in ('"sysctl"', "swapoff", "swapon", "set-property", "drop_caches"):
        assert verb not in text, verb


def test_kuwai_perf_has_help():
    out = subprocess.run([sys.executable, str(BIN), "--help"], capture_output=True, text=True, timeout=30)
    assert out.returncode == 0 and "kuwai perf run CASE" in out.stdout


def test_passive_rapl_and_thermal_telemetry_without_sudo(tmp_path):
    env = machine(tmp_path)
    sysd = tmp_path / "sys"
    rapl = sysd / "class/powercap/intel-rapl:0"
    rapl.mkdir(parents=True)
    (rapl / "name").write_text("package-0\n")
    (rapl / "energy_uj").write_text("90000000\n")
    (rapl / "max_energy_range_uj").write_text("100000000\n")
    tt = sysd / "devices/system/cpu/cpu0/thermal_throttle"
    tt.mkdir(parents=True)
    (tt / "package_throttle_count").write_text("5\n")
    (tt / "core_throttle_count").write_text("2\n")
    hw = sysd / "class/hwmon/hwmon0"
    hw.mkdir(parents=True)
    (hw / "name").write_text("coretemp\n")
    (hw / "temp1_input").write_text("71500\n")

    updater = (
        f"sleep 0.25; "
        f"printf '10000000\\n' > '{rapl}/energy_uj'; "
        f"printf '8\\n' > '{tt}/package_throttle_count'; "
        f"printf '4\\n' > '{tt}/core_throttle_count'; "
        f"printf '79500\\n' > '{hw}/temp1_input'; "
        f"sleep 0.25"
    )
    out = perf(env, "run", "thermal", "--interval", "0.15", "--no-frames", "--", "sh", "-c", updater)
    assert out.returncode == 0, out.stderr
    text, s = summary(out.stdout.strip())
    assert float(s["power.package_w"]) > 0
    assert s["thermal.package_throttles"] == "3"
    assert s["thermal.core_throttles"] == "2"
    assert float(s["thermal.cpu_c.max"]) == 79.5
    assert float(s["thermal.cpu_c.mean"]) >= 71.5
    assert "scheduler: EEVDF" in text
    cmp_out = perf(env, "compare", out.stdout.strip())
    assert cmp_out.returncode == 0
    assert "power.package_w" in cmp_out.stdout and "thermal.package_throttles" in cmp_out.stdout
