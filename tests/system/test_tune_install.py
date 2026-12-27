import configparser
import hashlib
import os
import re
import shutil
import subprocess
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[2]
TUNE = ROOT / "system/tune"
INSTALL = TUNE / "install"
KMS = TUNE / "etc/mkinitcpio.conf.d/90-kuwai-kms.conf"
STATS = TUNE / "usr/lib/systemd/system-sleep/kuwai-sleep-stats"
REBIND = TUNE / "usr/local/lib/kuwai/nvidia-rtd3-rebind"
PARTS = ["sysctl", "thp", "mglru", "zram", "oomd", "logind", "resolved", "initramfs", "wait-online", "sleep-stats",
         "power", "thermald", "nvidia-rtd3", "cpuidle", "nvme", "session", "zswap", "audio-rt", "wifi-latency",
         "shutdown", "journal", "hibernate", "session-noswap", "agent-limits", "battery-limit"]
FILES = {
    "sysctl": ["etc/sysctl.d/90-kuwai-power.conf", "etc/modules-load.d/90-kuwai-bbr.conf"],
    "thp": ["etc/tmpfiles.d/kuwai-thp.conf"],
    "mglru": ["etc/tmpfiles.d/kuwai-mglru.conf"],
    "zram": ["etc/systemd/zram-generator.conf.d/90-kuwai.conf"],
    "oomd": ["etc/systemd/oomd.conf.d/10-kuwai.conf", "etc/systemd/user/app.slice.d/10-kuwai-oomd.conf"],
    "logind": ["etc/systemd/logind.conf.d/20-kuwai-inhibit-delay.conf"],
    "resolved": ["etc/systemd/resolved.conf.d/10-kuwai-no-llmnr.conf"],
    "initramfs": ["etc/mkinitcpio.conf.d/90-kuwai-kms.conf"],
    "sleep-stats": ["usr/lib/systemd/system-sleep/kuwai-sleep-stats"],
    "nvidia-rtd3": ["etc/modprobe.d/90-kuwai-nvidia-rtd3.conf", "etc/udev/rules.d/80-kuwai-nvidia-pm.rules",
                    "usr/local/lib/kuwai/nvidia-rtd3-rebind", "etc/systemd/system/kuwai-nvidia-rtd3.service"],
    "cpuidle": ["etc/tmpfiles.d/kuwai-cpuidle.conf"],
    "nvme": ["etc/udev/rules.d/60-kuwai-nvme-apst.rules"],
    "session": ["etc/systemd/user/session.slice.d/10-kuwai.conf", "etc/systemd/user/app-batch.slice.d/10-kuwai.conf",
                "etc/systemd/user/app-t3code.slice.d/10-kuwai.conf", "etc/systemd/user/voxtype.service.d/10-kuwai-session.conf",
                "etc/systemd/system/session-.scope.d/10-kuwai.conf", "etc/systemd/system/user-.slice.d/10-kuwai.conf",
                "etc/systemd/system/user@.service.d/10-kuwai-memory.conf"],
    "audio-rt": ["etc/pipewire/client.conf.d/50-kuwai-rtkit.conf", "etc/pipewire/jack.conf.d/50-kuwai-rtkit.conf"],
    "wifi-latency": ["etc/NetworkManager/conf.d/60-kuwai-wifi-powersave.conf"],
    "shutdown": ["etc/systemd/system.conf.d/10-kuwai-shutdown.conf", "etc/systemd/user.conf.d/10-kuwai-shutdown.conf"],
    "journal": ["etc/systemd/journald.conf.d/10-kuwai-size.conf"],
}
OPTIONAL = {
    "zswap": ["etc/systemd/zram-generator.conf.d/95-kuwai-zswap.conf", "etc/tmpfiles.d/kuwai-zswap.conf", "etc/sysctl.d/95-kuwai-zswap.conf",
              "usr/local/lib/kuwai/swappiness", "etc/systemd/system/kuwai-swappiness.service"],
    "hibernate": ["etc/systemd/sleep.conf.d/20-kuwai-hibernate.conf", "etc/systemd/logind.conf.d/30-kuwai-sleep.conf"],
    "session-noswap": ["etc/systemd/user/session.slice.d/20-kuwai-noswap.conf", "etc/systemd/user/kuwai-shell.service.d/20-kuwai-noswap.conf"],
    "agent-limits": ["etc/systemd/user/app-t3code.slice.d/20-kuwai-limits.conf", "etc/systemd/user/app-batch.slice.d/20-kuwai-limits.conf"],
    "battery-limit": ["usr/local/lib/kuwai/battery-limit", "etc/systemd/system/kuwai-battery-limit.service"],
}
RAM_KB = 24296148


def machine(tmp_path, *, zram=True, oomd=True, nm=True, pipewire=True, swap_kb=14884860):
    fake = tmp_path / "root"
    (fake / "etc").mkdir(parents=True)
    (fake / "proc").mkdir()
    (fake / "proc/meminfo").write_text(f"MemTotal:       {RAM_KB} kB\nMemFree:         1000 kB\n")
    (fake / "proc/swaps").write_text("Filename\tType\tSize\tUsed\tPriority\n/dev/zram0 partition\t12148220\t0\t100\n"
                                     f"/dev/nvme1n1p7 partition\t{swap_kb}\t0\t-1\n")
    for d in ("proc/driver/nvidia/gpus/0000:01:00.0", "sys/class/nvme/nvme0", "sys/module/zswap", "sys/devices/system/cpu/cpuidle", "sys/kernel/mm/lru_gen", "sys/power"):
        (fake / d).mkdir(parents=True)
    (fake / "sys/devices/system/cpu/cpuidle/available_governors").write_text("ladder menu teo\n")
    (fake / "sys/kernel/mm/lru_gen/min_ttl_ms").write_text("0\n")
    (fake / "sys/power/disk").write_text("[platform] shutdown reboot suspend\n")
    (fake / "etc/mkinitcpio.conf").write_text("MODULES=(i915 nvidia nvidia_modeset nvidia_uvm nvidia_drm)\nHOOKS=(base systemd autodetect kms block)\n")
    present = ["usr/lib/systemd/systemd-resolved", "usr/lib/power-profiles-daemon", "usr/bin/thermald"]
    if zram:
        present.append("usr/lib/systemd/system-generators/zram-generator")
    if oomd:
        present.append("usr/lib/systemd/systemd-oomd")
    if nm:
        present.append("usr/lib/systemd/system/NetworkManager-wait-online.service")
        present.append("usr/bin/NetworkManager")
    if pipewire:
        present.append("usr/bin/pipewire")
    for rel in present:
        (fake / rel).parent.mkdir(parents=True, exist_ok=True)
        (fake / rel).write_text("")
    return fake


