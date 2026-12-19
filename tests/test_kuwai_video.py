"""Hardware video decode routing, flag-file migration, doctor line, package hints, and adapter."""
import json
import os
import shutil
import subprocess
import sys
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[1]
VIDEO = ROOT / "bin/kuwai-video"
MIGRATIONS = ROOT / "bin/kuwai-migrations"
LANDLOCK_W = (
    "write-file,remove-dir,remove-file,make-char,make-dir,make-reg,"
    "make-sock,make-fifo,make-block,make-sym,refer,truncate"
)


def has_landlock():
    try:
        return (
            subprocess.run(
                ["setpriv", "--landlock-access", "fs:" + LANDLOCK_W, "--", "true"],
                capture_output=True,
                env={"PATH": "/usr/bin:/bin"},
            ).returncode
            == 0
        )
    except FileNotFoundError:
        return False


def make_machine(
    tmp_path,
    *,
    cards=None,
    drivers=(),
    primary=None,
    arch="x86_64",
    dt_compat="",
    vainfo_body=None,
    dev_videos=(),
):
    dri = tmp_path / "dri"
    sysdrm = tmp_path / "sysdrm"
    libs = tmp_path / "libs"
    run_dir = tmp_path / "run"
    home = tmp_path / "home"
    cfg = home / ".config"
    state = home / ".local/state"
    fakebin = tmp_path / "fakebin"
    dev_video = tmp_path / "devvideo"
    for d in (dri, sysdrm, libs, run_dir, home, cfg, state, fakebin, dev_video):
        d.mkdir(parents=True, exist_ok=True)

    for node, vendor in (cards or {}).items():
        (dri / node).touch()
        dev = sysdrm / node / "device"
        dev.mkdir(parents=True, exist_ok=True)
        (dev / "vendor").write_text(vendor + "\n")

    for drv in drivers:
        (libs / f"{drv}_drv_video.so").write_bytes(b"")

    if primary is not None:
        (run_dir / "kuwai-gpu").write_text(f"instance=test\nprimary={primary}\nprofile=balanced\n")

    for v in dev_videos:
        (dev_video / v).touch()

    for tool in ("python3", "bash", "sh", "true", "false", "sed", "grep", "awk", "find", "sort", "cut", "uniq",
                 "head", "tail", "cp", "mv", "rm", "mkdir", "chmod", "dirname", "basename",
                 "realpath", "sha256sum", "date", "id", "flock", "mktemp", "timeout", "setpriv",
                 "readlink", "cat", "tr", "env", "git"):
        src = shutil.which(tool, path="/usr/bin:/bin")
        if src and not (fakebin / tool).exists():
            (fakebin / tool).symlink_to(src)

    if vainfo_body is not None:
        vf = fakebin / "vainfo"
        vf.write_text("#!/bin/sh\n" + vainfo_body)
        vf.chmod(0o755)

    env = {
        "PATH": str(fakebin),
        "HOME": str(home),
        "USER": "tester",
        "LANG": "C.UTF-8",
        "XDG_CONFIG_HOME": str(cfg),
        "XDG_STATE_HOME": str(state),
        "XDG_CACHE_HOME": str(home / ".cache"),
        "XDG_DATA_HOME": str(home / ".local/share"),
        "XDG_RUNTIME_DIR": str(run_dir),
        "KUWAI_DEV_DRI": str(dri),
        "KUWAI_SYS_DRM": str(sysdrm),
        "KUWAI_DRI_LIBS": str(libs),
        "KUWAI_ARCH": arch,
        "KUWAI_DT_COMPATIBLE": dt_compat,
        "KUWAI_DEV_VIDEO": str(dev_video),
    }
    return {"env": env, "home": home, "cfg": cfg, "state": state, "tmp": tmp_path, "fakebin": fakebin}


def run_video(env, *args):
    return subprocess.run(
        [sys.executable, str(VIDEO), *args],
        env=env,
        capture_output=True,
        text=True,
        timeout=15,
    )


def test_route_intel_primary_hybrid(tmp_path):
    m = make_machine(
        tmp_path,
        cards={"renderD128": "0x8086", "renderD129": "0x10de"},
        drivers=("iHD", "nvidia"),
        primary="intel",
    )
    r = run_video(m["env"], "route", "--json")
    assert r.returncode == 0, r.stderr
    data = json.loads(r.stdout)
    assert data["route"] == "intel"
    assert data["primary"] == "intel"
    assert data["hybrid"] is True
    assert data["vaapi_driver"] == "iHD"
    assert data["mpv_hwdec"] == "vaapi,auto-safe"
    assert data["chromium_features"] == [
        "AcceleratedVideoDecodeLinuxGL",
        "AcceleratedVideoDecodeLinuxZeroCopyGL",
        "AcceleratedVideoEncoder",
    ]
    assert data["chromium_flags"] == []


def test_route_nvidia_primary_hybrid(tmp_path):
    m = make_machine(
        tmp_path,
        cards={"renderD128": "0x8086", "renderD129": "0x10de"},
        drivers=("iHD", "nvidia"),
        primary="nvidia",
    )
    data = json.loads(run_video(m["env"], "route", "--json").stdout)
    assert data["route"] == "nvidia"
    assert data["primary"] == "nvidia"
    assert data["hybrid"] is True
    assert data["vaapi_driver"] == "nvidia"
    assert data["mpv_hwdec"] == "nvdec,auto-safe"
    assert "VaapiOnNvidiaGPUs" in data["chromium_features"]
    assert "VaapiIgnoreDriverChecks" in data["chromium_features"]
    assert "--use-gl=angle" in data["chromium_flags"]
    assert "--use-angle=gl" in data["chromium_flags"]


def test_route_intel_only_and_i965_fallback(tmp_path):
    m1 = make_machine(tmp_path / "ihd", cards={"renderD128": "0x8086"}, drivers=("iHD",))
    d1 = json.loads(run_video(m1["env"], "route", "--json").stdout)
    assert d1["route"] == "intel" and d1["hybrid"] is False and d1["vaapi_driver"] == "iHD"

    m2 = make_machine(tmp_path / "i965", cards={"renderD128": "0x8086"}, drivers=("i965",))
    d2 = json.loads(run_video(m2["env"], "route", "--json").stdout)
    assert d2["route"] == "intel" and d2["vaapi_driver"] == "i965" and d2["driver_present"] is True


