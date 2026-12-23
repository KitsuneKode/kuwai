"""The appearance switch outside the shell: what apps are told, and `kuwai appearance`."""
import json
from pathlib import Path
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "lib"))

from rehearse import changed  # noqa: E402


def machine(tmp_path):
    tools = tmp_path / "bin"
    tools.mkdir()
    log = tmp_path / "gsettings.log"
    log.write_text("")
    (tools / "gsettings").write_text(f'#!/bin/sh\necho "$@" >> {log}\n')
    (tools / "gsettings").chmod(0o755)
    env = {"PATH": f"{tools}:/usr/bin:/bin", "HOME": str(tmp_path / "home"), "LANG": "C.UTF-8", "DBUS_SESSION_BUS_ADDRESS": "unix:path=/nonexistent",
           **{f"XDG_{k}_HOME": str(tmp_path / k.lower()) for k in ("STATE", "CACHE", "CONFIG", "DATA")}, "XDG_RUNTIME_DIR": str(tmp_path / "run")}
    (tmp_path / "home").mkdir()
    (tmp_path / "run").mkdir()
    return env, log


def run(env, tool, *args):
    return subprocess.run([str(ROOT / "bin" / tool), *args], env=env, capture_output=True, text=True, timeout=30)


def test_apps_follow_the_switch_and_a_dark_palette_does_not_undo_it(tmp_path):
    env, log = machine(tmp_path)
    mark = tmp_path / "state/kuwai/look/appearance"
    assert run(env, "kuwai-look", "appearance", "light").returncode == 0
    assert mark.read_text() == "light\n"
    assert log.read_text().splitlines() == ["set org.gnome.desktop.interface color-scheme prefer-light"]

    assert run(env, "kuwai-look", "init").returncode == 0
    said = [line for line in log.read_text().splitlines() if "color-scheme" in line]
    assert said[-1].endswith("prefer-light")

    assert run(env, "kuwai-look", "appearance", "dark").returncode == 0
    assert not mark.exists()
    assert log.read_text().splitlines()[-1].endswith("color-scheme prefer-dark")


def test_appearance_takes_two_names_and_no_apply_touches_no_app(tmp_path):
    env, log = machine(tmp_path)
    assert run(env, "kuwai-look", "appearance", "auto").returncode != 0
    assert run(env, "kuwai-look", "appearance", "light", "--no-apply").returncode == 0
    assert log.read_text() == ""


def test_the_command_reads_and_writes_the_setting(tmp_path):
    env, _ = machine(tmp_path)
    assert run(env, "kuwai", "appearance").stdout.strip() == "dark"
    for name in ("light", "auto", "dark"):
        done = run(env, "kuwai", "appearance", name)
        assert done.returncode == 0 and done.stdout.strip() == f"appearance: {name}", done.stderr
        assert run(env, "kuwai", "appearance").stdout.strip() == name
    wrong = run(env, "kuwai", "appearance", "sepia")
    assert wrong.returncode == 2 and "usage: kuwai appearance [dark|light|auto]" in wrong.stderr


def test_light_scenes_are_copies_of_scenes_that_exist():
    doc = json.loads((ROOT / "tests/ui/scenes.json").read_text())
    light = [s for s in changed.staged(doc) if s["id"].startswith("light/")]
    assert len(light) == len(doc["light"]) == len({s["id"] for s in light})
    for s in light:
        assert s["set"][0] == ["@setting", "appearance", "light"]
    staged = {s["id"].split("/")[1].split("-")[0] for s in light}
    assert staged >= {"island", "launcher", "notifications", "agents", "usage", "approvals", "settings", "calendar", "notes", "clipboard", "system", "cleanup", "osd", "lock"}
