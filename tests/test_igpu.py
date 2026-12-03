import os
import subprocess
from pathlib import Path

REPO = Path(__file__).resolve().parents[1]
LIB = REPO / "lib" / "igpu.sh"


def machine(tmp_path, cards):
    dri, sysdrm = tmp_path / "dri", tmp_path / "drm"
    dri.mkdir(parents=True)
    for node, vendor in cards.items():
        (dri / node).touch()
        dev = sysdrm / node / "device"
        dev.mkdir(parents=True)
        (dev / "vendor").write_text(vendor + "\n")
    mesa = tmp_path / "50_mesa.json"
    mesa.write_text("{}")
    run = tmp_path / "run"
    run.mkdir()
    return {"PATH": "/usr/bin:/bin", "KUWAI_DEV_DRI": str(dri), "KUWAI_SYS_DRM": str(sysdrm),
            "KUWAI_MESA_EGL": str(mesa), "XDG_RUNTIME_DIR": str(run),
            "LIBVA_DRIVER_NAME": "nvidia", "NVD_BACKEND": "direct", "__GLX_VENDOR_LIBRARY_NAME": "nvidia"}


def picked(env, primary=None):
    if primary is not None:
        (Path(env["XDG_RUNTIME_DIR"]) / "kuwai-gpu").write_text(f"instance=x\nprimary={primary}\nprofile=docked\n")
    script = ('. "$1"; igpu_find; c=$(igpu_compositor); igpu_env "$c"; '
              'printf "%s|%s|%s|%s|%s|%s\\n" "$c" "$(igpu_hwdec "$c")" "${LIBVA_DRIVER_NAME:-}" '
              '"${__EGL_VENDOR_LIBRARY_FILENAMES:-}" "${NVD_BACKEND:-}${__GLX_VENDOR_LIBRARY_NAME:-}" "${CUDA_VISIBLE_DEVICES-unset}"')
    out = subprocess.run(["sh", "-c", script, "sh", str(LIB)], env=env, capture_output=True, text=True, check=True)
    return out.stdout.strip().split("|")


def test_undocked_hybrid_decodes_and_draws_on_intel_without_loading_nvidia(tmp_path):
    env = machine(tmp_path, {"renderD128": "0x10de", "renderD129": "0x8086"})
    gpu, dec, va, egl, nv, cuda = picked(env, "intel")
    assert dec == f"hwdec=vaapi,vaapi-copy vaapi-device={tmp_path}/dri/renderD129 gpu-hwdec-interop=vaapi"
    assert va == "iHD" and egl.endswith("50_mesa.json") and nv == "" and cuda == ""


def test_docked_decodes_on_intel_and_leaves_the_drawing_to_the_compositor(tmp_path):
    env = machine(tmp_path, {"renderD128": "0x8086", "renderD129": "0x10de"})
    gpu, dec, va, egl, nv, cuda = picked(env, "nvidia")
    assert gpu == "nvidia"
    assert dec == f"hwdec=vaapi-copy vaapi-device={tmp_path}/dri/renderD128 gpu-hwdec-interop=no"
    assert "nvdec" not in dec and va == "iHD" and cuda == ""
    assert egl == "", "docked, DP-3 is NVIDIA's: the player draws where the compositor does"
    assert nv == "nvidia", "NVD_BACKEND goes; the GLX vendor stays with the compositor"


def test_without_the_session_file_the_environment_says_which_gpu_draws(tmp_path):
    env = machine(tmp_path, {"renderD128": "0x8086", "renderD129": "0x10de"})
    env["KUWAI_GPU_PRIMARY"] = "nvidia"
    assert picked(env)[0] == "nvidia"


def test_a_machine_with_only_nvidia_or_no_gpu(tmp_path):
    assert picked(machine(tmp_path / "a", {"renderD128": "0x10de"}), "nvidia")[1] == "hwdec=nvdec-copy"
    assert picked(machine(tmp_path / "b", {}), "")[1] == "hwdec=no"


def test_both_players_use_it():
    saver = (REPO / "shell/modules/screensaver/Screensaver.qml").read_text()
    wall = (REPO / "bin/kuwai-livewall").read_text()
    assert '"/lib/igpu.sh"' in saver and "igpu_env" in saver
    assert "lib/igpu.sh" in wall and 'igpu_env "$MPV_COMPOSITOR"' in wall
    assert "auto-copy-safe" not in saver and "nvdec" not in wall
