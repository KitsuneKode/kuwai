import configparser
import hashlib
import os
import re
import subprocess
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[2]
TUNE = ROOT / "system/tune"
INSTALL = TUNE / "install"
KMS = TUNE / "etc/mkinitcpio.conf.d/90-kuwai-kms.conf"
STATS = TUNE / "usr/lib/systemd/system-sleep/kuwai-sleep-stats"
PARTS = ["sysctl", "thp", "zram", "oomd", "logind", "resolved", "initramfs", "wait-online", "sleep-stats"]
FILES = {
    "sysctl": ["etc/sysctl.d/90-kuwai-power.conf"],
    "thp": ["etc/tmpfiles.d/kuwai-thp.conf"],
    "zram": ["etc/systemd/zram-generator.conf.d/90-kuwai.conf"],
    "oomd": ["etc/systemd/oomd.conf.d/10-kuwai.conf", "etc/systemd/user/app.slice.d/10-kuwai-oomd.conf"],
    "logind": ["etc/systemd/logind.conf.d/20-kuwai-inhibit-delay.conf"],
    "resolved": ["etc/systemd/resolved.conf.d/10-kuwai-no-llmnr.conf"],
    "initramfs": ["etc/mkinitcpio.conf.d/90-kuwai-kms.conf"],
    "sleep-stats": ["usr/lib/systemd/system-sleep/kuwai-sleep-stats"],
}


def machine(tmp_path, *, zram=True, oomd=True, nm=True):
    fake = tmp_path / "root"
    (fake / "etc").mkdir(parents=True)
    (fake / "etc/mkinitcpio.conf").write_text("MODULES=(i915 nvidia nvidia_modeset nvidia_uvm nvidia_drm)\nHOOKS=(base systemd autodetect kms block)\n")
    present = ["usr/lib/systemd/systemd-resolved"]
    if zram:
        present.append("usr/lib/systemd/system-generators/zram-generator")
    if oomd:
        present.append("usr/lib/systemd/systemd-oomd")
    if nm:
        present.append("usr/lib/systemd/system/NetworkManager-wait-online.service")
    for rel in present:
        (fake / rel).parent.mkdir(parents=True, exist_ok=True)
        (fake / rel).write_text("")
    return fake


def run(fake, *args):
    env = {"PATH": os.environ["PATH"], "HOME": str(fake.parent)}
    return subprocess.run([str(INSTALL), "--root", str(fake), *args], env=env, capture_output=True, text=True, timeout=60)


def manifest(fake):
    path = fake / "var/lib/kuwai/tune/installed"
    return path.read_text().splitlines() if path.exists() else []


def test_installs_every_part_into_the_fake_root_and_runs_nothing_there(tmp_path):
    fake = machine(tmp_path)
    done = run(fake)
    assert done.returncode == 0, done.stderr + done.stdout
    for rels in FILES.values():
        for rel in rels:
            dest = fake / rel
            assert dest.read_bytes() == (TUNE / rel).read_bytes(), rel
            want = "0o755" if "system-sleep" in rel else "0o644"
            assert oct(dest.stat().st_mode & 0o777) == want, rel
    for line in ("not run under --root: mkinitcpio -P", "not run under --root: systemctl mask NetworkManager-wait-online.service"):
        assert line in done.stdout
    rows = manifest(fake)
    for rels in FILES.values():
        for rel in rels:
            digest = hashlib.sha256((TUNE / rel).read_bytes()).hexdigest()
            assert f"file {rel} {digest}" in rows
    assert "mask NetworkManager-wait-online.service" in rows
    again = run(fake)
    assert again.returncode == 0 and manifest(fake) == rows, "a second run records nothing twice"


def test_list_names_each_part_whether_it_applies_and_whether_it_is_installed(tmp_path):
    fake = machine(tmp_path, zram=False)
    before = run(fake, "--list")
    assert before.returncode == 0, before.stderr
    table = {line.split()[0]: line for line in before.stdout.splitlines()}
    assert list(table) == PARTS
    assert "not here" in table["zram"] and "applies" in table["sysctl"]
    run(fake, "--only", "sysctl,wait-online")
    after = {line.split()[0]: line for line in run(fake, "--list").stdout.splitlines()}
    assert after["sysctl"].endswith("installed") and after["wait-online"].endswith("installed")
    assert after["thp"].endswith("-")


