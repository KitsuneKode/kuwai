"""kuwai-stack-health: a mismatched stack fails, memory pressure warns, from fake /proc, /sys and pacman."""
import os
import subprocess
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
QT_WARNING = ("Quickshell was built against Qt 6.12.0 but the system has updated to Qt 6.12.1 without "
              "rebuilding the package. This is likely to cause crashes, so the quickshell package must be rebuilt.")


def world(tmp_path, *, module="620.73.04", utils="620.73.04", swap_free_kb=8 << 20, hyprland_mb=600,
          voxtype_mb=300, shell_log="Configuration Loaded\n", lag_ms=40):
    proc, sys_, pacman = tmp_path / "proc", tmp_path / "sys", tmp_path / "pacman"
    proc.mkdir()
    (proc / "meminfo").write_text(f"MemTotal: 32000000 kB\nSwapTotal: {16 << 20} kB\nSwapFree: {swap_free_kb} kB\n")
    for pid, (name, mb) in {"100": ("Hyprland", hyprland_mb), "200": ("voxtype", voxtype_mb)}.items():
        (proc / pid).mkdir()
        (proc / pid / "comm").write_text(name + "\n")
        (proc / pid / "smaps_rollup").write_text(f"Rss: 1 kB\nPss: {mb * 1024 // 2} kB\nSwap: {mb * 1024 // 2} kB\n")
    if module:
        (sys_ / "module/nvidia").mkdir(parents=True)
        (sys_ / "module/nvidia/version").write_text(module + "\n")
    pacman.mkdir()
    if utils:
        (pacman / f"nvidia-utils-{utils}-1").mkdir()
    (pacman / "nvidia-utils-settings-1.0-1").mkdir()
    qslog = tmp_path / "log.qslog"
    qslog.write_bytes(b"\x00\x01" + shell_log.encode() + b"\x00")
    hypr = tmp_path / "hyprland.log"
    hypr.write_text(f"DEBUG ]: event processing lagging behind by {lag_ms}ms\n")
    env = {"PATH": "/usr/bin:/bin", "HOME": str(tmp_path), "KUWAI_PROC": str(proc), "KUWAI_SYS": str(sys_),
           "KUWAI_PACMAN_LOCAL": str(pacman), "XDG_RUNTIME_DIR": str(tmp_path)}
    r = subprocess.run([ROOT / "bin/kuwai-stack-health", "--shell-log", str(qslog), "--hypr-log", str(hypr)],
                       env=env, capture_output=True, text=True, timeout=10)
    lines = [l.split("\t", 1) for l in r.stdout.splitlines()]
    return r.returncode, {level for level, _ in lines}, "\n".join(m for _, m in lines), r.stderr


def test_a_healthy_session_passes(tmp_path):
    code, levels, text, err = world(tmp_path)
    assert code == 0, err
    assert levels == {"ok"}
    assert "620.73.04 matches" in text and "Hyprland: 600 MB" in text


def test_quickshell_built_for_another_qt_fails(tmp_path):
    code, levels, text, _ = world(tmp_path, shell_log=QT_WARNING)
    assert code == 1 and "bad" in levels
    assert "built against Qt 6.12.0 but Qt 6.12.1 is installed" in text


def test_a_driver_upgraded_under_the_loaded_module_fails(tmp_path):
    code, levels, text, _ = world(tmp_path, module="620.70.06")
    assert code == 1
    assert "NVIDIA 620.70.06 is loaded but 620.73.04 is installed" in text


def test_no_nvidia_module_or_package_is_not_a_failure(tmp_path):
    code, _, text, _ = world(tmp_path, module="", utils="")
    assert code == 0 and "NVIDIA" not in text


def test_memory_pressure_warns_without_failing(tmp_path):
    code, levels, text, _ = world(tmp_path, swap_free_kb=136, hyprland_mb=1600, voxtype_mb=960, lag_ms=2194)
    assert code == 0 and levels == {"ok", "warn"}
    assert "swap almost full" in text
    assert "Hyprland holds 1600 MB" in text and "voxtype holds 960 MB" in text
    assert "fell 2194 ms behind" in text