def run(fake, *args):
    env = {"PATH": os.environ["PATH"], "HOME": str(fake.parent)}
    return subprocess.run([str(INSTALL), "--root", str(fake), *args], env=env, capture_output=True, text=True, timeout=60)


def manifest(fake, folders=False):
    path = fake / "var/lib/kuwai/tune/installed"
    rows = path.read_text().splitlines() if path.exists() else []
    return [row for row in rows if row.startswith("dir ") == folders]


def test_installs_every_part_into_the_fake_root_and_runs_nothing_there(tmp_path):
    fake = machine(tmp_path)
    done = run(fake)
    assert done.returncode == 0, done.stderr + done.stdout
    for rels in FILES.values():
        for rel in rels:
            dest = fake / rel
            assert dest.read_bytes() == (TUNE / rel).read_bytes(), rel
            want = "0o755" if "system-sleep" in rel or "usr/local/lib" in rel else "0o644"
            assert oct(dest.stat().st_mode & 0o777) == want, rel
    for line in ("not run under --root: mkinitcpio -P", "not run under --root: systemctl mask NetworkManager-wait-online.service"):
        assert line in done.stdout
    rows = manifest(fake)
    for rels in FILES.values():
        for rel in rels:
            digest = hashlib.sha256((TUNE / rel).read_bytes()).hexdigest()
            assert f"file {rel} {digest}" in rows
    assert "mask NetworkManager-wait-online.service" in rows
    options = (fake / FILES["nvidia-rtd3"][0]).read_text()
    assert "PreserveVideoMemoryAllocations" not in options and "UseKernelSuspendNotifiers" not in options
    assert not any(re.search(r"nvidia-(suspend|resume|hibernate)", row) for row in rows)
    tuning = (fake / FILES["sysctl"][0]).read_text()
    assert "vm.watermark_scale_factor = 125" in tuning.splitlines()
    assert "vm.percpu_pagelist_high_fraction" not in tuning
    for line in ("disable auto-cpufreq.service", "unmask power-profiles-daemon.service", "enable power-profiles-daemon.service",
                 "enable thermald.service", "enable kuwai-nvidia-rtd3.service"):
        assert line in rows, line
    assert "skipped zswap: the disk swap is smaller than RAM" in done.stdout, "this laptop: 14.2 GiB of swap for 23 GiB of RAM"
    for rels in OPTIONAL.values():
        for rel in rels:
            assert not (fake / rel).exists(), "zswap needs room and hibernate is only ever asked for"
    again = run(fake)
    assert again.returncode == 0 and manifest(fake) == rows, "a second run records nothing twice"


def test_list_names_each_part_whether_it_applies_and_whether_it_is_installed(tmp_path):
    fake = machine(tmp_path, zram=False)
    before = run(fake, "--list")
    assert before.returncode == 0, before.stderr
    table = {line.split()[0]: line for line in before.stdout.splitlines()}
    assert list(table) == PARTS
    assert "not here" in table["zram"] and "applies" in table["sysctl"]
    assert "opt-in" in table["hibernate"] and "not here" in table["zswap"]
    run(fake, "--only", "sysctl,wait-online")
    after = {line.split()[0]: line for line in run(fake, "--list").stdout.splitlines()}
    assert after["sysctl"].endswith("installed") and after["wait-online"].endswith("installed")
    assert after["thp"].endswith("-")
    run(fake, "--only", "power")
    assert {l.split()[0]: l for l in run(fake, "--list").stdout.splitlines()}["power"].endswith("installed")


def test_a_part_whose_software_is_missing_is_skipped_and_says_so(tmp_path):
    fake = machine(tmp_path, zram=False, oomd=False, nm=False, pipewire=False)
    done = run(fake)
    assert done.returncode == 0, done.stderr
    for part in ("zram", "oomd", "wait-online", "audio-rt", "wifi-latency"):
        assert f"skipped {part}: not on this machine" in done.stdout
        for rel in FILES.get(part, []):
            assert not (fake / rel).exists()
    assert "mask NetworkManager-wait-online.service" not in manifest(fake)


def test_only_and_skip_choose_parts_and_an_unknown_name_is_refused(tmp_path):
    fake = machine(tmp_path)
    assert run(fake, "--only", "thp,logind").returncode == 0
    assert (fake / FILES["thp"][0]).exists() and (fake / FILES["logind"][0]).exists()
    assert not (fake / FILES["sysctl"][0]).exists()
    fake2 = machine(tmp_path / "two")
    assert run(fake2, "--skip", "initramfs").returncode == 0
    assert not (fake2 / FILES["initramfs"][0]).exists() and (fake2 / FILES["sysctl"][0]).exists()
    bad = run(fake, "--only", "turbo")
    assert bad.returncode == 2 and "no part called turbo" in bad.stderr


def test_dry_run_changes_nothing(tmp_path):
    fake = machine(tmp_path)
    done = run(fake, "--dry-run")
    assert done.returncode == 0, done.stderr
    assert "would: install" in done.stdout
    assert not (fake / "var").exists() and not (fake / FILES["sysctl"][0]).exists()


def test_undo_removes_what_it_installed_and_leaves_a_file_changed_since(tmp_path):
    fake = machine(tmp_path)
    assert run(fake).returncode == 0
    edited = fake / FILES["logind"][0]
    edited.write_text("[Login]\nInhibitDelayMaxSec=30\n")
    done = run(fake, "--undo")
    assert done.returncode == 0, done.stderr
    assert edited.exists() and f"left /{FILES['logind'][0]}" in done.stdout
    for part, rels in FILES.items():
        if part != "logind":
            for rel in rels:
                assert not (fake / rel).exists(), rel
    assert "not run under --root: systemctl unmask NetworkManager-wait-online.service" in done.stdout
    for line in ("systemctl disable --now power-profiles-daemon.service", "systemctl mask power-profiles-daemon.service",
                 "systemctl enable --now auto-cpufreq.service", "systemctl disable --now kuwai-nvidia-rtd3.service"):
        assert "not run under --root: " + line in done.stdout, line
    assert manifest(fake) == [m for m in manifest(fake) if m.startswith(f"file {FILES['logind'][0]} ")]
    assert len(manifest(fake)) == 1