def test_route_nvidia_only(tmp_path):
    m = make_machine(tmp_path, cards={"renderD128": "0x10de"}, drivers=("nvidia",))
    data = json.loads(run_video(m["env"], "route", "--json").stdout)
    assert data["route"] == "nvidia" and data["hybrid"] is False and data["vaapi_driver"] == "nvidia"


def test_route_amd(tmp_path):
    m = make_machine(tmp_path, cards={"renderD128": "0x1002"}, drivers=("radeonsi",))
    data = json.loads(run_video(m["env"], "route", "--json").stdout)
    assert data["route"] == "amd" and data["vaapi_driver"] == "radeonsi"
    assert data["chromium_features"] == [
        "AcceleratedVideoDecodeLinuxGL",
        "AcceleratedVideoDecodeLinuxZeroCopyGL",
        "AcceleratedVideoEncoder",
    ]
    assert data["chromium_flags"] == []


def test_route_snapdragon_v4l2(tmp_path):
    dt_file = tmp_path / "compatible"
    dt_file.write_bytes(b"lenovo,thinkpad-x13s\x00qcom,sc8280xp\x00")
    m = make_machine(
        tmp_path,
        cards={},
        arch="aarch64",
        dt_compat=str(dt_file),
        dev_videos=("video0",),
    )
    data = json.loads(run_video(m["env"], "route", "--json").stdout)
    assert data["route"] == "v4l2"
    assert data["decoder"] == "v4l2"
    assert data["chromium_features"] == ["AcceleratedVideoDecoder", "PreferV4L2VideoAcceleration"]
    assert data["chromium_flags"] == ["--use-angle=gles-egl"]


def test_route_none(tmp_path):
    m = make_machine(tmp_path, cards={})
    data = json.loads(run_video(m["env"], "route", "--json").stdout)
    assert data["route"] == "none"
    assert data["decoder"] == "cpu"
    assert data["chromium_features"] == []
    assert data["chromium_flags"] == []


def test_flag_migration_merges_keeps_owner_flags_backs_up_and_is_idempotent(tmp_path):
    m = make_machine(
        tmp_path,
        cards={"renderD128": "0x8086", "renderD129": "0x10de"},
        drivers=("iHD", "nvidia"),
        primary="nvidia",
    )
    brave = m["cfg"] / "brave-flags.conf"
    brave_orig = (
        "# owner note\n"
        "--password-store=gnome-libsecret\n"
        "--ozone-platform=wayland\n"
        "--ignore-gpu-blocklist\n"
        "--enable-features=TouchpadOverscrollHistoryNavigation\n"
        "--enable-wayland-ime\n"
        "--enable-features=VaapiIgnoreDriverChecks,CustomFeature\n"
        "--force-renderer-accessibility\n"
    )
    brave.write_text(brave_orig)

    chrome = m["cfg"] / "chrome-flags.conf"
    chrome.write_text(
        "--ozone-platform=wayland\n"
        "--use-angle=vulkan\n"
        "--enable-features=AcceleratedVideoDecodeLinuxGL,TouchpadOverscrollHistoryNavigation # inline\n"
    )

    chatgpt = m["cfg"] / "chatgpt-flags.conf"
    chatgpt.write_text(
        "--ozone-platform=wayland\n"
        "--enable-features=UseOzonePlatform TouchpadOverscrollHistoryNavigation\n"
    )

    vesktop = m["cfg"] / "vesktop-flags.conf"
    vesktop.write_text("--disable-gpu-rasterization\n")

    r1 = run_video(m["env"], "apply")
    assert r1.returncode == 0, r1.stderr
    assert "brave-flags.conf" in r1.stdout

    brave_after = brave.read_text()
    assert brave_after.count("--enable-features=") == 1
    assert brave_after.count("--ignore-gpu-blocklist") == 1
    assert "# owner note" in brave_after
    assert "--password-store=gnome-libsecret" in brave_after
    assert "--force-renderer-accessibility" in brave_after
    for feat in (
        "TouchpadOverscrollHistoryNavigation",
        "CustomFeature",
        "VaapiIgnoreDriverChecks",
        "AcceleratedVideoDecodeLinuxGL",
        "AcceleratedVideoDecodeLinuxZeroCopyGL",
        "AcceleratedVideoEncoder",
        "VaapiOnNvidiaGPUs",
    ):
        assert feat in brave_after
    assert "--use-gl=angle" in brave_after and "--use-angle=gl" in brave_after

    chrome_after = chrome.read_text()
    assert chrome_after.count("--enable-features=") == 1
    assert chrome_after.count("--use-angle=") == 1 and "--use-angle=vulkan" in chrome_after
    assert "# inline" in chrome_after

    chatgpt_after = chatgpt.read_text()
    assert "--enable-features=UseOzonePlatform,TouchpadOverscrollHistoryNavigation," in chatgpt_after

    vesktop_after = vesktop.read_text()
    assert "--disable-gpu-rasterization" in vesktop_after
    assert vesktop_after.count("--enable-features=") == 1

    backup = m["state"] / "kuwai/backups/video-flags/brave-flags.conf"
    assert backup.is_file() and backup.read_text() == brave_orig

    r2 = run_video(m["env"], "apply")
    assert r2.returncode == 0 and r2.stdout == ""
    assert brave.read_text() == brave_after
    assert backup.read_text() == brave_orig


@pytest.mark.skipif(not has_landlock(), reason="no Landlock here")
def test_migration_0010_runs_under_landlock_and_undoes_cleanly(tmp_path):
    m = make_machine(tmp_path, cards={"renderD128": "0x8086"}, drivers=("iHD",), primary="intel")
    fake_root = tmp_path / "root"
    (fake_root / "bin").mkdir(parents=True)
    (fake_root / "migrations").mkdir(parents=True)
    shutil.copy2(MIGRATIONS, fake_root / "bin/kuwai-migrations")
    shutil.copy2(ROOT / "migrations/0010-hardware-video-flags.sh", fake_root / "migrations/0010-hardware-video-flags.sh")
    shim = fake_root / "bin/kuwai-video"
    shim.write_text(
        "#!/usr/bin/env python3\n"
        "import os, sys\n"
        f"os.environ['KUWAI_DEV_DRI'] = {m['env']['KUWAI_DEV_DRI']!r}\n"
        f"os.environ['KUWAI_SYS_DRM'] = {m['env']['KUWAI_SYS_DRM']!r}\n"
        f"os.environ['KUWAI_DRI_LIBS'] = {m['env']['KUWAI_DRI_LIBS']!r}\n"
        f"os.environ['XDG_RUNTIME_DIR'] = {m['env']['XDG_RUNTIME_DIR']!r}\n"
        f"os.execv(sys.executable, [sys.executable, {str(VIDEO)!r}, *sys.argv[1:]])\n"
    )
    shim.chmod(0o755)
    chrome = m["cfg"] / "chrome-flags.conf"
    orig = "--ozone-platform=wayland\n--enable-features=TouchpadOverscrollHistoryNavigation\n"
    chrome.write_text(orig)

    r = subprocess.run([str(fake_root / "bin/kuwai-migrations")], env=m["env"], capture_output=True, text=True, timeout=30)
    assert r.returncode == 0, r.stderr
    assert chrome.read_text().count("--enable-features=") == 1
    assert "AcceleratedVideoDecodeLinuxGL" in chrome.read_text()
    assert "TouchpadOverscrollHistoryNavigation" in chrome.read_text()

    undo = subprocess.run([str(fake_root / "bin/kuwai-migrations"), "--undo", "0010-hardware-video-flags.sh"], env=m["env"], capture_output=True, text=True, timeout=30)
    assert undo.returncode == 0, undo.stderr
    assert chrome.read_text() == orig


