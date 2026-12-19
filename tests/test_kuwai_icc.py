import json
from pathlib import Path
import subprocess

from PIL import ImageCms

CLI = Path(__file__).resolve().parents[1] / "bin/kuwai"


def run(home, *args):
    return subprocess.run([CLI, "display", "profile", *args], capture_output=True, text=True,
                          env={"PATH": str(home) + ":/usr/bin:/bin", "HOME": str(home)}, timeout=10)


def setup(tmp_path, rows):
    ctl = tmp_path / "hyprctl"
    ctl.write_text("#!/bin/sh\n[ \"$1\" = repl ] || exit 1\ncat \"$HOME/targets\"\n")
    ctl.chmod(0o700)
    (tmp_path / "targets").write_text(json.dumps(rows))
    file = tmp_path / "display profile.icc"
    file.write_bytes(ImageCms.ImageCmsProfile(ImageCms.createProfile("sRGB")).tobytes())
    return file, tmp_path / ".local/share/kuwai-data/icc"


def test_import_validates_before_install_and_retains_previous(tmp_path):
    file, folder = setup(tmp_path, [["DP-3", "acer-unit1"], ["eDP-1", "panel"]])
    assert run(tmp_path, "check", file).returncode == 0
    assert not folder.exists()
    folder.mkdir(parents=True)
    target = folder / "acer-unit1.icc"
    target.write_bytes(b"old")
    for _ in range(2):
        result = run(tmp_path, "install", "DP-3", file)
        assert result.returncode == 0, result.stderr
        assert target.read_bytes() == file.read_bytes()
        assert target.with_suffix(".icc.previous").read_bytes() == b"old"
    assert not (folder / "panel.icc").exists()
    file.write_bytes(b"bad")
    assert run(tmp_path, "install", "DP-3", file).returncode == 2
    assert target.read_bytes() != b"bad"


def test_rejects_wrong_class_ambiguous_targets_and_symlinks(tmp_path):
    file, folder = setup(tmp_path, [["DP-3", "acer"], ["DP-4", "acer"], ["evil", "../bad"], ["eDP-1", "panel"]])
    for name in ("DP-3", "unknown", "evil"):
        assert run(tmp_path, "install", name, file).returncode == 2
    assert not folder.exists()
    folder.mkdir(parents=True)
    (folder / "panel.icc").symlink_to(file)
    assert run(tmp_path, "install", "eDP-1", file).returncode == 2
    file.write_bytes(ImageCms.ImageCmsProfile(ImageCms.createProfile("LAB")).tobytes())
    assert run(tmp_path, "check", file).returncode == 2