def test_undo_takes_the_folders_it_made_and_no_others(tmp_path):
    fake = machine(tmp_path)
    (fake / "etc/systemd/oomd.conf.d").mkdir(parents=True)
    before = {p.relative_to(fake) for p in fake.rglob("*")}
    assert run(fake).returncode == 0
    made = manifest(fake, folders=True)
    assert "dir etc/systemd/logind.conf.d" in made and "dir etc/systemd/oomd.conf.d" not in made
    theirs = fake / "etc/systemd/logind.conf.d/theirs.conf"
    theirs.write_text("[Login]\n")
    assert run(fake, "--undo").returncode == 0
    left = {p.relative_to(fake) for p in fake.rglob("*")} - before
    assert left - {Path("var"), Path("var/lib"), Path("var/lib/kuwai")} == {
        theirs.relative_to(fake), theirs.parent.relative_to(fake)}


def test_undoing_one_part_leaves_the_other_parts_their_folders(tmp_path):
    fake = machine(tmp_path)
    assert run(fake).returncode == 0
    assert run(fake, "--only", "logind", "--undo").returncode == 0
    assert "dir etc/systemd/logind.conf.d" not in manifest(fake, folders=True)
    assert "dir etc/systemd/user.conf.d" in manifest(fake, folders=True)
    assert run(fake, "--undo").returncode == 0
    assert not (fake / "etc/systemd/user.conf.d").exists()


def test_without_root_or_dry_run_it_asks_for_sudo():
    if os.geteuid() == 0:
        pytest.skip("running as root")
    done = subprocess.run([str(INSTALL)], capture_output=True, text=True, timeout=30)
    assert done.returncode == 1 and "sudo" in done.stderr


def test_the_installer_refuses_links_among_its_files(tmp_path):
    import shutil

    copy = tmp_path / "system/tune"
    shutil.copytree(TUNE, copy, symlinks=True)
    shutil.copy(ROOT / "system/release.sh", tmp_path / "system/release.sh")
    (copy / "etc/sysctl.d/evil.conf").symlink_to("/etc/shadow")
    fake = machine(tmp_path)
    done = subprocess.run([str(copy / "install"), "--root", str(fake)], capture_output=True, text=True, timeout=30)
    assert done.returncode == 1 and "refused: links or special files" in done.stderr


def kms(tmp_path, modules, devices, hooks="base systemd autodetect microcode modconf kms keyboard block filesystems fsck"):
    pci = tmp_path / "pci"
    drivers = tmp_path / "drivers"
    for n, (cls, vendor, driver) in enumerate(devices):
        d = pci / f"0000:0{n}:00.0"
        d.mkdir(parents=True)
        if cls is None:
            continue
        (d / "class").write_text(cls + "\n")
        (d / "vendor").write_text(vendor + "\n")
        if driver:
            (drivers / driver).mkdir(parents=True, exist_ok=True)
            (d / "driver").symlink_to(drivers / driver)
    script = f'MODULES=({modules}); HOOKS=({hooks}); . "$1"; echo "${{HOOKS[*]}}"; compgen -v | grep -c "^_kuwai" || true'
    out = subprocess.run(["bash", "-c", script, "bash", str(KMS)], env={"PATH": os.environ["PATH"], "KUWAI_PCI_DEVICES_PATH": str(pci)}, capture_output=True, text=True, timeout=30)
    assert out.returncode == 0, out.stderr
    hooks_out, leaked = out.stdout.splitlines()
    assert leaked == "0", "the drop-in leaves no variables behind in mkinitcpio"
    return hooks_out.split()


NV = ("0x030000", "0x10de", "nvidia")
INTEL = ("0x030000", "0x8086", "i915")
AUDIO = ("0x040300", "0x10de", "snd_hda_intel")


def test_kms_goes_on_this_lenovo_where_i915_and_nvidia_drm_are_both_early_loaded(tmp_path):
    hooks = kms(tmp_path, "i915 nvidia nvidia_modeset nvidia_uvm nvidia_drm", [INTEL, NV, AUDIO])
    assert "kms" not in hooks and hooks[:3] == ["base", "systemd", "autodetect"]


def test_kms_goes_when_nvidia_drives_every_display_and_its_driver_is_early_loaded(tmp_path):
    assert "kms" not in kms(tmp_path, "nvidia nvidia_modeset nvidia_uvm nvidia_drm", [NV])


def test_kms_stays_when_the_other_gpus_driver_is_not_early_loaded(tmp_path):
    assert "kms" in kms(tmp_path, "nvidia nvidia_modeset nvidia_uvm nvidia_drm", [INTEL, NV])


def test_an_optional_module_still_counts_as_early_loaded(tmp_path):
    assert "kms" not in kms(tmp_path, "i915? nvidia nvidia_drm?", [INTEL, NV])


def test_kms_stays_without_nvidia_drm_an_unbound_gpu_or_an_unreadable_device(tmp_path):
    assert "kms" in kms(tmp_path / "a", "i915", [INTEL, NV])
    assert "kms" in kms(tmp_path / "b", "i915 nvidia_drm", [("0x030000", "0x8086", None), NV])
    assert "kms" in kms(tmp_path / "c", "i915 nvidia_drm", [INTEL, NV, (None, None, None)])
    assert "kms" in kms(tmp_path / "d", "i915 nvidia_drm", [INTEL, NV, ("0x030000", "0x1002", "amdgpu")])


def battery(sysfs, now, full=56810000, ac=False, mem_sleep="s2idle [deep]"):
    bat = sysfs / "class/power_supply/BAT1"
    acad = sysfs / "class/power_supply/ACAD"
    mouse = sysfs / "class/power_supply/hidpp_battery_0"
    for d in (bat, acad, mouse):
        d.mkdir(parents=True, exist_ok=True)
    (bat / "type").write_text("Battery\n")
    (bat / "energy_now").write_text(f"{now}\n")
    (bat / "energy_full").write_text(f"{full}\n")
    (mouse / "type").write_text("Battery\n")
    (mouse / "scope").write_text("Device\n")
    (mouse / "energy_now").write_text("1\n")
    (mouse / "energy_full").write_text("9\n")
    (acad / "type").write_text("Mains\n")
    (acad / "online").write_text("1\n" if ac else "0\n")
    (sysfs / "power").mkdir(exist_ok=True)
    (sysfs / "power/mem_sleep").write_text(mem_sleep + "\n")