def test_doctor_line_for_gpu_and_cpu_states(tmp_path):
    good_vainfo = 'echo "vainfo: Supported profile and entrypoints"\necho "      VAProfileH264High : VAEntrypointVLD"\n'
    bad_vainfo = 'echo "vaInitialize failed" >&2\nexit 1\n'

    m_ok = make_machine(
        tmp_path / "ok",
        cards={"renderD128": "0x8086"},
        drivers=("iHD",),
        primary="intel",
        vainfo_body=good_vainfo,
    )
    r = run_video(m_ok["env"], "doctor")
    assert r.returncode == 0
    assert r.stdout.strip() == "Video: GPU decode"
    assert len(r.stdout.strip().split()) <= 3

    m_fail = make_machine(
        tmp_path / "fail",
        cards={"renderD128": "0x8086"},
        drivers=("iHD",),
        primary="intel",
        vainfo_body=bad_vainfo,
    )
    r = run_video(m_fail["env"], "doctor")
    assert r.returncode == 1
    assert r.stdout.strip() == "Video: CPU decode"
    assert len(r.stdout.strip().split()) <= 3

    m_nodrv = make_machine(tmp_path / "nodrv", cards={"renderD128": "0x10de"}, drivers=(), primary="nvidia")
    r = run_video(m_nodrv["env"], "doctor")
    assert r.returncode == 1 and r.stdout.strip() == "Video: CPU decode"

    m_none = make_machine(tmp_path / "none", cards={})
    r = run_video(m_none["env"], "doctor")
    assert r.returncode == 1 and r.stdout.strip() == "Video: CPU decode"

    m_v4l2 = make_machine(
        tmp_path / "v4l2",
        cards={},
        arch="aarch64",
        dt_compat="qcom,x1e80100",
        dev_videos=("video32",),
    )
    r = run_video(m_v4l2["env"], "doctor")
    assert r.returncode == 0 and r.stdout.strip() == "Video: GPU decode"


def test_package_suggestions_only_report_missing_packages(tmp_path):
    m1 = make_machine(tmp_path / "missing", cards={"renderD128": "0x8086"}, drivers=())
    r1 = run_video(m1["env"], "packages")
    assert r1.returncode == 0
    assert "intel-media-driver\t" in r1.stdout
    assert "libva-utils\t" in r1.stdout

    m2 = make_machine(
        tmp_path / "present",
        cards={"renderD128": "0x10de"},
        drivers=("nvidia",),
        vainfo_body="exit 0\n",
    )
    r2 = run_video(m2["env"], "packages")
    assert r2.returncode == 0 and r2.stdout == ""


def test_omarchy_adapter_video_flags_reconciles_browser_files(tmp_path):
    m = make_machine(
        tmp_path,
        cards={"renderD128": "0x8086", "renderD129": "0x10de"},
        drivers=("iHD", "nvidia"),
        primary="nvidia",
    )
    chrome = m["cfg"] / "chrome-flags.conf"
    chrome.write_text(
        "--ozone-platform=wayland\n"
        "--load-extension=/usr/share/omarchy/default/chromium/extensions/copy-url\n"
        "--enable-features=TouchpadOverscrollHistoryNavigation,AcceleratedVideoDecodeLinuxGL\n"
    )
    code = m["cfg"] / "code-flags.conf"
    code.write_text("--ozone-platform=wayland\n")

    r = subprocess.run(
        ["bash", str(ROOT / "lib/omarchy.sh"), "video-flags"],
        env=m["env"],
        capture_output=True,
        text=True,
        timeout=15,
    )
    assert r.returncode == 0, r.stderr
    after = chrome.read_text()
    assert "--load-extension=/usr/share/omarchy/default/chromium/extensions/copy-url" in after
    assert "VaapiOnNvidiaGPUs" in after
    assert after.count("--enable-features=") == 1
    assert code.read_text() == "--ozone-platform=wayland\n"


def test_kuwai_doctor_prints_video_line(tmp_path):
    good_vainfo = 'echo "VAProfileH264High : VAEntrypointVLD"\n'
    m = make_machine(
        tmp_path,
        cards={"renderD128": "0x8086"},
        drivers=("iHD",),
        primary="intel",
        vainfo_body=good_vainfo,
    )
    for name, body in (
        ("Hyprland", 'echo "Config parsing result:\nconfig ok"\n'),
        ("systemctl", 'echo "active"\n'),
        ("faillock", 'exit 0\n'),
        ("jq", 'echo "shell"\n'),
        ("luac", 'exit 0\n'),
    ):
        p = m["fakebin"] / name
        p.write_text("#!/bin/sh\n" + body)
        p.chmod(0o755)

    env = dict(m["env"], KUWAI_IN_DOCTOR="1", KUWAI_ROOT=str(ROOT))
    r = subprocess.run(["bash", str(ROOT / "bin/kuwai"), "doctor"], env=env, capture_output=True, text=True, timeout=15)
    assert "Video: GPU decode" in r.stdout, r.stdout + r.stderr
    assert "Video profile: Balanced (intel)" in r.stdout, r.stdout + r.stderr


