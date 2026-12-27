"""install/apply-system.sh: root's pass. Its provenance (from_release), and a --root install and --undo in a staged tree."""
import os
import shutil

import pytest

from installer_kit import INSTALL, ROOT, base_env, fakes, machine, run, write  # noqa: F401

APPLY = INSTALL / "apply-system.sh"


@pytest.fixture
def sysroot(machine, fakes):
    machine.cpu("GenuineIntel").gpu("0000:01:00.0", "10de", "2860").battery().wifi().display("DP-1")
    machine.timezone("Europe/Berlin", "DE").kernel("6.12.1-arch1-1", "linux")
    write(machine.etc / "modules-load.d/kuwai-i2c-dev.conf", "mine\n")
    (machine.base / "var/lib/pacman/local").mkdir(parents=True)
    fakes.installed("linux", "tlp")
    return machine.base


def apply(fakes, tmp_path, *args, script=APPLY):
    home = tmp_path / "home"
    home.mkdir(exist_ok=True)
    return run([script, *args], base_env(fakes, home), timeout=180)


def receipt(root):
    p = root / "var/lib/kuwai/installer/original/receipt"
    return [l.split("\t") for l in p.read_text().splitlines()] if p.exists() else None


def test_root_never_runs_from_a_clone_it_was_not_told_to_trust(sysroot, fakes, tmp_path):
    r = apply(fakes, tmp_path, "--root", sysroot, "--yes")
    assert r.returncode == 1
    assert "one your account can change" in r.stderr
    assert not (sysroot / "var/lib/kuwai").exists()
    assert (sysroot / "etc/modules-load.d/kuwai-i2c-dev.conf").read_text() == "mine\n"
    assert fakes.calls("pacman") == []


def test_a_release_folder_that_fails_its_check_is_refused(sysroot, fakes, tmp_path):
    rel = sysroot / "usr/local/lib/kuwai/releases/v9.9.9"
    for part in ("install", "packages", "system"):
        shutil.copytree(ROOT / part, rel / part, symlinks=True)
    (rel / "bin").mkdir()
    for f in ("kuwai-verify", "kuwai-hw", "kuwai-done"):
        shutil.copy2(ROOT / "bin" / f, rel / "bin" / f)
    os.symlink("releases/v9.9.9", sysroot / "usr/local/lib/kuwai/current")
    r = apply(fakes, tmp_path, "--root", sysroot, "--yes", script=rel / "install/apply-system.sh")
    assert r.returncode == 1
    assert "isn't the signed release" in r.stderr
    assert not (sysroot / "var/lib/kuwai").exists()


@pytest.mark.skipif(os.geteuid() == 0, reason="as root this would be a real install")
def test_without_root_or_a_target_it_asks_for_sudo(fakes, tmp_path):
    r = apply(fakes, tmp_path, "--yes", "--trust-clone")
    assert r.returncode == 1 and "run with sudo" in r.stderr
    assert fakes.calls("sudo") == []


@pytest.mark.parametrize("args", [["--profile", "../etc"], ["--profile", "gaming"], ["--suite", "../evil"],
                                  ["--suite", "luciole,nope"], ["--frobnicate"]])
def test_arguments_are_checked_before_anything_runs(sysroot, fakes, tmp_path, args):
    r = apply(fakes, tmp_path, "--root", sysroot, "--trust-clone", *args)
    assert r.returncode == 2
    assert not (sysroot / "var/lib/kuwai").exists()


def test_a_dry_run_from_the_clone_changes_nothing(sysroot, fakes, tmp_path):
    r = apply(fakes, tmp_path, "--root", sysroot, "--dry-run", "--yes")
    assert r.returncode == 0, r.stdout + r.stderr
    assert "would: write /etc/modprobe.d/kuwai-regdom.conf" in r.stdout
    assert not (sysroot / "var/lib/kuwai").exists()
    assert not (sysroot / "etc/modprobe.d").exists()
    assert (sysroot / "etc/modules-load.d/kuwai-i2c-dev.conf").read_text() == "mine\n"


