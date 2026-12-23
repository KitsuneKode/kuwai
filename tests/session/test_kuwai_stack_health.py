"""kuwai-stack-health: a mismatched stack fails, memory pressure warns, from fake /proc, /sys and pacman."""
import os
import subprocess
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
QT_WARNING = ("Quickshell was built against Qt 6.12.0 but the system has updated to Qt 6.12.1 without "
              "rebuilding the package. This is likely to cause crashes, so the quickshell package must be rebuilt.")


def world(tmp_path, *, module="620.73.04", utils="620.73.04", swap_free_kb=8 << 20, hyprland_mb=600,
          voxtype_mb=300, shell_log="Configuration Loaded\n", lag_ms=40, journal_gap_s=5, stall="0.40",
          manager_env="HOME=/home/x\nELECTRON_OZONE_PLATFORM_HINT=auto\n", failed_units=""):
    tmp_path.mkdir(parents=True, exist_ok=True)
    proc, sys_, pacman = tmp_path / "proc", tmp_path / "sys", tmp_path / "pacman"
    proc.mkdir()
    (proc / "uptime").write_text("900000.00 1.00\n")
    tools = tmp_path / "tools"
    tools.mkdir()
    (tools / "journalctl").write_text(
        f'#!/bin/sh\nnow=$(date +%s)\necho "$((now - 900000 + {journal_gap_s})).000000 host kernel: Linux version"\n'
        'echo "$now.000000 host kernel: later"\n')
    (tools / "journalctl").chmod(0o755)
    (proc / "meminfo").write_text(f"MemTotal: 32000000 kB\nSwapTotal: {16 << 20} kB\nSwapFree: {swap_free_kb} kB\n")
    (proc / "pressure").mkdir()
    (proc / "pressure/memory").write_text(f"some avg10=90.00 avg60=90.00 avg300=90.00 total=1\nfull avg10=0.00 avg60=0.00 avg300={stall} total=1\n")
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
    manager = tmp_path / "manager.env"
    manager.write_text(manager_env)
    failed = tmp_path / "failed.units"
    failed.write_text(failed_units)
    env = {"PATH": f"{tools}:/usr/bin:/bin", "HOME": str(tmp_path), "KUWAI_PROC": str(proc), "KUWAI_SYS": str(sys_),
           "KUWAI_PACMAN_LOCAL": str(pacman), "XDG_RUNTIME_DIR": str(tmp_path), "KUWAI_MANAGER_ENV": str(manager),
           "KUWAI_FAILED_UNITS": str(failed)}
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


def test_swap_over_half_full_and_failed_user_units_and_backup_warn(tmp_path):
    failed = (
        "kunai-wip-backup.service loaded failed failed Nightly backup\n"
        "shiori-watch.service loaded failed failed Shiori file index\n"
    )
    code, levels, text, _ = world(tmp_path, swap_free_kb=6 << 20, failed_units=failed)
    assert code == 0 and levels == {"ok", "warn"}
    assert "swap is over half full" in text
    assert "a backup stopped: kunai-wip-backup.service" in text
    assert "1 user service failed: shiori-watch.service" in text


def test_programs_held_up_by_memory_warn_and_an_unreadable_figure_says_nothing(tmp_path):
    code, levels, text, _ = world(tmp_path / "a", stall="8.20")
    assert code == 0 and "warn" in levels
    assert "programs spent 8% of the last five minutes waiting for it" in text
    _, levels, text, _ = world(tmp_path / "b", stall="junk")
    assert levels == {"ok"} and "waiting for it" not in text


def test_a_journal_that_lost_the_boot_warns(tmp_path):
    code, levels, text, _ = world(tmp_path, journal_gap_s=207 * 3600 // 10)
    assert code == 0 and "warn" in levels
    assert "the journal starts 20.7 h after this boot began" in text


def test_a_node_only_or_test_variable_in_the_user_manager_fails_with_its_fix(tmp_path):
    code, levels, text, _ = world(tmp_path / "a", manager_env="HOME=/h\nELECTRON_RUN_AS_NODE=1\nNODE_OPTIONS=--inspect\n")
    assert code == 1 and "bad" in levels
    assert "ELECTRON_RUN_AS_NODE, NODE_OPTIONS" in text
    assert "fix: systemctl --user unset-environment ELECTRON_RUN_AS_NODE NODE_OPTIONS" in text
    code, _, text, _ = world(tmp_path / "b", manager_env="PYTEST_CURRENT_TEST=x\nTMPDIR=/home/x/.cache/kw/kuwai-pytest-1/t\n")
    assert code == 1 and "PYTEST_CURRENT_TEST, TMPDIR" in text
    code, levels, text, _ = world(tmp_path / "c")
    assert code == 0 and "user manager: nothing from a Node tool or a test run" in text


def test_nvidia_only_flag_and_promote_refusal(tmp_path):
    sys_ = tmp_path / "sys"
    pacman = tmp_path / "pacman"
    (sys_ / "module/nvidia").mkdir(parents=True)
    (sys_ / "module/nvidia/version").write_text("620.70.06\n")
    (pacman / "nvidia-utils-620.85-1").mkdir(parents=True)
    env = {
        "PATH": "/usr/bin:/bin",
        "HOME": str(tmp_path),
        "XDG_STATE_HOME": str(tmp_path / "state"),
        "KUWAI_SYS": str(sys_),
        "KUWAI_PACMAN_LOCAL": str(pacman),
    }
    r = subprocess.run([ROOT / "bin/kuwai-stack-health", "--nvidia-only"], env=env, capture_output=True, text=True, timeout=10)
    assert r.returncode == 1 and "NVIDIA 620.70.06 is loaded but 620.85 is installed" in r.stdout

    state = tmp_path / "state/kuwai"
    state.mkdir(parents=True)
    (state / "dev-root").write_text(str(ROOT) + "\n")
    p = subprocess.run([ROOT / "bin/kuwai-ctl", "promote", "--force"], env=env, capture_output=True, text=True, timeout=10)
    assert p.returncode == 1
    assert "promote refused" in p.stderr and "620.70.06" in p.stderr
