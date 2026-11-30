import importlib.util
import io
import json
import os
from pathlib import Path
import subprocess

import pytest

ROOT = Path(__file__).resolve().parents[1]
spec = importlib.util.spec_from_file_location("koipond", ROOT / "lib/koipond/render.py")
pond = importlib.util.module_from_spec(spec)
spec.loader.exec_module(pond)


def test_invalid_seed_is_rejected_before_fetch(tmp_path):
    result = subprocess.run([ROOT / "bin/kuwai-wall", "koipond", "--seed", "-1"],
                            env={**os.environ, "HOME": str(tmp_path)}, capture_output=True, timeout=5)
    assert result.returncode == 2 and b"--seed must be" in result.stderr


def test_render_publishes_both_picker_entries_without_applying(tmp_path, monkeypatch):
    library, cache, savers = [tmp_path / n for n in ("library", "cache", "savers")]
    for key, directory in [("LIBRARY", library), ("CACHE", cache), ("SAVERS", savers)]:
        monkeypatch.setattr(pond, key, directory)
        directory.mkdir()
    (library / "08-other.mp4").touch()
    (savers / "9-koipond-natural-7.mp4").symlink_to(tmp_path / "deleted")
    movie, thumb, poster = [tmp_path / n for n in ("movie", "thumb", "poster")]
    for file in movie, thumb, poster:
        file.write_bytes(file.name.encode())
    target = pond.publish(movie, thumb, poster, "koipond-natural-7")
    assert target.name == "10-koipond-natural-7.mp4"
    assert (savers / target.name).resolve() == target
    assert (savers / target.with_suffix(".jpg").name).read_bytes() == b"poster"
    assert (cache / "kuwai/live-thumbs" / target.with_suffix(".jpg").name).read_bytes() == b"thumb"
    assert (savers / "9-koipond-natural-7.mp4").is_symlink()


def test_crossfade_ends_at_the_opening_colour_and_preserves_rate(tmp_path):
    from PIL import Image

    opening = io.BytesIO()
    Image.new("RGB", (96, 64), "red").save(opening, format="PNG")
    head, output = tmp_path / "head.pngs", tmp_path / "loop.mp4"
    head.write_bytes(opening.getvalue() * 45)
    config = dict(width=96, height=64, fps=30, frames=120, fade=45)
    cmd = pond.encode_command(config, head, output, ["-c:v", "libx265", "-preset", "ultrafast", "-crf", "12"])
    subprocess.run(cmd, input=bytes((0, 0, 255, 255)) * (96 * 64 * 75), check=True, capture_output=True)
    probe = subprocess.check_output(["ffprobe", "-v", "error", "-show_streams", "-of", "json", output])
    video, = json.loads(probe)["streams"]
    assert (video["codec_tag_string"], video["pix_fmt"], video["nb_frames"], video["r_frame_rate"]) == (
        "hvc1", "yuv420p10le", "75", "30/1")
    assert (video["color_primaries"], video["color_transfer"], video["color_space"]) == ("bt709",) * 3
    colors = subprocess.check_output(["ffmpeg", "-v", "error", "-i", output, "-vf", "scale=1:1",
                                      "-pix_fmt", "rgb24", "-f", "rawvideo", "-"])
    assert colors[0] < 20 and colors[2] > 225
    assert 75 < colors[3 * 53] < 190 and 75 < colors[3 * 53 + 2] < 190
    assert colors[-3] > 225 and colors[-1] < 20


@pytest.mark.parametrize("state", ["rendering", "ready", "failed"])
def test_picker_has_a_rehearsal_for_each_render_outcome(state):
    scenes = json.loads((ROOT / "tests/ui/scenes.json").read_text())["scenes"]
    scene = next(s for s in scenes if s["id"] == "theme/koipond-" + state)
    assert scene["props"]["mode"] == "live"
    if state == "ready":
        assert scene["props"]["live"][0]["path"].endswith(".mp4")
    else:
        assert ["KoiRender", "state", state] in scene["set"]