def test_install_inside_a_root_and_undo_it(sysroot, fakes, tmp_path):
    r = apply(fakes, tmp_path, "--root", sysroot, "--trust-clone", "--yes", "--profile", "laptop", "--suite", "luciole")
    out = r.stdout + r.stderr
    assert r.returncode == 0, out
    assert (sysroot / "etc/modprobe.d/kuwai-regdom.conf").read_text() == "options cfg80211 ieee80211_regdom=DE\n"
    assert (sysroot / "etc/modules-load.d/kuwai-i2c-dev.conf").read_text() == "i2c-dev\n"
    transaction = next(l for l in out.splitlines() if "not run under --root: pacman -Syu --needed --noconfirm" in l).split()
    for pkg in ("intel-ucode", "nvidia-open-dkms", "linux-headers", "ddcutil", "wireless-regdb", "hyprland", "luciole", "greetd", "plymouth"):
        assert pkg in transaction, pkg
    assert "power-profiles-daemon" not in transaction
    assert "dropped power-profiles-daemon: it conflicts with tlp" in out
    assert transaction.count("mesa") <= 1
    assert not any("-Syu" in c or c.startswith("-S ") for c in fakes.calls("pacman"))
    assert fakes.calls("sudo") == [] and fakes.calls("systemctl") == [] and fakes.calls("mkinitcpio") == []
    assert "nvidia-suspend.service" not in out
    assert "known problems: none that need anything more on this computer" in out
    assert (sysroot / "usr/local/bin/kuwai-session").is_file()
    assert (sysroot / "usr/share/plymouth/themes/kuwai/kuwai.plymouth").is_file()
    rows = receipt(sysroot)
    kinds = {(r[0], r[1]) for r in rows}
    assert ("orig", "/etc/modprobe.d/kuwai-regdom.conf") in kinds and ("ran", "tune") in kinds
    assert ("ran", "plymouth") in kinds and ("ran", "session") in kinds
    assert next(r for r in rows if r[:2] == ["orig", "/etc/modprobe.d/kuwai-regdom.conf"])[2] == "absent"
    assert "[hardware] run" in (sysroot / "var/log/kuwai-installer.log").read_text()

    u = apply(fakes, tmp_path, "--root", sysroot, "--trust-clone", "--undo")
    assert u.returncode == 0, u.stdout + u.stderr
    assert (sysroot / "etc/modules-load.d/kuwai-i2c-dev.conf").read_text() == "mine\n"
    assert not (sysroot / "etc/modprobe.d/kuwai-regdom.conf").exists()
    assert not (sysroot / "usr/local/bin/kuwai-session").exists()
    assert not (sysroot / "usr/share/plymouth/themes/kuwai").exists()
    assert receipt(sysroot) is None
    for output in (out, u.stdout):
        assert output.count("not run under --root: mkinitcpio -P") == 1
        assert output.index("mkinitcpio -P") < output.index("not run under --root: sync -f -- /boot")
    assert not any(p.name.startswith("90-kuwai") for p in (sysroot / "etc").rglob("*"))


def test_undo_leaves_a_file_changed_since_and_keeps_the_receipt(sysroot, fakes, tmp_path):
    assert apply(fakes, tmp_path, "--root", sysroot, "--trust-clone", "--yes", "--no-tune", "--no-plymouth").returncode == 0
    (sysroot / "etc/modprobe.d/kuwai-regdom.conf").write_text("options cfg80211 ieee80211_regdom=FR\n")
    u = apply(fakes, tmp_path, "--root", sysroot, "--trust-clone", "--undo")
    assert u.returncode == 1
    assert "left /etc/modprobe.d/kuwai-regdom.conf" in u.stdout
    assert (sysroot / "etc/modprobe.d/kuwai-regdom.conf").read_text().endswith("FR\n")
    assert (sysroot / "etc/modules-load.d/kuwai-i2c-dev.conf").read_text() == "mine\n"
    assert receipt(sysroot) is not None


def test_resume_skips_what_an_earlier_pass_finished(sysroot, fakes, tmp_path):
    assert apply(fakes, tmp_path, "--root", sysroot, "--trust-clone", "--yes", "--no-plymouth").returncode == 0
    r = apply(fakes, tmp_path, "--root", sysroot, "--trust-clone", "--yes", "--no-plymouth", "--resume")
    assert r.returncode == 0, r.stdout + r.stderr
    for step in ("hardware", "packages", "tune", "boot-login"):
        assert f"{step}: done in an earlier pass" in r.stdout
    assert "Hardware" not in r.stdout


def test_a_linked_receipt_is_refused(sysroot, fakes, tmp_path):
    keep = sysroot / "var/lib/kuwai/installer"
    keep.mkdir(parents=True)
    elsewhere = tmp_path / "elsewhere"
    elsewhere.mkdir()
    os.symlink(elsewhere, keep / "original")
    r = apply(fakes, tmp_path, "--root", sysroot, "--trust-clone", "--yes")
    assert r.returncode == 1 and "is a link" in r.stderr
    assert list(elsewhere.iterdir()) == []


