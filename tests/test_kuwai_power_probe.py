import importlib.machinery
import importlib.util
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]


def load_probe():
    loader = importlib.machinery.SourceFileLoader("kuwai_power_probe", str(ROOT / "bin/kuwai-power-probe"))
    spec = importlib.util.spec_from_loader("kuwai_power_probe", loader)
    mod = importlib.util.module_from_spec(spec)
    loader.exec_module(mod)
    return mod


def test_parse_undervolt_and_rapl_wrap():
    mod = load_probe()
    uv = mod.parse_undervolt_conf(
        "# comment\nundervolt 0 'CPU' -85\nundervolt 2 'CPU Cache' -75\nundervolt 1 'GPU' -35\n"
    )
    assert uv == {"CPU": -85.0, "CPU Cache": -75.0, "GPU": -35.0}
    assert mod.rapl_delta_w(1_000_000, 11_000_000, 100_000_000, 1.0) == 10.0
    assert mod.rapl_delta_w(95_000_000, 5_000_000, 100_000_000, 1.0) == 10.0


def test_probe_reads_fake_sysfs_and_computes_health_and_watts(tmp_path):
    mod = load_probe()
    sysfs = tmp_path / "sys"
    proc = tmp_path / "proc"
    etc = tmp_path / "etc"
    (sysfs / "class/powercap/intel-rapl:0").mkdir(parents=True)
    (sysfs / "class/powercap/intel-rapl:0/energy_uj").write_text("10000000\n")
    (sysfs / "class/powercap/intel-rapl:0/max_energy_range_uj").write_text("100000000\n")
    (sysfs / "class/powercap/intel-rapl:0/constraint_0_power_limit_uw").write_text("70000000\n")
    (sysfs / "class/powercap/intel-rapl:0/constraint_1_power_limit_uw").write_text("105000000\n")
    (sysfs / "devices/cpu_core").mkdir(parents=True)
    (sysfs / "devices/cpu_core/cpus").write_text("0-1\n")
    (sysfs / "devices/cpu_atom").mkdir(parents=True)
    (sysfs / "devices/cpu_atom/cpus").write_text("2\n")
    for idx, khz in [(0, "4100000"), (1, "4300000"), (2, "2800000")]:
        d = sysfs / f"devices/system/cpu/cpu{idx}/cpufreq"
        d.mkdir(parents=True)
        (d / "scaling_cur_freq").write_text(f"{khz}\n")
    (sysfs / "kernel/sched_ext/root").mkdir(parents=True)
    (sysfs / "kernel/sched_ext/root/ops").write_text("lavd_1.1.5\n")
    (sysfs / "class/power_supply/BAT1").mkdir(parents=True)
    (sysfs / "class/power_supply/BAT1/capacity").write_text("80\n")
    (sysfs / "class/power_supply/BAT1/status").write_text("Discharging\n")
    (sysfs / "class/power_supply/BAT1/power_now").write_text("10000000\n")
    (sysfs / "class/power_supply/BAT1/energy_now").write_text("45000000\n")
    (sysfs / "class/power_supply/BAT1/energy_full").write_text("57000000\n")
    (sysfs / "class/power_supply/BAT1/energy_full_design").write_text("60000000\n")
    (sysfs / "class/power_supply/BAT1/cycle_count").write_text("154\n")
    proc.mkdir(parents=True)
    (proc / "interrupts").write_text("           CPU0\n  1: 100 i915\n")
    etc.mkdir(parents=True)
    (etc / "intel-undervolt.conf").write_text("undervolt 0 'CPU' -85\n")

    probe = mod.Probe(sysfs=str(sysfs), proc=str(proc), etc=str(etc))
    probe.sample(now=100.0, allow_smi=False)
    (sysfs / "class/powercap/intel-rapl:0/energy_uj").write_text("22500000\n")
    (proc / "interrupts").write_text("           CPU0\n  1: 310 i915\n")
    snap = probe.sample(now=101.0, allow_smi=False)

    assert snap["cpu"]["packageW"] == 12.5
    assert snap["cpu"]["pl1W"] == 70.0
    assert snap["cpu"]["pGhz"] == 4.2
    assert snap["cpu"]["pThreads"] == 2 and snap["cpu"]["pCores"] is None
    assert snap["cpu"]["throttleCount"] is None
    assert snap["cpu"]["eGhz"] == 2.8
    assert snap["cpu"]["scheduler"] == "lavd"
    assert snap["cpu"]["undervolt"] == {"CPU": -85.0}
    assert snap["battery"]["healthPct"] == 95.0
    assert snap["battery"]["powerW"] == 10.0
    assert snap["battery"]["hoursRemaining"] == 4.5
    assert snap["wakeups"][0] == {"name": "i915", "perSec": 210.0}


