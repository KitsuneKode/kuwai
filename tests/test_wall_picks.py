import json
import subprocess
import sys
from pathlib import Path

import pytest


ROOT = Path(__file__).resolve().parents[1]


@pytest.mark.parametrize("tool,theme_root", [
    ("kuwai-look", ".local/share/kuwai-data/themes"),
    ("kuwai-themes", ".config/hyde/themes"),
])
def test_only_manifest_stills_prefer_installed_copies(tmp_path, tool, theme_root):
    source = tmp_path / "Downloads/kuwai-picks/still"
    (source / "alpine").mkdir(parents=True)
    (source / "MANIFEST.tsv").write_text(
        "alpine\twallhaven-abc123.jpg\nalpine\twallhaven-abc123.jpg\n"
        "alpine\twallhaven-xyz456.png\nalpine\twallhaven-aaa111.jpg\n"
        "../..\twallhaven-bbb222.jpg\n")
    for name in ("wallhaven-abc123.jpg", "wallhaven-xyz456.png", "wallhaven-ccc333.jpg"):
        (source / "alpine" / name).write_bytes(b"picture")
    outside = tmp_path / "Downloads/wallhaven-bbb222.jpg"
    outside.write_bytes(b"private")
    (source / "alpine/wallhaven-aaa111.jpg").symlink_to(outside)
    existing = tmp_path / theme_root / "Other/wallpapers/02-lake-abc123.jpg"
    existing.parent.mkdir(parents=True)
    existing.write_bytes(b"picture")
    result = subprocess.run([sys.executable, ROOT / "bin" / tool, "list"], check=True,
                            env={"HOME": str(tmp_path), "PATH": str(tmp_path)}, capture_output=True, timeout=10)
    assert sorted(w["path"] for w in json.loads(result.stdout)["wallpapers"] if not w["path"].startswith(str(ROOT / "shell/assets"))) == sorted([
        str(existing), str(source / "alpine/wallhaven-xyz456.png")])


def test_live_picks_prefer_numbered_loops_and_exclude_other_downloads(tmp_path):
    library = tmp_path / "Pictures/live-wallpapers"
    library.mkdir(parents=True)
    (library / "39-moonlit-waves.mp4").touch()
    picks = tmp_path / "Downloads/kuwai-picks/live/lively"
    picks.mkdir(parents=True)
    for name in ("ocean-and-moonlight", "lo-fi-mood", "private"):
        (picks / (name + ".mp4")).touch()
    (picks / "silent-garden-night.mp4").symlink_to(picks / "private.mp4")
    src = tmp_path / "Downloads/live-src"
    src.mkdir()
    (src / "glass-droplets.mp4").touch()
    (src / "other.mp4").touch()
    thumbs = tmp_path / ".cache/kuwai/live-thumbs"
    thumbs.mkdir(parents=True)
    for name in ("39-moonlit-waves", "lo-fi-mood", "glass-droplets"):
        (thumbs / (name + ".jpg")).write_bytes(b"thumb")
    result = subprocess.run([ROOT / "bin/kuwai-wall", "json"], check=True,
                            env={"HOME": str(tmp_path), "PATH": "/usr/bin:/bin"}, capture_output=True, timeout=10)
    assert [item["name"] for item in json.loads(result.stdout)] == ["moonlit-waves", "glass-droplets", "lo-fi-mood"]