def test_a_virtual_machine_gets_no_microcode_and_no_power_daemon(machine, fakes, tmp_path):
    machine.dmi("QEMU", "Standard PC").gpu("0000:00:01.0", "1234", "1111")
    r = apply(fakes, tmp_path, "--root", machine.base, "--trust-clone", "--yes", "--profile", "minimal", "--suite", "none",
              "--no-greeter", "--no-plymouth")
    out = r.stdout + r.stderr
    assert r.returncode == 0, out
    assert "microcode: a virtual machine gets it from its host" in out
    transaction = next(l for l in out.splitlines() if "pacman -Syu" in l).split()
    assert "mesa" in transaction and "intel-ucode" not in transaction and "greetd" not in transaction
    assert "left out on this machine: power,thermald,sleep-stats,nvidia-rtd3" in out
    assert "skipped (--no-greeter)" in out


def test_bluetooth_starts_with_the_computer_unless_it_was_set_up_before(machine, fakes, tmp_path):
    (machine.sys / "class/bluetooth/hci0").mkdir(parents=True)
    args = ("--root", machine.base, "--trust-clone", "--yes", "--no-tune", "--no-plymouth", "--no-greeter")
    assert "not run under --root: systemctl enable bluetooth.service" in apply(fakes, tmp_path, *args).stdout
    (machine.base / "var/lib/pacman/local").mkdir(parents=True)
    fakes.installed("bluez")
    assert "systemctl enable bluetooth.service" not in apply(fakes, tmp_path, *args).stdout


def test_a_second_run_leaves_the_receipt_as_it_is(sysroot, fakes, tmp_path):
    args = ("--root", sysroot, "--trust-clone", "--yes", "--no-greeter")
    assert apply(fakes, tmp_path, *args).returncode == 0
    first = receipt(sysroot)
    assert sum(line[0] == "wrote" for line in first) > 1
    assert apply(fakes, tmp_path, *args).returncode == 0
    assert receipt(sysroot) == first


def test_undo_tells_every_part_that_the_clone_is_trusted(tmp_path, fakes):
    clone, target = tmp_path / "clone", tmp_path / "target"
    for part in ("install", "packages"):
        shutil.copytree(ROOT / part, clone / part)
    write(clone / "system/release.sh", (ROOT / "system/release.sh").read_text())
    asked = tmp_path / "asked"
    for part in ("system/session", "system/plymouth/install", "system/tune/install"):
        p = write(clone / part, f'#!/bin/sh\necho "{part} $*" >>"{asked}"\n')
        p.chmod(0o755)
    write(target / "var/lib/kuwai/installer/original/receipt", "ran\ttune\nran\tplymouth\nran\tsession\n")
    r = apply(fakes, tmp_path, "--root", target, "--trust-clone", "--undo", script=clone / "install/apply-system.sh")
    assert r.returncode == 0, r.stdout + r.stderr
    lines = asked.read_text().splitlines()
    assert [l.split()[0] for l in lines] == ["system/session", "system/plymouth/install", "system/tune/install"]
    assert all("--undo" in l and "--trust-clone" in l for l in lines)
    assert all("--no-initramfs" in line for line in lines[1:])


def test_undo_removes_what_a_cut_login_screen_install_left(sysroot, fakes, tmp_path):
    assert apply(fakes, tmp_path, "--root", sysroot, "--trust-clone", "--yes", "--no-greeter", "--no-tune").returncode == 0
    cut, theirs = sysroot / "var/lib/.kuwai-stage.dK5TFFd4", sysroot / "var/lib/.kuwai-stage"
    (cut / "shell").mkdir(parents=True)
    theirs.mkdir()
    u = apply(fakes, tmp_path, "--root", sysroot, "--trust-clone", "--undo")
    assert u.returncode == 0, u.stdout + u.stderr
    assert not cut.exists() and theirs.is_dir()
    assert not (sysroot / "var/lib/kuwai").exists(), "nothing of kuwai's own bookkeeping stays"


def test_an_undo_before_the_login_screen_was_reached_still_finishes(sysroot, fakes, tmp_path):
    assert apply(fakes, tmp_path, "--root", sysroot, "--trust-clone", "--yes", "--no-greeter").returncode == 0
    with (sysroot / "var/lib/kuwai/installer/original/receipt").open("a") as f:
        f.write("ran\tgreeter\npkg\tnever-arrived\n")
    u = apply(fakes, tmp_path, "--root", sysroot, "--trust-clone", "--undo")
    assert u.returncode == 0, u.stdout + u.stderr
    assert "greeter/install" not in u.stdout and "never-arrived" not in u.stdout
    assert receipt(sysroot) is None