def stats(tmp_path, phase, uptime, kind="suspend"):
    proc = tmp_path / "proc"
    proc.mkdir(exist_ok=True)
    (proc / "uptime").write_text(f"{uptime:.2f} 1.00\n")
    env = {
        "PATH": os.environ["PATH"],
        "KUWAI_SLEEP_SYSFS": str(tmp_path / "sys"),
        "KUWAI_SLEEP_PROC": str(proc),
        "KUWAI_SLEEP_RUN": str(tmp_path / "run"),
        "KUWAI_SLEEP_STATE": str(tmp_path / "state"),
        "SYSTEMD_SLEEP_ACTION": kind,
    }
    done = subprocess.run([str(STATS), phase, kind], env=env, capture_output=True, text=True, timeout=30)
    assert done.returncode == 0, done.stderr
    return tmp_path / "state/sleep-history.tsv"


def rows(history):
    lines = history.read_text().splitlines()
    head = lines[0].split("\t")
    return [dict(zip(head, line.split("\t"))) for line in lines[1:]]


def test_a_night_of_deep_sleep_on_battery_is_recorded_with_its_drain(tmp_path):
    sysfs = tmp_path / "sys"
    battery(sysfs, now=40000000)
    stats(tmp_path, "pre", 1000.0)
    battery(sysfs, now=37120000)
    history = stats(tmp_path, "post", 1000.0 + 8 * 3600)
    [row] = rows(history)
    assert row["mode"] == "deep" and row["seconds"] == str(8 * 3600) and row["on_ac"] == "0"
    assert row["battery_pct"] == "5.07" and row["battery_wh"] == "2.880"
    assert row["pct_per_hour"] == "0.63" and row["watts"] == "0.36"
    assert row["s0ix_pct"] == "-"
    assert not (tmp_path / "run/pre").exists()
    assert oct(history.stat().st_mode & 0o777) == "0o644"


def test_s2idle_records_how_long_the_package_reached_its_deepest_idle(tmp_path):
    sysfs = tmp_path / "sys"
    battery(sysfs, now=40000000, mem_sleep="[s2idle] deep")
    idle = sysfs / "devices/system/cpu/cpuidle"
    idle.mkdir(parents=True)
    (idle / "low_power_idle_system_residency_us").write_text("1000\n")
    stats(tmp_path, "pre", 50.0)
    battery(sysfs, now=39000000, mem_sleep="[s2idle] deep")
    (idle / "low_power_idle_system_residency_us").write_text(f"{1000 + 900 * 1000000}\n")
    [row] = rows(stats(tmp_path, "post", 50.0 + 1000))
    assert row["mode"] == "s2idle" and row["s0ix_pct"] == "90"


def test_on_the_charger_or_a_short_nap_no_rate_is_claimed(tmp_path):
    sysfs = tmp_path / "sys"
    battery(sysfs, now=40000000, ac=True)
    stats(tmp_path, "pre", 10.0)
    battery(sysfs, now=41000000, ac=True)
    history = stats(tmp_path, "post", 10.0 + 4000)
    battery(sysfs, now=40000000)
    stats(tmp_path, "pre", 5000.0)
    battery(sysfs, now=39990000)
    stats(tmp_path, "post", 5060.0)
    charged, nap = rows(history)
    assert charged["on_ac"] == "1" and charged["battery_pct"] == "-" and charged["watts"] == "-"
    assert nap["on_ac"] == "0" and nap["battery_wh"] == "0.010" and nap["pct_per_hour"] == "-"


def test_hibernate_is_named_and_the_history_keeps_the_last_200(tmp_path):
    sysfs = tmp_path / "sys"
    battery(sysfs, now=40000000)
    state = tmp_path / "state"
    state.mkdir()
    old = "".join(f"{n}\tdeep\t1\t0\t-\t-\t-\t-\t-\n" for n in range(300))
    (state / "sleep-history.tsv").write_text("when\tmode\tseconds\ton_ac\tbattery_pct\tbattery_wh\tpct_per_hour\twatts\ts0ix_pct\n" + old)
    stats(tmp_path, "pre", 100.0, kind="hibernate")
    all_rows = rows(stats(tmp_path, "post", 400.0, kind="hibernate"))
    assert len(all_rows) == 200 and all_rows[-1]["mode"] == "hibernate" and all_rows[0]["when"] == "101"


def test_a_linked_state_folder_or_no_battery_writes_nothing(tmp_path):
    sysfs = tmp_path / "sys"
    battery(sysfs, now=40000000)
    target = tmp_path / "elsewhere"
    target.mkdir()
    (tmp_path / "state").symlink_to(target)
    stats(tmp_path, "pre", 100.0)
    battery(sysfs, now=39000000)
    stats(tmp_path, "post", 4000.0)
    assert list(target.iterdir()) == []
    desk = tmp_path / "desk"
    (desk / "sys/class/power_supply").mkdir(parents=True)
    stats(desk, "pre", 1.0)
    stats(desk, "post", 900.0)
    assert not (desk / "run/pre").exists() and not (desk / "state").exists()


def test_charge_battery_falls_back_to_voltage_now_when_design_voltage_is_missing(tmp_path):
    sysfs = tmp_path / "sys"
    bat = sysfs / "class/power_supply/BAT0"
    acad = sysfs / "class/power_supply/ACAD"
    bat.mkdir(parents=True)
    acad.mkdir(parents=True)
    (bat / "type").write_text("Battery\n")
    (bat / "charge_now").write_text("4000000\n")
    (bat / "charge_full").write_text("5000000\n")
    (bat / "voltage_now").write_text("12000000\n")
    (acad / "type").write_text("Mains\n")
    (acad / "online").write_text("0\n")
    (sysfs / "power").mkdir(exist_ok=True)
    (sysfs / "power/mem_sleep").write_text("s2idle [deep]\n")
    stats(tmp_path, "pre", 100.0)
    (bat / "charge_now").write_text("3900000\n")
    (bat / "voltage_now").write_text("11500000\n")
    [row] = rows(stats(tmp_path, "post", 100.0 + 3600))
    assert row["battery_wh"] == "1.200" and row["watts"] == "1.20"