def test_profile_selection_follows_situation_route_override_and_sysfs(tmp_path):
    m = make_machine(
        tmp_path / "docked",
        cards={"renderD128": "0x8086", "renderD129": "0x10de"},
        drivers=("iHD", "nvidia"),
        primary="nvidia",
    )
    sit = m["state"] / "kuwai" / "power-situation"
    sit.parent.mkdir(parents=True, exist_ok=True)
    sit.write_text("docked\n")
    r = run_video(m["env"], "profile", "--json")
    assert r.returncode == 0, r.stderr
    data = json.loads(r.stdout)
    assert data["profile"] == "quality"
    assert data["label"] == "Quality"
    assert data["mpv_profile"] == "kuwai-quality"
    assert data["route"] == "nvidia"
    assert data["mpv_hwdec"] == "nvdec,auto-safe"
    assert run_video(m["env"], "profile", "--doctor").stdout.strip() == "Video profile: Quality (nvidia)"

    sit.write_text("battery\n")
    r_bat = run_video(m["env"], "profile", "--json")
    d_bat = json.loads(r_bat.stdout)
    assert d_bat["profile"] == "battery"
    assert d_bat["mpv_hwdec"] == "vaapi"
    assert run_video(m["env"], "profile", "--doctor").stdout.strip() == "Video profile: Battery (nvidia)"

    gpu_file = Path(m["env"]["XDG_RUNTIME_DIR"]) / "kuwai-gpu"
    gpu_file.write_text("instance=test\nprimary=intel\nprofile=balanced\n")
    os.utime(sit, (1000, 1000))
    os.utime(gpu_file, (2000, 2000))
    d_fresh = json.loads(run_video(m["env"], "profile", "--json").stdout)
    assert d_fresh["profile"] == "balanced" and d_fresh["source"] == "kuwai-gpu"

    env_ovr = dict(m["env"], KUWAI_VIDEO_PROFILE="quality")
    d_ovr = json.loads(run_video(env_ovr, "profile", "--json").stdout)
    assert d_ovr["profile"] == "quality" and d_ovr["source"] == "env" and d_ovr["mpv_hwdec"] == "vaapi"

    m_sysfs = make_machine(tmp_path / "sysfs", cards={"renderD128": "0x8086"}, drivers=("iHD",))
    ps = tmp_path / "sysfs" / "power_supply" / "ACAD"
    ps.mkdir(parents=True)
    (ps / "online").write_text("0\n")
    env_sys = dict(m_sysfs["env"], KUWAI_POWER_SUPPLY_DIR=str(ps.parent))
    d_sys = json.loads(run_video(env_sys, "profile", "--json").stdout)
    assert d_sys["profile"] == "battery" and d_sys["source"] == "sysfs-battery"

    (ps / "online").write_text("1\n")
    d_ac = json.loads(run_video(env_sys, "profile", "--json").stdout)
    assert d_ac["profile"] == "balanced" and d_ac["source"] == "sysfs-ac"


def test_mpv_migration_preserves_owner_lines_is_idempotent_and_undoes(tmp_path):
    m = make_machine(tmp_path, cards={"renderD128": "0x8086", "renderD129": "0x10de"}, drivers=("iHD", "nvidia"), primary="nvidia")
    mpv_dir = m["cfg"] / "mpv"
    mpv_dir.mkdir(parents=True)
    conf = mpv_dir / "mpv.conf"
    orig = (
        "# --- Core Video & GPU (Wayland) ---\n"
        "vo=gpu-next\n"
        "profile=high-quality\n"
        "gpu-api=vulkan\n"
        "gpu-context=waylandvk\n"
        "\n"
        "hwdec=nvdec\n"
        "\n"
        "# hwdec=auto-safe\n"
        "vulkan-async-compute=no\n"
        "scale=ewa_lanczos\n"
        "deband=yes\n"
        "deband-iterations=2\n"
        "slang=en,eng\n"
        "keep-open=yes\n"
        "\n"
        "[smooth-motion]\n"
        "video-sync=display-resample\n"
        "interpolation=yes\n"
        "\n"
        "[nvidia]\n"
        "profile-desc=Force NVDEC\n"
        "hwdec=nvdec\n"
        "\n"
        "[low-latency]\n"
        "profile=fast\n"
    )
    conf.write_text(orig)

    r_dry = run_video(m["env"], "mpv", "--dry-run")
    assert r_dry.returncode == 0, r_dry.stderr
    assert "mpv.conf" in r_dry.stdout
    assert conf.read_text() == orig
    assert not (mpv_dir / "kuwai-profiles.conf").exists()

    r1 = run_video(m["env"], "mpv")
    assert r1.returncode == 0, r1.stderr
    assert "mpv.conf" in r1.stdout
    after = conf.read_text()
    assert "hwdec=auto-safe\ninclude=~~/kuwai-profiles.conf\n" in after
    assert "# hwdec=auto-safe\n" in after
    assert "slang=en,eng\n" in after
    assert "deband-iterations=2\n" in after
    assert "[nvidia]\nprofile-desc=Force NVDEC\nhwdec=nvdec\n" in after
    assert (mpv_dir / "kuwai-profiles.conf").is_file()
    assert (mpv_dir / "scripts" / "kuwai-profile.lua").is_file()

    backup = m["state"] / "kuwai/backups/video-mpv/mpv.conf"
    assert backup.is_file() and backup.read_text() == orig

    r2 = run_video(m["env"], "mpv")
    assert r2.returncode == 0 and r2.stdout == ""
    assert conf.read_text() == after

    r_undo = run_video(m["env"], "mpv", "--undo")
    assert r_undo.returncode == 0, r_undo.stderr
    assert conf.read_text() == orig
    assert not (mpv_dir / "kuwai-profiles.conf").exists()
    assert not (mpv_dir / "scripts" / "kuwai-profile.lua").exists()

    r_undo2 = run_video(m["env"], "mpv", "--undo")
    assert r_undo2.returncode == 0 and r_undo2.stdout == ""


def test_mpv_migration_handles_no_nvdec_and_missing_file(tmp_path):
    m = make_machine(tmp_path, cards={"renderD128": "0x8086"}, drivers=("iHD",), primary="intel")
    r_absent = run_video(m["env"], "mpv")
    assert r_absent.returncode == 0 and r_absent.stdout == ""
    assert not (m["cfg"] / "mpv").exists()

    mpv_dir = m["cfg"] / "mpv"
    mpv_dir.mkdir(parents=True)
    conf = mpv_dir / "mpv.conf"
    conf.write_text("vo=gpu-next\nhwdec=vaapi\n\n[custom]\nvolume=80\n")
    r = run_video(m["env"], "mpv")
    assert r.returncode == 0 and "mpv.conf" in r.stdout
    after = conf.read_text()
    assert after == "vo=gpu-next\nhwdec=vaapi\ninclude=~~/kuwai-profiles.conf\n\n[custom]\nvolume=80\n"