def test_an_nvidia_gpu_older_than_turing_is_left_to_nouveau(machine, fakes, tmp_path):
    machine.gpu("0000:01:00.0", "10de", "1c8d").kernel("6.12", "linux")
    r = apply(fakes, tmp_path, "--root", machine.base, "--trust-clone", "--yes", "--no-tune", "--no-plymouth", "--no-greeter")
    out = r.stdout + r.stderr
    assert r.returncode == 0, out
    assert "older than Turing" in out
    transaction = next(l for l in out.splitlines() if "pacman -Syu" in l).split()
    assert "nvidia-open-dkms" not in transaction and "linux-headers" not in transaction


def test_as_root_no_override_from_the_callers_environment_survives():
    text = APPLY.read_text()
    block = text[text.index('if [ "$(id -u)" = 0 ]; then\n    unset'):]
    block = block[:block.index("\nfi\n")]
    for name in ("KUWAI_PACMAN", "KUWAI_HW", "KUWAI_HW_SYSFS", "KUWAI_HW_PROC", "KUWAI_HW_LSPCI_FILE", "KUWAI_HW_ROOT",
                 "KUWAI_INSTALL_LOG", "KUWAI_SUMMARY_FILE", "KUWAI_SYSROOT"):
        assert f" {name} " in block.replace("\\\n", " ") + " ", name
    assert text.index("unset KUWAI_PACMAN") < text.index("from_release \"$REPO\"")


def test_undo_cannot_remove_an_unrecorded_edit_after_a_cut(sysroot, fakes, tmp_path):
    dest = write(sysroot / "etc/edited", "edited after the crash")
    record = write(sysroot / "var/lib/kuwai/installer/original/receipt", "orig\t/etc/edited\tabsent\n")
    r = apply(fakes, tmp_path, "--root", sysroot, "--trust-clone", "--undo")
    assert r.returncode and record.exists() and dest.read_text() == "edited after the crash"


def test_an_undo_retry_accepts_an_original_it_already_restored(sysroot, fakes, tmp_path):
    dest = write(sysroot / "etc/edited", "original")
    record = write(sysroot / "var/lib/kuwai/installer/original/receipt",
                   "orig\t/etc/edited\t0123456789abcdef\nwrote\t/etc/edited\tother\n")
    write(record.parent / "files/0123456789abcdef", "original")
    r = apply(fakes, tmp_path, "--root", sysroot, "--trust-clone", "--undo")
    assert r.returncode == 0 and not record.exists() and dest.read_text() == "original"


@pytest.mark.parametrize("unsafe", ["files", "parent", "receipt"])
def test_undo_refuses_a_redirected_or_writable_receipt(sysroot, fakes, tmp_path, unsafe):
    dest = write(sysroot / "etc/edited", "keep")
    record = write(sysroot / "var/lib/kuwai/installer/original/receipt", "orig\t/etc/edited\tabsent\n")
    if unsafe == "files":
        (record.parent / "files").symlink_to(tmp_path)
    elif unsafe == "parent":
        record.parent.parent.parent.chmod(0o777)
    else:
        record.chmod(0o666)
    r = apply(fakes, tmp_path, "--root", sysroot, "--trust-clone", "--undo")
    assert r.returncode and record.exists() and dest.read_text() == "keep"


@pytest.mark.parametrize("owner", ["torn", "same-boot", "active", "unmarked", "linked", "multiple", "named", "ordinary"])
def test_only_an_old_installer_package_lock_is_reclaimed(tmp_path, owner):
    import subprocess
    root = tmp_path / "root"
    lock = root / "var/lib/pacman/db.lck"
    lock.parent.mkdir(parents=True)
    lock.write_text("someone else's lock" if owner == "named" else "")
    lock.chmod(0o644 if owner == "ordinary" else 0)
    if owner == "linked":
        lock.rename(root / "outside")
        lock.symlink_to(root / "outside")
    if owner == "multiple":
        os.link(lock, root / "outside")
    current, previous = "a" * 36, "b" * 36
    marker = current if owner == "same-boot" else previous
    receipt = root / "var/lib/kuwai/installer/original/receipt"
    receipt.parent.mkdir(parents=True)
    receipt.write_text("" if owner == "unmarked" else f"pacman\tstarted\t{marker}\n")
    since = int(lock.lstat().st_ctime) + (-1 if owner == "active" else 10)
    result = subprocess.run(["bash", "-c", '. "$1"; recover_package_lock "$2" "$3"', "test",
                             INSTALL / "helpers/receipt.sh", current, str(since)],
                            env={"PATH": "/usr/bin:/bin", "KUWAI_TARGET": str(root)}, capture_output=True, text=True)
    assert result.returncode == 0, result.stderr
    assert os.path.lexists(lock) == (owner != "torn")