def test_the_drop_ins_parse_and_name_only_keys_their_programs_read():
    sysctl = (TUNE / "etc/sysctl.d/90-kuwai-power.conf").read_text()
    keys = [line.split("=")[0].strip().lstrip("-") for line in sysctl.splitlines() if line and not line.startswith("#")]
    assert keys == [
        "vm.dirty_background_bytes", "vm.dirty_bytes", "vm.dirty_writeback_centisecs", "vm.stat_interval",
        "vm.watermark_boost_factor", "vm.watermark_scale_factor",
        "kernel.nmi_watchdog", "kernel.split_lock_mitigate",
        "fs.inotify.max_user_watches", "fs.inotify.max_user_instances",
        "net.core.default_qdisc", "net.ipv4.tcp_congestion_control",
        "net.ipv4.tcp_slow_start_after_idle", "net.ipv4.tcp_notsent_lowat",
        "net.ipv4.tcp_mtu_probing", "net.ipv4.tcp_fastopen",
        "net.core.rmem_max", "net.core.wmem_max", "net.ipv4.tcp_wmem",
        "net.ipv4.conf.all.arp_ignore", "net.ipv4.conf.default.arp_ignore",
        "net.ipv4.conf.all.arp_announce", "net.ipv4.conf.default.arp_announce",
    ]
    zswap_sysctl = (TUNE / "etc/sysctl.d/95-kuwai-zswap.conf").read_text()
    zkeys = [line.split("=")[0].strip().lstrip("-") for line in zswap_sysctl.splitlines() if line and not line.startswith("#")]
    assert zkeys == ["vm.swappiness", "vm.page-cluster"]
    in_container = Path("/.dockerenv").exists() or bool(os.environ.get("CI"))
    for key in keys + zkeys:
        if not Path("/proc/sys", *key.split(".")).exists():
            if in_container and key.startswith("net.core."):
                continue
            pytest.fail(f"{key} isn't a sysctl on this kernel")
    sections = {
        "etc/systemd/zram-generator.conf.d/90-kuwai.conf": ("zram0", {"zram-size", "compression-algorithm", "swap-priority"}),
        "etc/systemd/oomd.conf.d/10-kuwai.conf": ("OOM", {"DefaultMemoryPressureLimit", "DefaultMemoryPressureDurationSec"}),
        "etc/systemd/user/app.slice.d/10-kuwai-oomd.conf": ("Slice", {"ManagedOOMMemoryPressure"}),
        "etc/systemd/logind.conf.d/20-kuwai-inhibit-delay.conf": ("Login", {"InhibitDelayMaxSec"}),
        "etc/systemd/resolved.conf.d/10-kuwai-no-llmnr.conf": ("Resolve", {"LLMNR", "MulticastDNS", "DNSOverTLS"}),
        "etc/NetworkManager/conf.d/60-kuwai-wifi-powersave.conf": ("connection", {"wifi.powersave"}),
        "etc/systemd/system.conf.d/10-kuwai-shutdown.conf": ("Manager", {"DefaultTimeoutStopSec"}),
        "etc/systemd/user.conf.d/10-kuwai-shutdown.conf": ("Manager", {"DefaultTimeoutStopSec"}),
        "etc/systemd/journald.conf.d/10-kuwai-size.conf": ("Journal", {"SystemMaxUse", "RateLimitIntervalSec", "RateLimitBurst"}),
    }
    for rel, (section, names) in sections.items():
        ini = configparser.ConfigParser(interpolation=None)
        ini.optionxform = str
        ini.read_string((TUNE / rel).read_text())
        assert ini.sections() == [section] and set(ini[section]) == names, rel
    thp = (TUNE / "etc/tmpfiles.d/kuwai-thp.conf").read_text()
    lines = [line for line in thp.splitlines() if line and not line.startswith("#")]
    assert len(lines) == 3
    assert all(re.fullmatch(r"w! /sys/kernel/mm/transparent_hugepage/\S+ - - - - \S+", line) for line in lines)
    assert any("/defrag " in line and line.endswith(" madvise") for line in lines)


def test_the_apps_kuwai_opens_land_in_the_slice_oomd_may_act_on():
    apps = (ROOT / "shell/services/Apps.qml").read_text()
    assert '"--slice=app.slice"' in apps


def test_sleepguard_still_reads_the_window_from_logind():
    assert "InhibitDelayMaxUSec" in (ROOT / "bin/kuwai-sleepguard").read_text()


def test_zswap_replaces_zram_once_the_disk_swap_holds_ram(tmp_path):
    fake = machine(tmp_path, swap_kb=RAM_KB + 1024)
    assert run(fake, "--only", "zram").returncode == 0
    assert (fake / FILES["zram"][0]).exists()
    done = run(fake)
    assert done.returncode == 0, done.stderr
    assert "skipped zram: zswap replaces it" in done.stdout
    assert not (fake / FILES["zram"][0]).exists(), "kuwai's larger zram goes: one swap layer"
    for rel in OPTIONAL["zswap"]:
        assert (fake / rel).exists(), rel
    zg = configparser.ConfigParser(interpolation=None)
    zg.read_string((TUNE / OPTIONAL["zswap"][0]).read_text())
    assert zg["zram0"]["zram-size"] == "0"
    assert "enable kuwai-swappiness.service" in manifest(fake)
    assert "not run under --root: systemctl restart kuwai-swappiness.service" in done.stdout
    assert oct((fake / "usr/local/lib/kuwai/swappiness").stat().st_mode & 0o777) == "0o755"
    assert run(fake, "--undo", "--only", "zswap").returncode == 0
    assert not (fake / "etc/systemd/system/kuwai-swappiness.service").exists()
    assert "enable kuwai-swappiness.service" not in manifest(fake)
    assert not any(l.startswith("file " + FILES["zram"][0]) for l in manifest(fake))


def test_hibernate_is_opt_in_and_needs_room(tmp_path):
    small = machine(tmp_path / "small")
    done = run(small, "--only", "hibernate")
    assert "skipped hibernate: the disk swap is smaller than RAM" in done.stdout
    roomy = machine(tmp_path / "roomy", swap_kb=RAM_KB * 2)
    assert run(roomy).returncode == 0
    assert not (roomy / OPTIONAL["hibernate"][0]).exists(), "never part of a plain install"
    assert run(roomy, "--only", "hibernate").returncode == 0
    sleep = configparser.ConfigParser(interpolation=None)
    sleep.optionxform = str
    sleep.read_string((roomy / OPTIONAL["hibernate"][0]).read_text())
    assert dict(sleep["Sleep"]) == {"HibernateDelaySec": "60min", "HibernateOnACPower": "no"}
    login = configparser.ConfigParser(interpolation=None)
    login.optionxform = str
    login.read_string((roomy / OPTIONAL["hibernate"][1]).read_text())
    assert login["Login"]["SleepOperation"].split() == ["suspend-then-hibernate", "suspend"], "a refused hibernation still sleeps"
    assert login["Login"]["HandleLidSwitch"] == "sleep"
    assert run(roomy, "--undo", "--only", "hibernate").returncode == 0
    assert not (roomy / OPTIONAL["hibernate"][0]).exists()


