"""kuwai-hw reads only the folders it is pointed at, so every machine here is a fixture."""
import json

import pytest

from installer_kit import BIN, base_env, fakes, machine, run, write  # noqa: F401

HW = BIN / "kuwai-hw"


@pytest.fixture
def probe(machine, fakes, tmp_path):
    def go(*args, extra=None):
        env = base_env(fakes, tmp_path, **machine.env(), **(extra or {}))
        return run([HW, *args], env, timeout=30)
    return go


def info(probe):
    r = probe("--json")
    assert r.returncode == 0, r.stderr
    return json.loads(r.stdout)


def test_nvidia_turing_or_newer_has_gsp(machine, probe):
    machine.gpu("0000:01:00.0", "10de", "2860").kernel("6.12.1-zen1-1-zen", "linux-zen").kernel("6.6.1-1-lts", "linux-lts")
    assert probe("gpu").stdout.split() == ["nvidia"]
    r = probe("nvidia-gsp")
    assert (r.returncode, r.stdout.strip()) == (0, "yes")
    assert sorted(probe("kernels").stdout.split()) == ["linux-lts", "linux-zen"]
    data = info(probe)
    assert data["gpus"][0]["gsp"] is True and data["gpus"][0]["id"] == "10de:2860"


def test_nvidia_pascal_has_no_gsp(machine, probe):
    machine.gpu("0000:01:00.0", "10de", "1c8d")
    r = probe("nvidia-gsp")
    assert (r.returncode, r.stdout.strip()) == (1, "no")


def test_no_nvidia_says_none(machine, probe):
    machine.gpu("0000:03:00.0", "1002", "73bf")
    r = probe("nvidia-gsp")
    assert (r.returncode, r.stdout.strip()) == (1, "none")


def test_amd_desktop(machine, probe):
    machine.cpu("AuthenticAMD").gpu("0000:03:00.0", "1002", "73bf").chassis(3)
    assert probe("cpu").stdout.strip() == "amd"
    assert probe("gpu").stdout.split() == ["amd"]
    r = probe("laptop")
    assert (r.returncode, r.stdout.strip()) == (1, "no")
    assert probe("vm").stdout.strip() == "no"
    assert probe("wireless").returncode == 1


def test_intel_laptop_with_wifi_and_an_alias_time_zone(machine, probe):
    machine.gpu("0000:00:02.0", "8086", "a7a0").battery().wifi().timezone("Asia/Kolkata", "IN", alias="Asia/Calcutta")
    assert probe("cpu").stdout.strip() == "intel"
    assert probe("gpu").stdout.split() == ["intel"]
    assert probe("laptop").returncode == 0
    assert probe("wireless").returncode == 0
    r = probe("regdom")
    assert (r.returncode, r.stdout.strip()) == (0, "IN")


def test_hybrid_laptop_lists_both_gpus_in_bus_order(machine, probe):
    machine.gpu("0000:00:02.0", "8086", "a78b").gpu("0000:01:00.0", "10de", "28e1").battery()
    assert probe("gpu").stdout.split() == ["intel", "nvidia"]
    assert probe("nvidia-gsp").stdout.strip() == "yes"


def test_a_battery_of_a_mouse_is_not_a_laptop(machine, probe):
    write(machine.sys / "class/power_supply/hidpp_battery_0/type", "Battery\n")
    write(machine.sys / "class/power_supply/hidpp_battery_0/scope", "Device\n")
    assert probe("laptop").returncode == 1
    machine.chassis(10)
    assert probe("laptop").returncode == 0


@pytest.mark.parametrize("vendor,product,kind", [("QEMU", "Standard PC (Q35 + ICH9, 2009)", "qemu"),
                                                 ("innotek GmbH", "VirtualBox", "virtualbox"),
                                                 ("VMware, Inc.", "VMware Virtual Platform", "vmware"),
                                                 ("Microsoft Corporation", "Virtual Machine", "hyperv")])
def test_virtual_machines(machine, probe, vendor, product, kind):
    machine.dmi(vendor, product)
    r = probe("vm")
    assert (r.returncode, r.stdout.strip()) == (0, kind)


def test_a_surface_laptop_is_not_a_virtual_machine(machine, probe):
    machine.dmi("Microsoft Corporation", "Surface Laptop 5")
    assert probe("vm").stdout.strip() == "no"


def test_the_hypervisor_flag_alone_says_unknown(machine, probe):
    machine.cpu("GenuineIntel", hypervisor=True)
    assert probe("vm").stdout.strip() == "unknown"


def test_fingerprint_readers_and_not_touchpads(machine, probe):
    assert probe("fingerprint").returncode == 1
    machine.usb("1-3", "04f3", "3195")
    assert probe("fingerprint").returncode == 1
    machine.usb("1-4", "04f3", "0c4b")
    assert probe("fingerprint").returncode == 0


def test_goodix_reader(machine, probe):
    machine.usb("3-9", "27c6", "609c")
    assert probe("fingerprint").returncode == 0


def test_ddc_needs_an_external_display(machine, probe):
    machine.display("eDP-1")
    assert probe("ddc").returncode == 1
    machine.display("HDMI-A-1", "disconnected")
    assert probe("ddc").returncode == 1
    machine.display("DP-3")
    assert probe("ddc").returncode == 0
    assert info(probe)["external_displays"] == ["DP-3"]


def test_lspci_file_is_read_instead_of_the_bus(machine, probe, tmp_path):
    saved = write(tmp_path / "lspci.txt",
                  "00:02.0 VGA compatible controller [0300]: Intel Corporation Raptor Lake-S UHD Graphics [8086:a78b] (rev 04)\n"
                  "00:1f.3 Audio device [0403]: Intel Corporation Raptor Lake High Definition Audio Controller [8086:7a50] (rev 11)\n"
                  "01:00.0 3D controller [0302]: NVIDIA Corporation AD107M [GeForce RTX 4060 Max-Q / Mobile] [10de:28e0] (rev a1)\n")
    machine.gpu("0000:05:00.0", "1002", "73bf")
    r = probe("gpu", extra={"KUWAI_HW_LSPCI_FILE": saved})
    assert r.stdout.split() == ["intel", "nvidia"]
    assert probe("nvidia-gsp", extra={"KUWAI_HW_LSPCI_FILE": saved}).stdout.strip() == "yes"


def test_no_country_without_a_time_zone(machine, probe):
    assert probe("regdom").returncode == 1


def test_json_has_every_probe(machine, probe):
    data = info(probe)
    assert set(data) >= {"gpus", "gpu", "nvidia_gsp", "cpu", "laptop", "vm", "fingerprint", "ddc", "wireless", "regdom", "kernels"}


def test_summary_and_unknown_probe(machine, probe):
    machine.gpu("0000:01:00.0", "10de", "2860")
    r = probe()
    assert r.returncode == 0 and "gpu: nvidia (GSP)" in r.stdout
    assert probe("teleport").returncode == 2


def test_suspended_drm_card_external_connectors_are_skipped(machine, probe):
    write(machine.sys / "class/drm/card0/device/power/runtime_status", "suspended\n")
    write(machine.sys / "class/drm/card0/device/power_state", "D3cold\n")
    write(machine.sys / "class/drm/card0-DP-3/status", "connected\n")
    write(machine.sys / "class/drm/card1/device/power/runtime_status", "active\n")
    write(machine.sys / "class/drm/card1-HDMI-A-1/status", "connected\n")
    assert info(probe)["external_displays"] == ["HDMI-A-1"]