@pytest.mark.skipif(not has_landlock(), reason="no Landlock here")
def test_migration_0011_runs_under_landlock_and_undoes_cleanly(tmp_path):
    m = make_machine(tmp_path, cards={"renderD128": "0x8086", "renderD129": "0x10de"}, drivers=("iHD", "nvidia"), primary="nvidia")
    fake_root = tmp_path / "root"
    (fake_root / "bin").mkdir(parents=True)
    (fake_root / "migrations").mkdir(parents=True)
    shutil.copytree(ROOT / "home/.config/mpv", fake_root / "home/.config/mpv")
    shutil.copy2(MIGRATIONS, fake_root / "bin/kuwai-migrations")
    shutil.copy2(ROOT / "migrations/0011-mpv-quality-profiles.sh", fake_root / "migrations/0011-mpv-quality-profiles.sh")
    shim = fake_root / "bin/kuwai-video"
    shim.write_text(
        "#!/usr/bin/env python3\n"
        "import os, sys\n"
        f"os.environ['KUWAI_DEV_DRI'] = {m['env']['KUWAI_DEV_DRI']!r}\n"
        f"os.environ['KUWAI_SYS_DRM'] = {m['env']['KUWAI_SYS_DRM']!r}\n"
        f"os.environ['KUWAI_DRI_LIBS'] = {m['env']['KUWAI_DRI_LIBS']!r}\n"
        f"os.environ['XDG_RUNTIME_DIR'] = {m['env']['XDG_RUNTIME_DIR']!r}\n"
        f"os.execv(sys.executable, [sys.executable, {str(VIDEO)!r}, *sys.argv[1:]])\n"
    )
    shim.chmod(0o755)

    mpv_dir = m["cfg"] / "mpv"
    mpv_dir.mkdir(parents=True)
    conf = mpv_dir / "mpv.conf"
    orig = "vo=gpu-next\nhwdec=nvdec\n\n[nvidia]\nhwdec=nvdec\n"
    conf.write_text(orig)

    r = subprocess.run([str(fake_root / "bin/kuwai-migrations")], env=m["env"], capture_output=True, text=True, timeout=30)
    assert r.returncode == 0, r.stderr
    after = conf.read_text()
    assert "hwdec=auto-safe\ninclude=~~/kuwai-profiles.conf\n" in after
    assert "[nvidia]\nhwdec=nvdec\n" in after
    assert (mpv_dir / "kuwai-profiles.conf").is_file()
    assert (mpv_dir / "scripts/kuwai-profile.lua").is_file()

    undo = subprocess.run(
        [str(fake_root / "bin/kuwai-migrations"), "--undo", "0011-mpv-quality-profiles.sh"],
        env=m["env"],
        capture_output=True,
        text=True,
        timeout=30,
    )
    assert undo.returncode == 0, undo.stderr
    assert conf.read_text() == orig
    assert not (mpv_dir / "kuwai-profiles.conf").exists()
    assert not (mpv_dir / "scripts/kuwai-profile.lua").exists()


@pytest.mark.skipif(not shutil.which("mpv"), reason="mpv not installed")
def test_mpv_runtime_selects_profile_and_respects_cli_overrides(tmp_path):
    m = make_machine(tmp_path, cards={"renderD128": "0x8086", "renderD129": "0x10de"}, drivers=("iHD", "nvidia"), primary="nvidia")
    mpv_dir = m["cfg"] / "mpv"
    shutil.copytree(ROOT / "home/.config/mpv", mpv_dir)
    sit = m["state"] / "kuwai" / "power-situation"
    sit.parent.mkdir(parents=True, exist_ok=True)
    gpu_file = Path(m["env"]["XDG_RUNTIME_DIR"]) / "kuwai-gpu"

    def run_mpv(extra_args=()):
        env = dict(m["env"], PATH=os.environ.get("PATH", "/usr/bin:/bin"), MPV_HOME=str(mpv_dir))
        return subprocess.run(
            [
                shutil.which("mpv"),
                "--vo=null",
                "--ao=null",
                "--keep-open=no",
                "--msg-level=kuwai_profile=info,cplayer=v",
                "--length=0.05",
                *extra_args,
                "av://lavfi:color=c=black:s=64x64:d=0.1",
            ],
            env=env,
            capture_output=True,
            text=True,
            timeout=15,
        )

    sit.write_text("docked\n")
    gpu_file.write_text("primary=nvidia\nprofile=docked\n")
    os.utime(gpu_file, (1000, 1000))
    os.utime(sit, (2000, 2000))
    r_q = run_mpv()
    assert r_q.returncode == 0, r_q.stderr
    assert "kuwai-profile: quality (nvidia via power-situation -> kuwai-nvidia, kuwai-quality)" in r_q.stdout

    sit.write_text("balanced\n")
    gpu_file.write_text("primary=intel\nprofile=balanced\n")
    os.utime(gpu_file, (1000, 1000))
    os.utime(sit, (2000, 2000))
    r_b = run_mpv()
    assert r_b.returncode == 0, r_b.stderr
    assert "kuwai-profile: balanced (intel via power-situation -> kuwai-igpu, kuwai-balanced)" in r_b.stdout

    sit.write_text("battery\n")
    os.utime(sit, (3000, 3000))
    r_bat = run_mpv()
    assert r_bat.returncode == 0, r_bat.stderr
    assert "kuwai-profile: battery (intel via power-situation -> kuwai-battery)" in r_bat.stdout

    r_cli = run_mpv(("--profile=fast",))
    assert r_cli.returncode == 0, r_cli.stderr
    assert "kuwai-profile:" not in r_cli.stdout