def test_the_session_drop_ins_protect_hyprland_the_shell_and_dictation():
    def ini(rel):
        c = configparser.ConfigParser(interpolation=None)
        c.optionxform = str
        c.read_string((TUNE / rel).read_text())
        return c
    assert dict(ini("etc/systemd/user/session.slice.d/10-kuwai.conf")["Slice"]) == {"MemoryLow": "1024M", "CPUWeight": "500"}
    assert dict(ini("etc/systemd/user/app-batch.slice.d/10-kuwai.conf")["Slice"]) == {
        "CPUWeight": "20", "IOWeight": "20", "ManagedOOMMemoryPressure": "kill",
    }
    assert ini("etc/systemd/user/voxtype.service.d/10-kuwai-session.conf")["Service"]["Slice"] == "session.slice"
    assert dict(ini("etc/systemd/system/session-.scope.d/10-kuwai.conf")["Scope"]) == {"MemoryLow": "1024M", "CPUWeight": "500"}
    assert ini("etc/systemd/system/user-.slice.d/10-kuwai.conf")["Slice"]["MemoryLow"] == "2048M"
    assert ini("etc/systemd/system/user@.service.d/10-kuwai-memory.conf")["Service"]["MemoryLow"] == "1024M"
    for rel in FILES["session"]:
        assert "MemorySwapMax" not in (TUNE / rel).read_text().split("[")[-1], "a leak in the session would pin RAM"
    unit = ini("etc/systemd/system/kuwai-nvidia-rtd3.service")
    before = unit["Unit"]["Before"].split()
    for u in ("greetd.service", "display-manager.service", "nvidia-powerd.service", "supergfxd.service"):
        assert u in before, u
    assert unit["Service"]["ExecStart"] == "/usr/local/lib/kuwai/nvidia-rtd3-rebind"
    assert "NVreg_DynamicPowerManagement=0x02" in (TUNE / "etc/modprobe.d/90-kuwai-nvidia-rtd3.conf").read_text()


def rtd3(tmp_path, status, *, holder=False, rmmod_fails=False, after="Enabled (fine-grained)"):
    proc, sysd, run_dir, bin_dir = tmp_path / "proc", tmp_path / "sys", tmp_path / "run", tmp_path / "bin"
    gpu = proc / "driver/nvidia/gpus/0000:01:00.0"
    gpu.mkdir(parents=True)
    (gpu / "power").write_text(f"Runtime D3 status:          {status}\nVideo Memory:               Active\n")
    for m in ("nvidia_drm", "nvidia_modeset", "nvidia_uvm"):
        (sysd / "module" / m).mkdir(parents=True)
    drv = sysd / "bus/pci/drivers/nvidia"
    drv.mkdir(parents=True)
    fd = proc / "4242/fd"
    fd.mkdir(parents=True)
    if holder:
        (fd / "7").symlink_to("/dev/nvidiactl")
    bin_dir.mkdir()
    log = tmp_path / "calls"
    (bin_dir / "modprobe").write_text(f"""#!/bin/sh
echo "modprobe $*" >> {log}
[ "$1" = -r ] && [ {1 if rmmod_fails else 0} = 1 ] && exit 1
[ "$1" = nvidia_drm ] && printf 'Runtime D3 status:          {after}\\n' > {gpu / "power"}
exit 0
""")
    (bin_dir / "systemctl").write_text(f'#!/bin/sh\necho "systemctl $*" >> {log}\n')
    for b in ("modprobe", "systemctl"):
        (bin_dir / b).chmod(0o755)
    (drv / "bind").write_text("")
    env = {"PATH": os.environ["PATH"], "KUWAI_RTD3_PATH": f"{bin_dir}:{os.environ['PATH']}", "KUWAI_RTD3_PROC": str(proc),
           "KUWAI_RTD3_SYS": str(sysd), "KUWAI_RTD3_RUN": str(run_dir), "KUWAI_RTD3_TIMEOUT": "5"}
    out = subprocess.run([str(REBIND)], env=env, capture_output=True, text=True, timeout=30)
    calls = log.read_text().splitlines() if log.exists() else []
    state = (run_dir / "nvidia-rtd3").read_text().strip() if (run_dir / "nvidia-rtd3").exists() else ""
    return out, calls, state, drv


def test_rtd3_already_on_touches_nothing(tmp_path):
    out, calls, state, drv = rtd3(tmp_path, "Enabled (fine-grained)")
    assert out.returncode == 0 and state == "on"
    assert not any(c.startswith("modprobe") for c in calls)
    assert (drv / "bind").read_text() == ""


def test_rtd3_off_is_reprobed_from_a_process_and_its_modules_come_back(tmp_path):
    out, calls, state, drv = rtd3(tmp_path, "Disabled by default")
    assert out.returncode == 0, out.stderr
    assert state == "on", out.stdout
    assert calls[0] == "modprobe -r nvidia_drm nvidia_modeset nvidia_uvm"
    assert "modprobe nvidia_uvm" in calls and "modprobe nvidia_drm" in calls
    assert (drv / "unbind").read_text() == "0000:01:00.0" and (drv / "bind").read_text() == "0000:01:00.0"
    assert "systemctl try-restart nvidia-powerd.service" in calls


def test_rtd3_leaves_a_gpu_in_use_alone(tmp_path):
    out, calls, state, drv = rtd3(tmp_path, "Disabled by default", holder=True)
    assert out.returncode == 0 and state == "busy"
    assert not any(c.startswith("modprobe") for c in calls)
    assert not (drv / "unbind").exists()


def test_rtd3_puts_the_modules_back_when_they_will_not_unload(tmp_path):
    out, calls, state, drv = rtd3(tmp_path, "Not supported", rmmod_fails=True)
    assert out.returncode == 0 and state == "busy"
    assert not (drv / "unbind").exists(), "never unbind a GPU whose display driver is still loaded"


def test_rtd3_says_so_when_the_reprobe_does_not_help(tmp_path):
    out, calls, state, drv = rtd3(tmp_path, "Not supported", after="Not supported")
    assert out.returncode == 0 and state == "failed"


def test_updated_tuning_replaces_its_receipt_and_remains_undoable(tmp_path, monkeypatch):
    import shutil

    copy = tmp_path / "tune"
    shutil.copytree(TUNE, copy)
    monkeypatch.setitem(globals(), "INSTALL", copy / "install")
    fake = machine(tmp_path)
    rel = FILES["sysctl"][0]
    other = FILES["sysctl"][1]
    assert run(fake, "--only", "sysctl").returncode == 0
    source = copy / rel
    source.write_text(source.read_text() + "\n# revision two\n")
    assert run(fake, "--only", "sysctl").returncode == 0
    assert set(manifest(fake)) == {
        f"file {rel} {hashlib.sha256(source.read_bytes()).hexdigest()}",
        f"file {other} {hashlib.sha256((copy / other).read_bytes()).hexdigest()}",
    }
    assert run(fake, "--only", "sysctl", "--undo").returncode == 0
    assert not (fake / rel).exists() and not (fake / other).exists()
    assert not manifest(fake)


