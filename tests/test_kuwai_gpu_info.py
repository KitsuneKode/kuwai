"""Fixture tests ensuring bin/kuwai-gpu-info stays passive when the dGPU sleeps or cools down."""
import importlib.machinery
import importlib.util
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]


def load_gpu_info(script="kuwai-gpu-info"):
    loader = importlib.machinery.SourceFileLoader(Path(script).stem.replace("-", "_"), str(ROOT / "bin" / script))
    spec = importlib.util.spec_from_loader(loader.name, loader)
    mod = importlib.util.module_from_spec(spec)
    loader.exec_module(mod)
    return mod


def make_tree(tmp_path, runtime_status="suspended", power_control="auto", power_state="D3cold", vram_state="Off"):
    sysfs = tmp_path / "sys"
    proc = tmp_path / "proc"
    nv = sysfs / "bus/pci/devices/0000:01:00.0"
    (nv / "power").mkdir(parents=True)
    (nv / "vendor").write_text("0x10de\n")
    (nv / "class").write_text("0x030000\n")
    (nv / "power/runtime_status").write_text(runtime_status + "\n")
    (nv / "power/control").write_text(power_control + "\n")
    (nv / "power_state").write_text(power_state + "\n")
    pdir = proc / "driver/nvidia/gpus/0000:01:00.0"
    pdir.mkdir(parents=True)
    (pdir / "power").write_text(
        f"Runtime D3 status:          Enabled (fine-grained)\nVideo Memory:               {vram_state}\n"
    )
    igpu = sysfs / "class/drm/card1/device"
    igpu.mkdir(parents=True)
    (igpu / "vendor").write_text("0x8086\n")
    (sysfs / "class/drm/card1/gt_act_freq_mhz").write_text("300\n")
    (sysfs / "class/drm/card1/gt_max_freq_mhz").write_text("1450\n")
    (sysfs / "firmware/acpi").mkdir(parents=True)
    (sysfs / "firmware/acpi/platform_profile").write_text("balanced\n")
    (sysfs / "firmware/acpi/platform_profile_choices").write_text("low-power balanced performance\n")
    (sysfs / "kernel/sched_ext/root").mkdir(parents=True)
    (sysfs / "kernel/sched_ext/state").write_text("enabled\n")
    (sysfs / "kernel/sched_ext/root/ops").write_text("lavd_1.1.5\n")
    return sysfs, proc


def test_assistant_limits_queries_to_an_awake_card(tmp_path, monkeypatch):
    context = load_gpu_info("kuwai_context.py")
    calls = []
    monkeypatch.setattr(context, "_out", lambda argv: calls.append(argv) or "GPU")
    sysfs, proc = make_tree(tmp_path)
    pci = "0000:01:00.0"
    dev = sysfs / "bus/pci/devices" / pci
    driver = sysfs / "bus/pci/drivers/nvidia"
    driver.mkdir(parents=True)
    (driver / pci).symlink_to(dev)

    def query():
        return context.nvidia_query("name", sysfs=sysfs, proc=proc)

    assert not query()
    (dev / "power/runtime_status").write_text("active\n")
    assert not query()
    (dev / "power_state").write_text("D0\n")
    assert not query()
    (proc / "driver/nvidia/gpus" / pci / "power").write_text("Video Memory: Active\n")
    assert query() == "GPU"
    assert calls == [["nvidia-smi", "-i", pci, "--query-gpu=name", "--format=csv,noheader"]]


def test_suspended_d3_and_rtd3_cooling_never_call_nvidia_smi(tmp_path, monkeypatch):
    mod = load_gpu_info()
    calls = []
    monkeypatch.setattr(mod.shutil, "which", lambda name: "/usr/bin/nvidia-smi" if name == "nvidia-smi" else None)
    monkeypatch.setattr(mod.subprocess, "check_output", lambda *a, **kw: calls.append(a) or "")

    for idx, case in enumerate([
        ("suspended", "auto", "D3cold", "Off"),
        ("suspending", "auto", "D0", "Active"),
        ("active", "auto", "D3hot", "Active"),
        ("active", "auto", "D0", "Off"),
    ]):
        sysfs, proc = make_tree(tmp_path / f"case{idx}", *case)
        data = mod.collect(str(sysfs), str(proc))
        assert data["nvidia"]["present"] is True
        assert data["intel"]["maxMHz"] == 1450
        assert data["scheduler"]["name"] == "scx_lavd"
        assert data["platform"]["current"] == "balanced"
    assert calls == []


def test_freeze_snap_skips_nvidia_smi_when_dgpu_is_suspended(tmp_path):
    import os
    import subprocess

    sysfs, _ = make_tree(tmp_path / "hw", "suspended", "auto", "D3cold", "Off")
    fake_bin = tmp_path / "bin"
    fake_bin.mkdir()
    smi_flag = tmp_path / "smi-called"
    (fake_bin / "nvidia-smi").write_text(f"#!/bin/sh\ntouch '{smi_flag}'\necho 'P0, 10%, 1000 MHz, 12 W'\n")
    (fake_bin / "nvidia-smi").chmod(0o755)
    for tool in ("hyprctl", "jq", "top", "grim", "notify-send", "pgrep"):
        (fake_bin / tool).write_text("#!/bin/sh\nexit 0\n")
        (fake_bin / tool).chmod(0o755)
    env = {
        "PATH": f"{fake_bin}:/usr/bin:/bin",
        "HOME": str(tmp_path),
        "XDG_STATE_HOME": str(tmp_path / "state"),
        "XDG_RUNTIME_DIR": str(tmp_path / "run"),
        "KUWAI_FREEZE_SYS": str(sysfs),
    }
    res = subprocess.run([str(ROOT / "bin/kuwai-freeze-snap")], env=env, capture_output=True, text=True, check=True)
    snap_dir = Path(res.stdout.strip())
    assert not smi_flag.exists()
    assert "gpu: suspended (D3cold)" in (snap_dir / "summary.txt").read_text()


def test_freeze_snap_finishes_when_hyprland_never_answers(tmp_path):
    import subprocess
    import time

    fake_bin = tmp_path / "bin"
    fake_bin.mkdir()
    (tmp_path / "sys").mkdir()
    for tool, body in {"hyprctl": "exec sleep 60", "top": "echo busy", "grim": "", "notify-send": "", "pgrep": ""}.items():
        (fake_bin / tool).write_text(f"#!/bin/sh\n{body}\n")
        (fake_bin / tool).chmod(0o755)
    env = {"PATH": f"{fake_bin}:/usr/bin:/bin", "HOME": str(tmp_path), "XDG_RUNTIME_DIR": str(tmp_path / "run"),
           "KUWAI_FREEZE_SYS": str(tmp_path / "sys")}
    began = time.monotonic()
    res = subprocess.run([str(ROOT / "bin/kuwai-freeze-snap")], env=env, capture_output=True, text=True, check=True, timeout=30)
    assert time.monotonic() - began < 15
    snap = Path(res.stdout.strip())
    assert (snap / "top.txt").read_text() == "busy\n"
    summary = (snap / "summary.txt").read_text()
    assert [line.split(":")[0] for line in summary.splitlines()] == ["time", "focused", "monitor", "load", "gpu", "cursor hidden by typing"]
