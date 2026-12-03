"""Hardware video decode routing, flag-file migration, doctor line, package hints, and adapter."""
import json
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
