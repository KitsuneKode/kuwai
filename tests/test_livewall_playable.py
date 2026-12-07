"""kuwai-livewall playable: the file the shell should play for a live wallpaper.

A loop the GPU can't decode (H.264 in 4:4:4 colour, most of what the web
offers) made the shell's two players decode in software and hold the frames:
over a gigabyte in the shell with one 1440p loop. `playable` hands back a
4:2:0 copy, made once in the background; a file that is already fine is
handed back as it is.
"""
import os
import shutil
import subprocess
import time
from pathlib import Path

import pytest

REPO = Path(__file__).resolve().parents[1]
TOOL = REPO / "bin" / "kuwai-livewall"
pytestmark = pytest.mark.skipif(not (shutil.which("ffmpeg") and shutil.which("ffprobe")), reason="needs ffmpeg and ffprobe")


def clip(path, pix_fmt):
    subprocess.run(["ffmpeg", "-nostdin", "-hide_banner", "-loglevel", "error", "-f", "lavfi", "-i", "testsrc2=size=320x180:rate=30",
                    "-t", "1", "-c:v", "libx264", "-pix_fmt", pix_fmt, str(path)], check=True)


def env_for(home):
    nodri = home / "no-dri"
    nodri.mkdir(parents=True, exist_ok=True)
    return {"PATH": os.environ["PATH"], "HOME": str(home), "XDG_STATE_HOME": str(home / ".local/state"),
            "XDG_CACHE_HOME": str(home / ".cache"), "XDG_RUNTIME_DIR": str(home / "run"), "KUWAI_DEV_DRI": str(nodri)}


def fake_intel(tmp_path):
    dri = tmp_path / "dri"
    dri.mkdir()
    (dri / "renderD128").write_text("")
    dev = tmp_path / "sys" / "renderD128" / "device"
    dev.mkdir(parents=True)
    (dev / "vendor").write_text("0x8086\n")
    return dri / "renderD128", tmp_path / "sys"


def logging_shim(tmp_path, premade, vaapi_works=True):
    shim = tmp_path / "shim"
    shim.mkdir()
    log = tmp_path / "ffmpeg.log"
    real = shutil.which("ffmpeg")
    hevc = f'for a; do last=$a; done; cp -- "{premade}" "$last"; exit 0' if vaapi_works else "exit 1"
    (shim / "ffmpeg").write_text(f'''#!/bin/sh
printf '%s\\n' "$*" >> "{log}"
case " $* " in
    *" -encoders "*) "{real}" "$@"; echo " V....D hevc_vaapi           H.265/HEVC (VAAPI) (codec hevc)"; echo " V....D h264_vaapi           H.264/AVC (VAAPI) (codec h264)"; echo " V....D h264_nvenc           NVIDIA NVENC H.264 encoder (codec h264)"; exit 0 ;;
    *" hevc_vaapi "*) {hevc} ;;
    *" h264_vaapi "*) exit 1 ;;
    *" h264_nvenc "*) exit 1 ;;
esac
exec "{real}" "$@"
''')
    (shim / "ffmpeg").chmod(0o755)
    return shim, log


def playable(home, file):
    r = subprocess.run([str(TOOL), "playable", str(file)], env=env_for(home), capture_output=True, text=True, timeout=30)
    assert r.returncode == 0, r.stderr
    return Path(r.stdout.strip())


def pix_fmt(file):
    return subprocess.run(["ffprobe", "-v", "error", "-select_streams", "v:0", "-show_entries", "stream=pix_fmt", "-of", "csv=p=0", str(file)],
                          capture_output=True, text=True).stdout.strip()


def wait_for_copy(home, seconds=30):
    cache = home / ".cache/kuwai/live"
    end = time.time() + seconds
    while time.time() < end:
        done = [p for p in cache.glob("*.mp4")] if cache.is_dir() else []
        if done and not list(cache.glob("*.lock")):
            return done[0]
        time.sleep(0.2)
    raise AssertionError("no copy was made")


def test_a_444_loop_plays_now_and_gets_a_420_copy(tmp_path):
    home = tmp_path / "home"
    (home / ".local/state/live-wallpaper").mkdir(parents=True)
    (home / "run").mkdir()
    src = tmp_path / "loop 444.mp4"                    # a space in the name: it is an argument, never pasted
    clip(src, "yuv444p")
    last = home / ".local/state/live-wallpaper/last"
    last.write_text(str(src))
    before = last.stat().st_mtime_ns

    assert playable(home, src) == src                  # the original, at once
    copy = wait_for_copy(home)
    assert pix_fmt(copy) == "yuv420p"
    assert last.read_text() == str(src)                # the pick is unchanged…
    assert last.stat().st_mtime_ns > before            # …and written again, so the shell asks once more
    assert playable(home, src) == copy                 # from now on, the copy
    assert not list((home / ".cache/kuwai/live").glob("*.part"))


def test_a_loop_that_is_already_fine_is_left_alone(tmp_path):
    home = tmp_path / "home"
    (home / "run").mkdir(parents=True)
    src = tmp_path / "loop420.mp4"
    clip(src, "yuv420p")
    assert playable(home, src) == src
    time.sleep(0.5)
    assert not (home / ".cache/kuwai/live").exists()


