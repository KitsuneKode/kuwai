"""`kuwai wall import`: Wallpaper Engine's videos, from any folder a person would name."""
import json
import os
import subprocess
import sys
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "lib"))
from look import workshop

CONTENT = "steamapps/workshop/content/431960"


def put(library, number, kind="video", file="clip.mp4", title="A clip", make=True):
    folder = library / CONTENT / str(number)
    folder.mkdir(parents=True)
    (folder / "project.json").write_text(json.dumps({"type": kind, "file": file, "title": title}))
    if make and "/" not in file:
        (folder / file).write_bytes(b"video")
    return folder


@pytest.fixture
def places(tmp_path):
    home = tmp_path / "home"
    steam = home / ".local/share/Steam"
    other = tmp_path / 'other disk "2"' / "SteamLibrary"
    put(steam, 11, title="Near")
    put(other, 22, kind="Video", title="Far")
    name = str(other).replace('"', '\\"')
    (steam / "steamapps/libraryfolders.vdf").write_text(
        f'"libraryfolders"\n{{\n\t"0"\n\t{{\n\t\t"path"\t\t"{steam}"\n\t}}\n\t"1"\n\t{{\n\t\t"path"\t\t"{name}"\n\t}}\n\t"2"\n\t{{\n\t\t"path"\t\t"/not/mounted"\n\t}}\n}}\n')
    return home, steam, other


def ids(found):
    return [record[0] for record in found]


def test_steam_is_found_by_itself_with_its_library_on_another_disk(places):
    home, _, _ = places
    (home / ".steam").mkdir()
    (home / ".steam/steam").symlink_to(home / ".local/share/Steam")
    found, problem = workshop.find("", home)
    assert ids(found) == ["11", "22"] and problem == ""


@pytest.mark.parametrize("inside", ["", "steamapps", "steamapps/workshop", "steamapps/workshop/content", CONTENT, CONTENT + "/22"])
def test_every_folder_on_the_way_to_the_items_works(places, inside):
    home, _, other = places
    found, problem = workshop.find(str(other / inside), home)
    assert ids(found) == ["22"] and problem == ""


def test_the_steam_folder_brings_its_other_library_along(places):
    home, steam, _ = places
    assert ids(workshop.find(str(steam), home)[0]) == ["11", "22"]


@pytest.mark.parametrize("place", [".var/app/com.valvesoftware.Steam/.local/share/Steam", "snap/steam/common/.local/share/Steam"])
def test_a_packaged_steam_is_found(tmp_path, place):
    put(tmp_path / place, 5)
    assert ids(workshop.find("", tmp_path)[0]) == ["5"]


def test_missing_steam_missing_items_and_a_wrong_folder_are_three_messages(tmp_path):
    assert workshop.find("", tmp_path) == ([], workshop.NO_STEAM)
    (tmp_path / ".local/share/Steam").mkdir(parents=True)
    assert workshop.find("", tmp_path) == ([], workshop.NO_ITEMS)
    assert workshop.find(str(tmp_path), tmp_path) == ([], workshop.NOT_HERE)
    assert workshop.find(str(tmp_path / "gone"), tmp_path) == ([], workshop.NOT_HERE)
    for words in (workshop.NO_STEAM, workshop.NO_ITEMS, workshop.NOT_HERE):
        assert "kuwai-" not in words and "project.json" not in words


def test_only_a_video_inside_its_own_folder_is_taken(tmp_path):
    (tmp_path / "secret.mp4").write_bytes(b"x")
    put(tmp_path, 1, kind="scene", file="scene.json")
    put(tmp_path, 2, kind="web", file="index.html")
    put(tmp_path, 3, file="../../../../../../secret.mp4")
    put(tmp_path, 4, file="gone.mp4", make=False)
    put(tmp_path, 5, file="list.m3u8")
    link = put(tmp_path, 6, make=False)
    (link / "clip.mp4").symlink_to(tmp_path / "secret.mp4")
    put(tmp_path, 7, kind="", title="Old\x1b[31m item\n")
    (put(tmp_path, 8) / "project.json").write_text("[not json")
    found, _ = workshop.find(str(tmp_path), tmp_path)
    assert {record[0]: record[1] for record in found} == {**{str(n): "other" for n in range(1, 7)}, "7": "video"}
    assert found[-1][3] == "Old [31m item"


@pytest.fixture
def run(tmp_path):
    tools = tmp_path / "tools"
    tools.mkdir()
    for name, body in {
        "ffprobe": "printf 6.0",
        "hyprctl": """printf '[{"height":1080}]'""",
        "ffmpeg": 'for last; do :; done; case "$*" in *-encoders*) ;; *) case "$*" in *damaged.mp4*) exit 1 ;; esac; printf encoded > "$last" ;; esac',
    }.items():
        (tools / name).write_text(f"#!/bin/sh\n{body}\n")
        (tools / name).chmod(0o755)

    def go(home, *args):
        env = {"PATH": f"{tools}:/usr/bin:/bin", "HOME": str(home), "TMPDIR": str(tmp_path), "XDG_CACHE_HOME": str(home / ".cache"),
               "XDG_STATE_HOME": str(home / ".state"), "XDG_RUNTIME_DIR": str(tmp_path / "run")}
        return subprocess.run([str(ROOT / "bin/kuwai-wall"), "import", *args], env=env, capture_output=True, text=True, timeout=30)
    return go


def test_import_adds_the_videos_once_and_says_what_it_left_out(places, run):
    home, steam, _ = places
    put(steam, 33, kind="scene", file="scene.pkg", title="A scene")
    put(steam, 44, title="--no-loop")
    put(steam, 55, title="夜の海")
    first = run(home)
    assert first.returncode == 0, first.stderr
    library = home / "Pictures/live-wallpapers"
    assert sorted(p.name for p in library.glob("*.mp4")) == ["1-near.mp4", "2-no-loop.mp4", "3-wallpaper-55.mp4", "4-far.mp4"]
    assert "Added 4. Choose one in Themes > Live." in first.stdout
    assert "1 left out" in first.stdout and "videos only" in first.stdout
    again = run(home, str(steam))
    assert again.returncode == 0 and "Nothing new: the 4 you have were added before." in again.stdout
    assert len(list(library.glob("*.mp4"))) == 4


def test_import_reports_a_broken_video_and_tries_it_again_next_time(tmp_path, run):
    folder = put(tmp_path / "Library", 9, file="damaged.mp4")
    result = run(tmp_path, str(tmp_path / "Library"))
    assert result.returncode == 1 and "1 could not be read as a video." in result.stdout
    (folder / "damaged.mp4").rename(folder / "good.mp4")
    (folder / "project.json").write_text(json.dumps({"type": "video", "file": "good.mp4", "title": "Good"}))
    assert run(tmp_path, str(tmp_path / "Library")).returncode == 0


def test_import_without_steam_is_a_sentence(tmp_path, run):
    result = run(tmp_path)
    assert result.returncode == 1 and result.stderr.strip() == workshop.NO_STEAM and result.stdout == ""


def test_the_manual_the_picker_and_the_command_say_the_same():
    for file in ("docs/manual/looks.md", "shell/modules/island/ThemePanel.qml", "bin/kuwai-wall"):
        text = (ROOT / file).read_text()
        assert "wall import" in text and "linux-wallpaperengine" not in text and "steam-workshop-dir" not in text
    assert "<workshop folder>" not in (ROOT / "shell/modules/island/ThemePanel.qml").read_text()