@pytest.mark.parametrize("admin_edit", [False, True])
def test_undo_migrates_legacy_duplicates_using_the_latest_record(tmp_path, admin_edit):
    fake = machine(tmp_path)
    rel = FILES["sysctl"][0]
    assert run(fake, "--only", "sysctl").returncode == 0
    previous = (fake / rel).read_bytes()
    latest = previous + b"\n# revision two\n"
    digest = hashlib.sha256(latest).hexdigest()
    receipt = fake / "var/lib/kuwai/tune/installed"
    with receipt.open("a") as stream:
        stream.write(f"file {rel} {digest}\n")
    (fake / rel).write_bytes(previous + b"\n# the admin's own line\n" if admin_edit else latest)
    assert run(fake, "--only", "sysctl", "--undo").returncode == 0
    assert (fake / rel).exists() == admin_edit
    assert manifest(fake) == ([f"file {rel} {digest}"] if admin_edit else [])


@pytest.mark.parametrize("published", [False, True])
def test_undo_recovers_an_interrupted_file_publication(tmp_path, published):
    fake = machine(tmp_path)
    rel = FILES["sysctl"][0]
    assert run(fake, "--only", "sysctl").returncode == 0
    updated = (fake / rel).read_bytes() + b"\n# next version\n"
    digest = hashlib.sha256(updated).hexdigest()
    with (fake / "var/lib/kuwai/tune/installed").open("a") as stream:
        stream.write(f"pending {rel} {digest}\n")
    if published:
        (fake / rel).write_bytes(updated)
    assert run(fake, "--only", "sysctl", "--undo").returncode == 0
    assert not (fake / rel).exists()
    assert not manifest(fake)


def test_a_reinstalled_older_version_keeps_the_record_that_matches_the_disk(tmp_path):
    fake = machine(tmp_path)
    rel = FILES["sysctl"][0]
    assert run(fake, "--only", "sysctl").returncode == 0
    first = (fake / rel).read_bytes()
    receipt = fake / "var/lib/kuwai/tune/installed"
    newer = hashlib.sha256(first + b"\n# revision two\n").hexdigest()
    with receipt.open("a") as stream:
        stream.write(f"file {rel} {newer}\n")
    assert run(fake, "--only", "sysctl", "--undo").returncode == 0
    assert not (fake / rel).exists(), "the file on disk was the first version, which kuwai installed"
    assert not manifest(fake)


SWAPPINESS = TUNE / "usr/local/lib/kuwai/swappiness"


def swappiness(tmp_path, swaps, zswap="N"):
    proc, sysd, run_dir = tmp_path / "proc", tmp_path / "sys", tmp_path / "run"
    (proc / "sys/vm").mkdir(parents=True)
    (proc / "sys/vm/swappiness").write_text("60\n")
    (proc / "swaps").write_text("Filename\tType\tSize\tUsed\tPriority\n" + "".join(f"{s}\tpartition\t100\t0\t-1\n" for s in swaps))
    (sysd / "module/zswap/parameters").mkdir(parents=True)
    (sysd / "module/zswap/parameters/enabled").write_text(zswap + "\n")
    env = {"PATH": os.environ["PATH"], "KUWAI_SWAP_PROC": str(proc), "KUWAI_SWAP_SYS": str(sysd), "KUWAI_SWAP_RUN": str(run_dir)}
    out = subprocess.run([str(SWAPPINESS)], env=env, capture_output=True, text=True, timeout=30)
    assert out.returncode == 0, out.stderr
    return (proc / "sys/vm/swappiness").read_text().strip(), (run_dir / "swappiness").read_text().strip()


def test_swappiness_follows_the_swap_layer_that_is_up(tmp_path):
    assert swappiness(tmp_path / "now", ["/dev/zram0", "/dev/nvme1n1p7", "/home/u/Depot/swapfile"], zswap="Y") == ("100", "zram 100"), \
        "before the zswap reboot zram is still up: keep the zram-era value"
    assert swappiness(tmp_path / "after", ["/dev/nvme1n1p7", "/home/u/Depot/swapfile"], zswap="Y") == ("60", "zswap 60")
    assert swappiness(tmp_path / "plain", ["/dev/nvme1n1p7"]) == ("60", "disk 60")


def test_swappiness_runs_after_every_swap_and_after_sysctl_d_and_agrees_with_it():
    unit = configparser.ConfigParser(interpolation=None)
    unit.optionxform = str
    unit.read_string((TUNE / "etc/systemd/system/kuwai-swappiness.service").read_text())
    after = unit["Unit"]["After"].split()
    assert "swap.target" in after and "systemd-sysctl.service" in after
    assert unit["Service"]["ExecStart"] == "/usr/local/lib/kuwai/swappiness"
    assert unit["Service"]["Type"] == "oneshot"
    assert unit["Install"]["WantedBy"] == "multi-user.target"
    assert "vm.swappiness = 60" in (TUNE / "etc/sysctl.d/95-kuwai-zswap.conf").read_text(), "both say 60 once zram is gone"


def size(v):
    return int(v[:-1]) * {"M": 1, "G": 1024}[v[-1]]


def test_session_noswap_is_opt_in_and_caps_what_it_keeps_out_of_swap(tmp_path):
    fake = machine(tmp_path)
    assert run(fake).returncode == 0
    for rel in OPTIONAL["session-noswap"]:
        assert not (fake / rel).exists(), "never part of a plain install"
    done = run(fake, "--only", "session-noswap")
    assert done.returncode == 0, done.stderr
    assert "systemctl --user daemon-reload" in done.stdout
    for rel in OPTIONAL["session-noswap"]:
        assert (fake / rel).read_bytes() == (TUNE / rel).read_bytes(), rel
    def ini(rel):
        c = configparser.ConfigParser(interpolation=None)
        c.optionxform = str
        c.read_string((TUNE / rel).read_text())
        return c
    slice_ = ini(OPTIONAL["session-noswap"][0])["Slice"]
    shell = ini(OPTIONAL["session-noswap"][1])["Service"]
    for section in (slice_, shell):
        assert section["MemorySwapMax"] == "0"
        assert size(section["MemoryHigh"]) < size(section["MemoryMax"]), "throttled before it is ended"
    assert size(shell["MemoryMax"]) < size(slice_["MemoryHigh"]), "the shell is ended before the slice is throttled"
    assert size(slice_["MemoryHigh"]) >= 4096, "room for the shell and dictation's model together"
    assert dict(ini(FILES["session"][0])["Slice"]) == {"MemoryLow": "1024M", "CPUWeight": "500"}, "the protection it builds on is unchanged"
    assert not any("session-.scope" in rel for rel in OPTIONAL["session-noswap"]), \
        "Hyprland's login scope still holds apps started outside kuwai-launch: no swap there would pin them too"
    assert run(fake, "--undo", "--only", "session-noswap").returncode == 0
    for rel in OPTIONAL["session-noswap"]:
        assert not (fake / rel).exists(), rel
    assert (fake / FILES["session"][0]).exists()