def test_topology_and_overlapping_counters(tmp_path):
    root = tmp_path / "devices/system/cpu"
    root.mkdir(parents=True)
    (root / "online").write_text("0-2")
    for kind, spec in [("core", "0-1"), ("atom", "2")]:
        group = tmp_path / f"devices/cpu_{kind}"
        group.mkdir()
        (group / "cpus").write_text(spec)
    for i in range(3):
        topo = root / f"cpu{i}/topology"
        topo.mkdir(parents=True)
        (topo / "physical_package_id").write_text(str(i // 2))
        (topo / "core_id").write_text("0")
        counters = topo.parent / "thermal_throttle"
        counters.mkdir()
        (counters / "package_throttle_count").write_text("14")
        (counters / "core_throttle_count").write_text("3")
    probe = load_probe().Probe(tmp_path, tmp_path, tmp_path)
    cpu = probe.sample()["cpu"]
    assert (cpu["cores"], cpu["threads"]) == (2, 3)
    assert (cpu["pCores"], cpu["pThreads"], cpu["eCores"]) == (1, 2, 1)
    assert cpu["throttleCount"] == 14 and not cpu["throttleIncreased"]
    (counters / "core_throttle_count").write_text("4")
    assert probe.sample()["cpu"]["throttleIncreased"]
    assert not probe.sample()["cpu"]["throttleIncreased"]


def test_gpu_reports_its_pci_power_state_and_why_it_is_awake(tmp_path):
    mod = load_probe()
    sysfs = tmp_path / "sys"
    proc = tmp_path / "proc"
    dev = sysfs / "bus/pci/devices/0000:01:00.0"
    (dev / "power").mkdir(parents=True)
    (dev / "vendor").write_text("0x10de\n")
    (dev / "class").write_text("0x030000\n")
    (dev / "power/runtime_status").write_text("suspended\n")
    (dev / "power/runtime_active_time").write_text("1000\n")
    (dev / "power/runtime_suspended_time").write_text("9000\n")
    (dev / "power_state").write_text("D3cold\n")
    conn = dev / "drm/card1/card1-DP-3"
    conn.mkdir(parents=True)
    (conn / "status").write_text("disconnected\n")
    proc.mkdir(parents=True)
    probe = mod.Probe(sysfs=str(sysfs), proc=str(proc), etc=str(tmp_path / "etc"))
    gpu = probe.sample(now=1.0, allow_smi=False)["gpu"]
    assert gpu["status"] == "suspended"
    assert gpu["powerState"] == "D3cold"
    assert gpu["asleepPct"] == 90.0
    assert gpu["connectors"] == []
    assert gpu["holders"] == []
    assert gpu["smi"] is None
    (dev / "power/runtime_status").write_text("active\n")
    (dev / "power_state").write_text("D0\n")
    (conn / "status").write_text("connected\n")
    gpu = probe.sample(now=2.0, allow_smi=False)["gpu"]
    assert gpu["powerState"] == "D0"
    assert gpu["connectors"] == ["DP-3"]


def test_suspended_and_idle_rtd3_avoid_waking_or_pinging_gpu(tmp_path, monkeypatch):
    mod = load_probe()
    sysfs = tmp_path / "sys"
    proc = tmp_path / "proc"
    dev = sysfs / "bus/pci/devices/0000:01:00.0"
    (dev / "power").mkdir(parents=True)
    (dev / "vendor").write_text("0x10de\n")
    (dev / "class").write_text("0x030000\n")
    (dev / "power/runtime_status").write_text("suspended\n")
    (dev / "power/control").write_text("auto\n")
    (dev / "power_state").write_text("D3cold\n")
    conn = dev / "drm/card0/card0-DP-3"
    conn.mkdir(parents=True)
    (conn / "status").write_text("disconnected\n")
    pdir = proc / "driver/nvidia/gpus/0000:01:00.0"
    pdir.mkdir(parents=True)
    (pdir / "power").write_text("Runtime D3 status: Enabled (fine-grained)\nVideo Memory: Off\n")

    smi_calls = []
    conn_calls = []
    real_connectors = mod.read_card_connectors
    monkeypatch.setattr(mod, "read_nvidia_smi", lambda: smi_calls.append(1) or {"name": "RTX", "powerW": 5.0})
    monkeypatch.setattr(mod, "read_card_connectors", lambda s, d: conn_calls.append(1) or real_connectors(s, d))

    probe = mod.Probe(sysfs=str(sysfs), proc=str(proc), etc=str(tmp_path / "etc"))
    snap = probe.sample(now=10.0, allow_smi=True)["gpu"]
    assert snap["status"] == "suspended" and snap["connectors"] == [] and snap["smi"] is None
    assert conn_calls == [] and smi_calls == []

    (dev / "power/runtime_status").write_text("active\n")
    (dev / "power_state").write_text("D0\n")
    snap = probe.sample(now=11.0, allow_smi=True)["gpu"]
    assert snap["smi"] is None and smi_calls == []

    (pdir / "power").write_text("Runtime D3 status: Enabled (fine-grained)\nVideo Memory: Active\n")
    snap = probe.sample(now=12.0, allow_smi=True)["gpu"]
    assert len(smi_calls) == 1 and snap["smi"]["name"] == "RTX"
    probe.sample(now=18.0, allow_smi=True)
    assert len(smi_calls) == 1
    probe.sample(now=33.0, allow_smi=True)
    assert len(smi_calls) == 2

    (dev / "power/runtime_status").write_text("suspended\n")
    (dev / "power_state").write_text("D3cold\n")
    snap = probe.sample(now=34.0, allow_smi=True)["gpu"]
    assert snap["smi"] is None and probe.cached_smi is None


def on_a_trip(tmp_path, monkeypatch, status=("active",), battery="Discharging", control="auto", holders=("Hyprland", "steam"), intel=True, screen=""):
    mod = load_probe()
    sysfs = tmp_path / "sys"
    card, bat = sysfs / "bus/pci/devices/0000:01:00.0", sysfs / "class/power_supply/BAT0"
    files = {card / "vendor": "0x10de", card / "class": "0x030000", card / "power/control": control, card / "power/runtime_status": status[0],
             bat / "status": battery, bat / "charge_now": "2500000", bat / "current_now": "-1500000", bat / "voltage_now": "16000000"}
    if intel:
        files |= {sysfs / "bus/pci/devices/0000:00:02.0/vendor": "0x8086", sysfs / "bus/pci/devices/0000:00:02.0/class": "0x030000"}
    for path, text in files.items():
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(text + "\n")
    left = list(status[1:])

    def sleep(_):
        if left:
            (card / "power/runtime_status").write_text(left.pop(0) + "\n")
    monkeypatch.setattr(mod.time, "sleep", sleep)
    monkeypatch.setattr(mod, "read_nvidia_holders", lambda proc: list(holders))
    monkeypatch.setattr(mod, "read_card_connectors", lambda *a: [screen] if screen else [])
    monkeypatch.setattr(mod, "read_nvidia_smi", lambda: {"powerW": 9.0})
    monkeypatch.setattr(mod, "compute_users", lambda: ["ollama"])
    return mod.trip(str(sysfs), str(tmp_path / "proc"))


def test_a_trip_names_who_keeps_the_card_on_and_what_it_draws(tmp_path, monkeypatch):
    assert on_a_trip(tmp_path, monkeypatch) == {"desktop": True, "apps": ["steam"], "cardW": 9.0, "leftWh": 40.0, "drawW": 24.0}


def test_a_service_of_another_user_is_still_named(tmp_path, monkeypatch):
    got = on_a_trip(tmp_path, monkeypatch, holders=())
    assert got["apps"] == ["ollama"] and not got["desktop"]


def test_a_trip_says_nothing_when_the_card_can_sleep_or_must_not(tmp_path, monkeypatch):
    quiet = [{"status": ("suspended",)}, {"status": ("active", "active", "suspended")}, {"battery": "Charging"}, {"control": "on"},
             {"intel": False}, {"screen": "HDMI-A-1"}]
    for n, case in enumerate(quiet):
        assert on_a_trip(tmp_path / str(n), monkeypatch, **case) == {}, case