def test_a_part_whose_software_is_missing_is_skipped_and_says_so(tmp_path):
    fake = machine(tmp_path, zram=False, oomd=False, nm=False)
    done = run(fake)
    assert done.returncode == 0, done.stderr
    for part in ("zram", "oomd", "wait-online"):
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
    assert manifest(fake) == [m for m in manifest(fake) if m.startswith(f"file {FILES['logind'][0]} ")]
    assert len(manifest(fake)) == 1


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


def test_the_drop_ins_parse_and_name_only_keys_their_programs_read():
    sysctl = (TUNE / "etc/sysctl.d/90-kuwai-power.conf").read_text()
    keys = [line.split("=")[0].strip().lstrip("-") for line in sysctl.splitlines() if line and not line.startswith("#")]
    assert keys == ["vm.dirty_background_bytes", "vm.dirty_bytes", "vm.dirty_writeback_centisecs", "vm.stat_interval", "kernel.nmi_watchdog"]
    for key in keys:
        if not Path("/proc/sys", *key.split(".")).exists():
            pytest.fail(f"{key} isn't a sysctl on this kernel")
    sections = {
        "etc/systemd/zram-generator.conf.d/90-kuwai.conf": ("zram0", {"zram-size", "compression-algorithm", "swap-priority"}),
        "etc/systemd/oomd.conf.d/10-kuwai.conf": ("OOM", {"DefaultMemoryPressureLimit", "DefaultMemoryPressureDurationSec"}),
        "etc/systemd/user/app.slice.d/10-kuwai-oomd.conf": ("Slice", {"ManagedOOMMemoryPressure"}),
        "etc/systemd/logind.conf.d/20-kuwai-inhibit-delay.conf": ("Login", {"InhibitDelayMaxSec"}),
        "etc/systemd/resolved.conf.d/10-kuwai-no-llmnr.conf": ("Resolve", {"LLMNR", "MulticastDNS"}),
    }
    for rel, (section, names) in sections.items():
        ini = configparser.ConfigParser(interpolation=None)
        ini.optionxform = str
        ini.read_string((TUNE / rel).read_text())
        assert ini.sections() == [section] and set(ini[section]) == names, rel
    thp = (TUNE / "etc/tmpfiles.d/kuwai-thp.conf").read_text()
    lines = [line for line in thp.splitlines() if line and not line.startswith("#")]
    assert all(re.fullmatch(r"w! /sys/kernel/mm/transparent_hugepage/\S+ - - - - \S+", line) for line in lines)


def test_the_apps_kuwai_opens_land_in_the_slice_oomd_may_act_on():
    apps = (ROOT / "shell/services/Apps.qml").read_text()
    assert '"--slice=app.slice"' in apps


def test_sleepguard_still_reads_the_window_from_logind():
    assert "InhibitDelayMaxUSec" in (ROOT / "bin/kuwai-sleepguard").read_text()


def test_updated_tuning_replaces_its_receipt_and_remains_undoable(tmp_path, monkeypatch):
    import shutil

    copy = tmp_path / "tune"
    shutil.copytree(TUNE, copy)
    monkeypatch.setitem(globals(), "INSTALL", copy / "install")
    fake = machine(tmp_path)
    rel = FILES["sysctl"][0]
    assert run(fake, "--only", "sysctl").returncode == 0
    source = copy / rel
    source.write_text(source.read_text() + "\n# revision two\n")
    assert run(fake, "--only", "sysctl").returncode == 0
    assert manifest(fake) == [f"file {rel} {hashlib.sha256(source.read_bytes()).hexdigest()}"]
    assert run(fake, "--only", "sysctl", "--undo").returncode == 0
    assert not (fake / rel).exists()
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