def test_profile_selection_handles_display_presets_hdr_and_overrides(tmp_path):
    m_nv = make_machine(
        tmp_path / "nv",
        cards={"renderD128": "0x8086", "renderD129": "0x10de"},
        drivers=("iHD", "nvidia"),
        primary="nvidia",
    )
    sit_nv = m_nv["state"] / "kuwai" / "power-situation"
    sit_nv.parent.mkdir(parents=True, exist_ok=True)
    sit_nv.write_text("docked\n")
    state_nv = m_nv["state"] / "kuwai" / "state"

    for preset in ("accurate", "design", "photo", "video"):
        state_nv.write_text(f"display={preset}\ndisplay_hdr=on\n")
        d = json.loads(run_video(m_nv["env"], "profile", "--json").stdout)
        assert d["profile"] == "accurate"
        assert d["display"] == preset
        assert d["hdr"] is False
        assert d["source"] == "display-state"
        assert d["mpv_profiles"] == ["kuwai-nvidia", "kuwai-accurate"]
        assert d["mpv_hwdec"] == "nvdec,auto-safe"
        assert run_video(m_nv["env"], "profile", "--doctor").stdout.strip() == "Video profile: Accurate (nvidia)"

    state_nv.write_text("display=movie\n")
    d_mov = json.loads(run_video(m_nv["env"], "profile", "--json").stdout)
    assert d_mov["profile"] == "movie"
    assert d_mov["hdr"] is False
    assert d_mov["mpv_profiles"] == ["kuwai-nvidia", "kuwai-movie"]
    assert run_video(m_nv["env"], "profile", "--doctor").stdout.strip() == "Video profile: Movie (nvidia)"

    state_nv.write_text("display=movie\ndisplay_hdr=on\n")
    d_mov_hdr = json.loads(run_video(m_nv["env"], "profile", "--json").stdout)
    assert d_mov_hdr["profile"] == "movie"
    assert d_mov_hdr["hdr"] is True
    assert d_mov_hdr["mpv_profiles"] == ["kuwai-nvidia", "kuwai-movie", "kuwai-hdr"]

    state_nv.write_text("display=gaming\n")
    d_game = json.loads(run_video(m_nv["env"], "profile", "--json").stdout)
    assert d_game["profile"] == "gaming"
    assert d_game["mpv_profiles"] == ["kuwai-nvidia", "kuwai-gaming"]
    assert d_game["mpv_hwdec"] == "nvdec,auto-safe"
    assert run_video(m_nv["env"], "profile", "--doctor").stdout.strip() == "Video profile: Game (nvidia)"

    state_nv.write_text("display=battery\n")
    d_bat = json.loads(run_video(m_nv["env"], "profile", "--json").stdout)
    assert d_bat["profile"] == "battery"
    assert d_bat["mpv_profiles"] == ["kuwai-battery"]
    assert d_bat["mpv_hwdec"] == "vaapi"

    d_off = json.loads(run_video(dict(m_nv["env"], KUWAI_VIDEO_PROFILE="off"), "profile", "--json").stdout)
    assert d_off["profile"] == "off"
    assert d_off["mpv_profiles"] == []

    m_igpu = make_machine(
        tmp_path / "igpu",
        cards={"renderD128": "0x8086", "renderD129": "0x10de"},
        drivers=("iHD", "nvidia"),
        primary="intel",
    )
    sit_i = m_igpu["state"] / "kuwai" / "power-situation"
    sit_i.parent.mkdir(parents=True, exist_ok=True)
    sit_i.write_text("balanced\n")
    state_i = m_igpu["state"] / "kuwai" / "state"
    state_i.write_text("display=movie\n")
    d_m60 = json.loads(run_video(m_igpu["env"], "profile", "--json").stdout)
    assert d_m60["profile"] == "movie-60"
    assert d_m60["mpv_profiles"] == ["kuwai-igpu", "kuwai-movie-60"]
    assert d_m60["mpv_hwdec"] == "vaapi"
    assert run_video(m_igpu["env"], "profile", "--doctor").stdout.strip() == "Video profile: Movie 60 Hz (intel)"

    state_i.write_text("display_auto=accurate\ndisplay_hdr=on\n")
    d_auto = json.loads(run_video(m_igpu["env"], "profile", "--json").stdout)
    assert d_auto["profile"] == "accurate"
    assert d_auto["source"] == "display-auto"
    assert d_auto["hdr"] is False
    assert d_auto["mpv_profiles"] == ["kuwai-igpu", "kuwai-accurate"]


def test_mpv_helpers_only_updates_changed_protects_customizations_and_undoes(tmp_path):
    m = make_machine(tmp_path, cards={"renderD128": "0x8086"}, drivers=("iHD",), primary="intel")
    mpv_dir = m["cfg"] / "mpv"
    (mpv_dir / "scripts").mkdir(parents=True)
    (mpv_dir / "script-opts").mkdir(parents=True)

    user_conf = "vo=gpu-next\nhwdec=nvdec\nosc=no\nslang=en,eng\n"
    user_input = "Alt+d af toggle @night\n"
    user_uosc = "languages=en\nscale=0.5\n"
    (mpv_dir / "mpv.conf").write_text(user_conf)
    (mpv_dir / "input.conf").write_text(user_input)
    (mpv_dir / "script-opts/uosc.conf").write_text(user_uosc)

    v1_dir = tmp_path / "defaults_v1"
    (v1_dir / "scripts").mkdir(parents=True)
    (v1_dir / "kuwai-profiles.conf").write_text("[kuwai-balanced]\ndeband=no\n")
    (v1_dir / "scripts/kuwai-profile.lua").write_text("return { v = 1 }\n")

    v2_dir = tmp_path / "defaults_v2"
    (v2_dir / "scripts").mkdir(parents=True)
    (v2_dir / "kuwai-profiles.conf").write_text("[kuwai-balanced]\ndeband=no\nwayland-content-type=none\n")
    (v2_dir / "scripts/kuwai-profile.lua").write_text("return { v = 2 }\n")

    r_seed = run_video(m["env"], "mpv", "--helpers-only", "--defaults-dir", str(v1_dir))
    assert r_seed.returncode == 0, r_seed.stderr
    assert "kuwai-profiles.conf" in r_seed.stdout
    assert "scripts/kuwai-profile.lua" in r_seed.stdout
    assert (mpv_dir / "mpv.conf").read_text() == user_conf
    assert (mpv_dir / "input.conf").read_text() == user_input
    assert (mpv_dir / "script-opts/uosc.conf").read_text() == user_uosc

    r_dry = run_video(m["env"], "mpv", "--helpers-only", "--dry-run", "--defaults-dir", str(v2_dir))
    assert r_dry.returncode == 0, r_dry.stderr
    assert "would update: kuwai-profiles.conf, scripts/kuwai-profile.lua" in r_dry.stdout
    assert (mpv_dir / "kuwai-profiles.conf").read_text() == "[kuwai-balanced]\ndeband=no\n"

    custom_profiles = "[kuwai-balanced]\ndeband=yes\n"
    (mpv_dir / "kuwai-profiles.conf").write_text(custom_profiles)

    r_upd = run_video(m["env"], "mpv", "--helpers-only", "--defaults-dir", str(v2_dir))
    assert r_upd.returncode == 0, r_upd.stderr
    assert "scripts/kuwai-profile.lua" in r_upd.stdout
    assert "kuwai-profiles.conf" not in r_upd.stdout
    assert "kept customized helper kuwai-profiles.conf" in r_upd.stderr
    assert (mpv_dir / "kuwai-profiles.conf").read_text() == custom_profiles
    assert (mpv_dir / "scripts/kuwai-profile.lua").read_text() == "return { v = 2 }\n"
    assert (mpv_dir / "mpv.conf").read_text() == user_conf

    r_noop = run_video(m["env"], "mpv", "--helpers-only", "--defaults-dir", str(v2_dir))
    assert r_noop.returncode == 0 and r_noop.stdout == ""
    assert "kept customized helper kuwai-profiles.conf" in r_noop.stderr

    r_force = run_video(m["env"], "mpv", "--helpers-only", "--force", "--defaults-dir", str(v2_dir))
    assert r_force.returncode == 0, r_force.stderr
    assert "kuwai-profiles.conf" in r_force.stdout
    assert (mpv_dir / "kuwai-profiles.conf").read_text() == (v2_dir / "kuwai-profiles.conf").read_text()

    r_undo = run_video(m["env"], "mpv", "--helpers-only", "--undo")
    assert r_undo.returncode == 0, r_undo.stderr
    assert (mpv_dir / "mpv.conf").read_text() == user_conf
    assert (mpv_dir / "input.conf").read_text() == user_input
    assert (mpv_dir / "script-opts/uosc.conf").read_text() == user_uosc
    assert not (mpv_dir / "kuwai-profiles.conf").exists()
    assert not (mpv_dir / "scripts/kuwai-profile.lua").exists()