def test_a_changed_file_gets_a_new_copy(tmp_path):
    home = tmp_path / "home"
    (home / "run").mkdir(parents=True)
    src = tmp_path / "loop.mp4"
    clip(src, "yuv444p")
    playable(home, src)
    first = wait_for_copy(home)
    clip(tmp_path / "other.mp4", "yuv444p")
    os.replace(tmp_path / "other.mp4", src)
    os.utime(src, (time.time() + 5, time.time() + 5))
    assert playable(home, src) == src                  # not the old copy
    end = time.time() + 30
    while time.time() < end and len(list((home / ".cache/kuwai/live").glob("*.mp4"))) < 2:
        time.sleep(0.2)
    assert len(list((home / ".cache/kuwai/live").glob("*.mp4"))) == 2 and first.exists()


def test_what_cannot_be_read_is_played_as_it_is(tmp_path):
    home = tmp_path / "home"
    (home / "run").mkdir(parents=True)
    missing = tmp_path / "nope.mp4"
    assert playable(home, missing) == missing
    junk = tmp_path / "junk.mp4"
    junk.write_bytes(b"not a video")
    assert playable(home, junk) == junk
    assert not (home / ".cache/kuwai/live").exists()


def test_a_gpu_encoder_that_fails_still_gets_a_copy_from_x264(tmp_path):
    # With the card's memory taken (a dictation model, the shell's players), h264_nvenc is listed
    # but can't open; the copy was then never made and the loop played on the CPU for good.
    home = tmp_path / "home"
    (home / ".local/state/live-wallpaper").mkdir(parents=True)
    (home / "run").mkdir()
    shim = tmp_path / "shim"
    shim.mkdir()
    real = shutil.which("ffmpeg")
    (shim / "ffmpeg").write_text(f'''#!/bin/sh
case " $* " in
    *" -encoders "*) "{real}" "$@"; echo " V....D h264_nvenc           NVIDIA NVENC H.264 encoder (codec h264)"; exit 0 ;;
    *" h264_nvenc "*) echo "OpenEncodeSessionEx failed: out of memory" >&2; exit 1 ;;
esac
exec "{real}" "$@"
''')
    (shim / "ffmpeg").chmod(0o755)
    src = tmp_path / "loop.mp4"
    clip(src, "yuv444p")
    env = env_for(home)
    env["PATH"] = f"{shim}:{env['PATH']}"
    r = subprocess.run([str(TOOL), "playable", str(src)], env=env, capture_output=True, text=True, timeout=30)
    assert r.returncode == 0, r.stderr
    assert pix_fmt(wait_for_copy(home)) == "yuv420p"


def test_an_intel_gpu_encodes_the_copy_with_vaapi_before_the_nvidia_card_is_woken(tmp_path):
    home = tmp_path / "home"
    (home / ".local/state/live-wallpaper").mkdir(parents=True)
    (home / "run").mkdir()
    node, sysfs = fake_intel(tmp_path)
    premade = tmp_path / "premade.mp4"
    clip(premade, "yuv420p")
    shim, log = logging_shim(tmp_path, premade)
    src = tmp_path / "loop 444.mp4"
    clip(src, "yuv444p")
    env = env_for(home)
    env.update({"PATH": f"{shim}:{env['PATH']}", "KUWAI_DEV_DRI": str(node.parent), "KUWAI_SYS_DRM": str(sysfs)})
    r = subprocess.run([str(TOOL), "playable", str(src)], env=env, capture_output=True, text=True, timeout=30)
    assert r.returncode == 0, r.stderr
    wait_for_copy(home)
    calls = [c for c in log.read_text().splitlines() if " -encoders" not in c]
    assert calls and "hevc_vaapi" in calls[0]
    assert f"-vaapi_device {node}" in calls[0]
    assert "hwupload" in calls[0]
    assert not any("h264_nvenc" in c for c in calls)


def test_a_vaapi_encoder_that_fails_falls_back_in_order(tmp_path):
    home = tmp_path / "home"
    (home / ".local/state/live-wallpaper").mkdir(parents=True)
    (home / "run").mkdir()
    node, sysfs = fake_intel(tmp_path)
    shim, log = logging_shim(tmp_path, tmp_path / "unused.mp4", vaapi_works=False)
    src = tmp_path / "loop.mp4"
    clip(src, "yuv444p")
    env = env_for(home)
    env.update({"PATH": f"{shim}:{env['PATH']}", "KUWAI_DEV_DRI": str(node.parent), "KUWAI_SYS_DRM": str(sysfs)})
    r = subprocess.run([str(TOOL), "playable", str(src)], env=env, capture_output=True, text=True, timeout=30)
    assert r.returncode == 0, r.stderr
    assert pix_fmt(wait_for_copy(home)) == "yuv420p"
    tried = [enc for c in log.read_text().splitlines() if " -encoders" not in c
             for enc in ("hevc_vaapi", "h264_vaapi", "h264_nvenc", "libx264") if f" {enc} " in f" {c} "]
    assert tried == ["hevc_vaapi", "h264_vaapi", "h264_nvenc", "libx264"]
