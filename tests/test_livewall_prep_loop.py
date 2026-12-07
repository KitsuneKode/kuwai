"""kuwai-livewall prep-loop: a clip made into a seamless 30 fps loop and a poster still.

The loop's last second fades into its first, so mpv's wrap shows no cut. Paths are arguments
(a space in a name, a name that starts with a dash), never pasted into a command line.
"""
import json
import os
import shutil
import subprocess
from pathlib import Path

import pytest

REPO = Path(__file__).resolve().parents[1]
TOOL = REPO / "bin" / "kuwai-livewall"
pytestmark = pytest.mark.skipif(not (shutil.which("ffmpeg") and shutil.which("ffprobe")), reason="needs ffmpeg and ffprobe")


def env_for(home):
    nodri = home / "no-dri"
    (home / "run").mkdir(parents=True, exist_ok=True)
    nodri.mkdir(parents=True, exist_ok=True)
    return {"PATH": os.environ["PATH"], "HOME": str(home), "XDG_STATE_HOME": str(home / ".local/state"),
            "XDG_CACHE_HOME": str(home / ".cache"), "XDG_RUNTIME_DIR": str(home / "run"), "KUWAI_DEV_DRI": str(nodri)}


def clip(path, seconds=4):
    subprocess.run(["ffmpeg", "-nostdin", "-hide_banner", "-loglevel", "error", "-f", "lavfi", "-i", "testsrc2=size=320x181:rate=25",
                    "-t", str(seconds), "-c:v", "libx264", "-pix_fmt", "yuv444p", str(path)], check=True)


def probe(path):
    out = subprocess.run(["ffprobe", "-v", "error", "-select_streams", "v:0", "-show_entries",
                          "stream=pix_fmt,r_frame_rate,height:format=duration", "-of", "json", str(path)],
                         capture_output=True, text=True, check=True).stdout
    d = json.loads(out)
    return d["streams"][0], float(d["format"]["duration"])


def prep(home, *args, cwd=None):
    return subprocess.run([str(TOOL), "prep-loop", *map(str, args)], env=env_for(home), capture_output=True, text=True,
                          timeout=120, cwd=cwd)


def test_a_clip_becomes_a_seamless_loop_and_a_poster(tmp_path):
    src = tmp_path / "rain on glass.mp4"
    clip(src)
    out = tmp_path / "rain loop.mp4"
    r = prep(tmp_path / "home", src, out, "1")
    assert r.returncode == 0, r.stderr
    poster = tmp_path / "rain loop.jpg"
    assert r.stdout.splitlines() == [str(out), str(poster)]
    stream, duration = probe(out)
    assert abs(duration - 3.0) <= 0.15
    assert stream["r_frame_rate"] == "30/1"
    assert stream["pix_fmt"] == "yuv420p"
    assert stream["height"] % 2 == 0
    assert poster.read_bytes()[:3] == b"\xff\xd8\xff"
    assert not list(tmp_path.glob("*.part"))


def test_a_name_that_starts_with_a_dash_is_a_path(tmp_path):
    clip(tmp_path / "-in.mp4", 3)
    r = prep(tmp_path / "home", "-in.mp4", "-out.mp4", "0.5", cwd=tmp_path)
    assert r.returncode == 0, r.stderr
    assert (tmp_path / "-out.mp4").stat().st_size > 0
    assert (tmp_path / "-out.jpg").stat().st_size > 0


def test_what_cannot_be_looped_is_refused(tmp_path):
    src = tmp_path / "short.mp4"
    clip(src, 2)
    home = tmp_path / "home"
    assert prep(home, src, tmp_path / "a.mp4", "9").returncode == 2
    assert prep(home, src, tmp_path / "a.mp4", "abc").returncode == 2
    assert prep(home, src, tmp_path / "a.mp4", "0.1").returncode == 2
    assert prep(home, src, tmp_path / "a.webm", "1").returncode == 2
    assert prep(home, tmp_path / "missing.mp4", tmp_path / "a.mp4").returncode == 2
    assert prep(home, src, tmp_path / "a.mp4", "1").returncode == 2
    assert not (tmp_path / "a.mp4").exists()


def test_the_shader_wallpaper_is_a_selection_with_a_known_name(tmp_path):
    home = tmp_path / "home"
    env = env_for(home)
    ok = subprocess.run([str(TOOL), "target", "DP-3", "shader", "rain"], env=env, capture_output=True, text=True, timeout=10)
    assert ok.returncode == 0, ok.stderr
    saved = json.loads((home / ".local/state/live-wallpaper/outputs.json").read_text())
    assert saved == {"DP-3": {"mode": "shader", "path": "rain"}}
    bad = subprocess.run([str(TOOL), "target", "DP-3", "shader", "/etc/passwd"], env=env, capture_output=True, text=True, timeout=10)
    assert bad.returncode == 2