def test_mpv_helpers_only_preserves_preexisting_files_on_undo_and_skips_symlinks(tmp_path):
    m = make_machine(tmp_path, cards={"renderD128": "0x8086"}, drivers=("iHD",), primary="intel")
    mpv_dir = m["cfg"] / "mpv"
    (mpv_dir / "scripts").mkdir(parents=True)
    user_conf = "vo=gpu-next\nhwdec=auto-safe\ninclude=~~/kuwai-profiles.conf\n"
    (mpv_dir / "mpv.conf").write_text(user_conf)

    external = tmp_path / "external.conf"
    external.write_text("[custom]\n")
    (mpv_dir / "kuwai-profiles.conf").symlink_to(external)

    orig_lua = "return { custom = true }\n"
    (mpv_dir / "scripts/kuwai-profile.lua").write_text(orig_lua)

    r_skip = run_video(m["env"], "mpv", "--helpers-only")
    assert r_skip.returncode == 0
    assert r_skip.stdout == ""
    assert "kept symlink helper kuwai-profiles.conf" in r_skip.stderr
    assert "kept customized helper scripts/kuwai-profile.lua" in r_skip.stderr
    assert (mpv_dir / "kuwai-profiles.conf").is_symlink()
    assert external.read_text() == "[custom]\n"

    r_force = run_video(m["env"], "mpv", "--helpers-only", "--force")
    assert r_force.returncode == 0
    assert "scripts/kuwai-profile.lua" in r_force.stdout
    assert "kuwai-profiles.conf" not in r_force.stdout
    assert (mpv_dir / "kuwai-profiles.conf").is_symlink()
    assert (mpv_dir / "scripts/kuwai-profile.lua").read_text() == (ROOT / "home/.config/mpv/scripts/kuwai-profile.lua").read_text()

    r_undo = run_video(m["env"], "mpv", "--helpers-only", "--undo")
    assert r_undo.returncode == 0
    assert (mpv_dir / "scripts/kuwai-profile.lua").read_text() == orig_lua
    assert (mpv_dir / "mpv.conf").read_text() == user_conf