def test_agents_get_the_batch_weight_on_the_slice_where_they_meet_the_desktop():
    ini = configparser.ConfigParser(interpolation=None)
    ini.optionxform = str
    ini.read_string((TUNE / "etc/systemd/user/app-t3code.slice.d/10-kuwai.conf").read_text())
    batch = configparser.ConfigParser(interpolation=None)
    batch.optionxform = str
    batch.read_string((TUNE / "etc/systemd/user/app-batch.slice.d/10-kuwai.conf").read_text())
    assert ini["Slice"]["CPUWeight"] == batch["Slice"]["CPUWeight"] == "20"


def test_mglru_and_agent_limits_and_nvidia_pm_udev_install_and_undo(tmp_path):
    fake = machine(tmp_path)
    done = run(fake, "--only", "mglru,agent-limits,nvidia-rtd3")
    assert done.returncode == 0, done.stderr + done.stdout
    mglru_text = (fake / "etc/tmpfiles.d/kuwai-mglru.conf").read_text()
    assert "w! /sys/kernel/mm/lru_gen/min_ttl_ms - - - - 1000" in mglru_text
    udev_text = (fake / "etc/udev/rules.d/80-kuwai-nvidia-pm.rules").read_text()
    assert 'ATTR{vendor}=="0x10de"' in udev_text and 'ATTR{power/control}="auto"' in udev_text
    t3 = configparser.ConfigParser(interpolation=None)
    t3.optionxform = str
    t3.read_string((fake / "etc/systemd/user/app-t3code.slice.d/20-kuwai-limits.conf").read_text())
    assert t3["Slice"]["MemoryHigh"] == "70%" and t3["Slice"]["MemorySwapMax"] == "8G"
    assert t3["Slice"]["ManagedOOMMemoryPressure"] == "kill"
    assert run(fake, "--undo", "--only", "mglru,agent-limits,nvidia-rtd3").returncode == 0
    for rel in (FILES["mglru"] + OPTIONAL["agent-limits"] + FILES["nvidia-rtd3"]):
        assert not (fake / rel).exists(), rel


def test_rtd3_sets_pci_power_control_auto_when_enabled(tmp_path):
    proc, sysd, run_dir, bin_dir = tmp_path / "proc", tmp_path / "sys", tmp_path / "run", tmp_path / "bin"
    gpu = proc / "driver/nvidia/gpus/0000:01:00.0"
    gpu.mkdir(parents=True)
    (gpu / "power").write_text("Runtime D3 status:          Enabled (fine-grained)\n")
    ctrl = sysd / "bus/pci/devices/0000:01:00.0/power/control"
    ctrl.parent.mkdir(parents=True)
    ctrl.write_text("on\n")
    env = {"PATH": os.environ["PATH"], "KUWAI_RTD3_PROC": str(proc), "KUWAI_RTD3_SYS": str(sysd),
           "KUWAI_RTD3_RUN": str(run_dir), "KUWAI_RTD3_TIMEOUT": "5"}
    out = subprocess.run([str(REBIND)], env=env, capture_output=True, text=True, timeout=30)
    assert out.returncode == 0 and ctrl.read_text().strip() == "auto"


def test_battery_limit_is_opt_in_needs_a_battery_with_one_and_undoes(tmp_path):
    none = machine(tmp_path / "none")
    assert "skipped battery-limit: not on this machine" in run(none, "--only", "battery-limit").stdout
    fake = machine(tmp_path / "with")
    battery = fake / "sys/class/power_supply/BAT0"
    battery.mkdir(parents=True)
    (battery / "charge_control_end_threshold").write_text("100\n")
    assert run(fake).returncode == 0
    assert not (fake / OPTIONAL["battery-limit"][0]).exists(), "never part of a plain install"
    dry = run(fake, "--only", "battery-limit", "--dry-run")
    assert "would: install" in dry.stdout and not (fake / OPTIONAL["battery-limit"][0]).exists()
    done = run(fake, "--only", "battery-limit")
    assert done.returncode == 0, done.stderr
    script, unit = (fake / rel for rel in OPTIONAL["battery-limit"])
    assert oct(script.stat().st_mode & 0o777) == "0o755"
    assert "ExecStart=/usr/local/lib/kuwai/battery-limit\n" in unit.read_text()
    assert "enable kuwai-battery-limit.service" in manifest(fake)
    undone = run(fake, "--undo", "--only", "battery-limit")
    assert undone.returncode == 0 and "keeps its limit" in undone.stdout
    assert not script.exists() and not unit.exists()
    assert not any("battery-limit" in row for row in manifest(fake))


@pytest.mark.parametrize("before", ["masked", "enabled"])
def test_wait_online_is_only_recorded_when_kuwai_turned_it_off(tmp_path, before):
    fake = machine(tmp_path)
    copy = tmp_path / "tune"
    shutil.copytree(TUNE, copy)
    script = copy / "install"
    script.write_text(script.read_text().replace('[ -n "$ROOT" ] && LIVE=0', ":", 1))
    tools = tmp_path / "tools"
    tools.mkdir()
    asked = tmp_path / "asked"
    (tools / "systemctl").write_text(f'#!/bin/sh\necho "$*" >> "{asked}"\n[ "$1" != is-enabled ] || echo {before}\n')
    (tools / "systemctl").chmod(0o755)
    env = {"PATH": f"{tools}:{os.environ['PATH']}", "HOME": str(tmp_path)}
    done = subprocess.run([str(script), "--root", str(fake), "--only", "wait-online"], env=env, capture_output=True, text=True, timeout=60)
    assert done.returncode == 0, done.stderr
    ours = before == "enabled"
    assert ("mask NetworkManager-wait-online.service" in manifest(fake)) == ours
    assert ("mask NetworkManager-wait-online.service" in asked.read_text().splitlines()) == ours