@pytest.mark.skipif(not shutil.which("mpv"), reason="mpv not installed")
def test_mpv_runtime_properties_for_sdr_creator_movie_gaming_and_overrides(tmp_path):
    m = make_machine(
        tmp_path,
        cards={"renderD128": "0x8086", "renderD129": "0x10de"},
        drivers=("iHD", "nvidia"),
        primary="nvidia",
    )
    mpv_dir = m["cfg"] / "mpv"
    (mpv_dir / "scripts").mkdir(parents=True)
    shutil.copy2(ROOT / "home/.config/mpv/kuwai-profiles.conf", mpv_dir / "kuwai-profiles.conf")
    shutil.copy2(ROOT / "home/.config/mpv/scripts/kuwai-profile.lua", mpv_dir / "scripts/kuwai-profile.lua")

    (mpv_dir / "mpv.conf").write_text(
        "vo=gpu-next\n"
        "profile=high-quality\n"
        "gpu-api=vulkan\n"
        "gpu-context=waylandvk\n"
        "hwdec=auto-safe\n"
        "include=~~/kuwai-profiles.conf\n"
        "target-colorspace-hint=auto\n"
        "target-colorspace-hint-mode=source\n"
        "tone-mapping=bt.2446a\n"
        "deband=yes\n"
        "deband-grain=5\n"
        "video-sync=audio\n"
        "interpolation=no\n"
        "\n"
        "[smooth-motion]\n"
        "video-sync=display-resample\n"
        "interpolation=yes\n"
        "tscale=oversample\n"
        "\n"
        "[low-latency]\n"
        "profile=fast\n"
        "video-sync=audio\n"
        "interpolation=no\n"
        "deband=no\n"
    )

    probe_lua = tmp_path / "probe.lua"
    probe_lua.write_text(
        'local mp = require("mp")\n'
        'local utils = require("mp.utils")\n'
        'local props = {\n'
        '  "hwdec", "gpu-hwdec-interop", "scale", "scale-antiring", "dscale",\n'
        '  "sigmoid-upscaling", "deband", "dither", "target-colorspace-hint",\n'
        '  "target-colorspace-hint-mode", "wayland-content-type", "hdr-compute-peak",\n'
        '  "hdr-contrast-recovery", "inverse-tone-mapping", "video-sync", "interpolation"\n'
        '}\n'
        'mp.add_timeout(0.05, function()\n'
        '  local out = {}\n'
        '  for _, k in ipairs(props) do out[k] = mp.get_property(k) end\n'
        '  print("KUWAI_PROBE=" .. utils.format_json(out))\n'
        '  mp.command("quit")\n'
        'end)\n'
    )

    sit = m["state"] / "kuwai" / "power-situation"
    sit.parent.mkdir(parents=True, exist_ok=True)
    state_file = m["state"] / "kuwai" / "state"
    gpu_file = Path(m["env"]["XDG_RUNTIME_DIR"]) / "kuwai-gpu"

    def probe(extra_args=(), extra_env=None):
        env = dict(m["env"], PATH=os.environ.get("PATH", "/usr/bin:/bin"), MPV_HOME=str(mpv_dir))
        if extra_env:
            env.update(extra_env)
        r = subprocess.run(
            [
                shutil.which("mpv"),
                "--vo=null",
                "--ao=null",
                "--idle=yes",
                "--msg-level=kuwai_profile=info",
                f"--script={probe_lua}",
                *extra_args,
            ],
            env=env,
            capture_output=True,
            text=True,
            timeout=15,
        )
        assert r.returncode == 0, r.stdout + r.stderr
        for line in r.stdout.splitlines():
            if "KUWAI_PROBE=" in line:
                return json.loads(line.split("KUWAI_PROBE=", 1)[1]), r.stdout
        raise AssertionError("missing KUWAI_PROBE in output: " + r.stdout + r.stderr)

    sit.write_text("docked\n")
    gpu_file.write_text("primary=nvidia\nprofile=docked\n")
    os.utime(gpu_file, (1000, 1000))
    os.utime(sit, (2000, 2000))

    for preset in ("accurate", "design", "photo", "video"):
        state_file.write_text(f"display={preset}\ndisplay_hdr=on\n")
        p, _ = probe()
        assert p["hwdec"] == "nvdec,auto-safe"
        assert p["target-colorspace-hint"] == "no"
        assert p["wayland-content-type"] == "none"
        assert p["deband"] == "no"
        assert p["hdr-compute-peak"] == "no"
        assert float(p["hdr-contrast-recovery"]) == 0.0
        assert p["sigmoid-upscaling"] == "no"
        assert float(p["scale-antiring"]) == 0.0
        assert p["inverse-tone-mapping"] == "no"
        assert p["video-sync"] == "audio"
        assert p["interpolation"] == "no"

    state_file.write_text("display=movie\n")
    p_mov, _ = probe()
    assert p_mov["hwdec"] == "nvdec,auto-safe"
    assert p_mov["scale"] == "ewa_lanczossharp"
    assert p_mov["deband"] == "yes"
    assert p_mov["video-sync"] == "display-resample"
    assert p_mov["interpolation"] == "no"
    assert p_mov["target-colorspace-hint"] == "no"
    assert p_mov["wayland-content-type"] == "none"

    state_file.write_text("display=movie\ndisplay_hdr=on\n")
    p_mov_hdr, _ = probe()
    assert p_mov_hdr["target-colorspace-hint"] == "auto"
    assert p_mov_hdr["target-colorspace-hint-mode"] == "source"

    p_hdr_cli_no, _ = probe(("--target-colorspace-hint=no",))
    assert p_hdr_cli_no["target-colorspace-hint"] == "no"

    state_file.write_text("display=movie\n")
    sit.write_text("balanced\n")
    gpu_file.write_text("primary=intel\nprofile=balanced\n")
    os.utime(gpu_file, (1000, 1000))
    os.utime(sit, (2000, 2000))
    p_m60, _ = probe()
    assert p_m60["hwdec"] == "vaapi"
    assert p_m60["gpu-hwdec-interop"] == "vaapi"
    assert p_m60["scale"] == "spline36"
    assert p_m60["dscale"] == "hermite"
    assert p_m60["deband"] == "no"
    assert p_m60["hdr-compute-peak"] == "no"
    assert float(p_m60["hdr-contrast-recovery"]) == 0.0
    assert p_m60["video-sync"] == "display-resample"
    assert p_m60["interpolation"] == "no"
    assert p_m60["target-colorspace-hint"] == "no"
    assert p_m60["wayland-content-type"] == "none"

    p_smooth, out_smooth = probe(("--profile=smooth-motion",))
    assert "kuwai-profile:" not in out_smooth
    assert p_smooth["video-sync"] == "display-resample"
    assert p_smooth["interpolation"] == "yes"

    p_cli_ovr, _ = probe(("--interpolation=yes", "--hwdec=vulkan"))
    assert p_cli_ovr["interpolation"] == "yes"
    assert p_cli_ovr["hwdec"] == "vulkan"

    sit.write_text("docked\n")
    gpu_file.write_text("primary=nvidia\nprofile=docked\n")
    os.utime(gpu_file, (1000, 1000))
    os.utime(sit, (2000, 2000))
    state_file.write_text("display=gaming\n")
    p_game, _ = probe()
    assert p_game["hwdec"] == "nvdec,auto-safe"
    assert p_game["scale"] == "bilinear"
    assert p_game["deband"] == "no"
    assert p_game["dither"] == "no"
    assert p_game["video-sync"] == "audio"
    assert p_game["interpolation"] == "no"
    assert p_game["target-colorspace-hint"] == "no"
    assert p_game["wayland-content-type"] == "none"

    state_file.write_text("display=movie\n")
    p_nodeband, _ = probe(("--no-deband",))
    assert p_nodeband["deband"] == "no"

    p_off, out_off = probe(extra_env={"KUWAI_VIDEO_PROFILE": "off"})
    assert "kuwai-profile:" not in out_off
    assert p_off["target-colorspace-hint"] == "auto"
    assert p_off["deband"] == "yes"



def test_helper_upgrade_keeps_symlinked_script_dirs_and_post_install_edits(tmp_path):
    m = make_machine(tmp_path, cards={"renderD128": "0x8086"}, drivers=("iHD",), primary="intel")
    mpv = m["cfg"] / "mpv"
    mpv.mkdir()
    outside = tmp_path / "outside"
    outside.mkdir()
    (mpv / "scripts").symlink_to(outside)
    r = run_video(m["env"], "mpv", "--helpers-only")
    assert r.returncode == 0 and "kept symlink" in r.stderr
    assert not list(outside.iterdir())
    profile = mpv / "kuwai-profiles.conf"
    assert profile.exists()
    profile.write_text("owner edits")
    r = run_video(m["env"], "mpv", "--helpers-only", "--undo")
    assert r.returncode == 1 and "changed after installation" in r.stderr
    assert profile.read_text() == "owner edits"
