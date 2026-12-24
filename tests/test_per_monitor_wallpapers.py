"""Per-monitor wallpapers: output-identity storage, awww -o targeting, primary-only recolour, and hotplug restore."""
import json
import os
import subprocess
import sys
from pathlib import Path

from PIL import Image

ROOT = Path(__file__).resolve().parents[1]


def paint(path, rgb):
    Image.new("RGB", (64, 36), rgb).save(path)
    return path


def make_env(tmp_path, monitors):
    stub = tmp_path / "stub"
    stub.mkdir(exist_ok=True)
    monitors_file = tmp_path / "monitors.json"
    monitors_file.write_text(json.dumps(monitors))
    awww_log = tmp_path / "awww.log"
    (stub / "hyprctl").write_text(
        '#!/bin/sh\nif [ "$1" = monitors ] && [ "$2" = -j ]; then cat "$FAKE_MONITORS"; exit 0; fi\nexit 0\n'
    )
    (stub / "hyprctl").chmod(0o755)
    (stub / "awww").write_text(
        '#!/bin/sh\nif [ "$1" = query ]; then exit 0; fi\necho "$*" >> "$FAKE_AWWW_LOG"\n'
    )
    (stub / "awww").chmod(0o755)
    (stub / "pkill").write_text("#!/bin/sh\nexit 0\n")
    (stub / "pkill").chmod(0o755)
    env = {
        "PATH": f"{stub}:{os.environ.get('PATH', '/usr/bin:/bin')}",
        "HOME": str(tmp_path / "home"),
        "XDG_STATE_HOME": str(tmp_path / "state"),
        "XDG_CACHE_HOME": str(tmp_path / "cache"),
        "XDG_CONFIG_HOME": str(tmp_path / "config"),
        "XDG_DATA_HOME": str(tmp_path / "data"),
        "XDG_RUNTIME_DIR": str(tmp_path / "run"),
        "WALLPAPER_AWWW_TRANSITION_DEFAULT": "none",
        "FAKE_MONITORS": str(monitors_file),
        "FAKE_AWWW_LOG": str(awww_log),
    }
    return env, monitors_file, awww_log


def run_look(env, *args):
    return subprocess.run(
        [sys.executable, str(ROOT / "bin/kuwai-look"), *args],
        env=env,
        capture_output=True,
        text=True,
        timeout=30,
    )


def test_live_off_never_restores_all_on_target_loss(tmp_path):
    env, monitors, log = make_env(tmp_path, [{"name": "DP-3"}, {"name": "eDP-1"}])
    image = paint(tmp_path / "wall.png", (10, 20, 30))
    link = tmp_path / "state/kuwai/wallpaper"
    link.parent.mkdir(parents=True)
    link.symlink_to(image)
    command = [ROOT / "bin/kuwai-wall", "off", "--output", "DP-3"]
    subprocess.run(command, env=env, check=True, timeout=10)
    assert log.read_text().splitlines() == [f"img -o DP-3 {image} --transition-type none"]
    monitors.write_text('[{"name":"eDP-1"}]')
    subprocess.run(command, env=env, check=True, timeout=10)
    assert len(log.read_text().splitlines()) == 1


def test_missing_monitors_do_not_consume_a_boundary(tmp_path):
    env, monitors, log = make_env(tmp_path, [])
    image = paint(tmp_path / "wall.png", (10, 20, 30))
    args = ("apply-variant", str(image), "--boundary", "2026-12-13:day")
    assert run_look(env, *args).returncode != 0
    monitors.write_text('[{"name":"eDP-1","description":"Laptop"}]')
    assert run_look(env, *args).returncode == 0
    assert "img -o eDP-1" in log.read_text()


def test_per_monitor_storage_uses_description_and_colours_follow_primary(tmp_path):
    monitors = [
        {"id": 0, "name": "DP-3", "description": "Acer XV272U V 12345 (DP-3)", "focused": True},
        {"id": 1, "name": "eDP-1", "description": "BOE 0x095F", "focused": False},
    ]
    env, monitors_file, awww_log = make_env(tmp_path, monitors)
    wall_primary = paint(tmp_path / "blue.png", (20, 60, 180))
    wall_secondary = paint(tmp_path / "red.png", (190, 30, 30))

    r1 = run_look(env, "set-wallpaper", str(wall_primary), "--mode", "dark", "--output", "DP-3")
    assert r1.returncode == 0, r1.stderr
    d1 = json.loads(r1.stdout)
    assert d1["output"] == "DP-3"
    assert d1["outputId"] == "Acer XV272U V 12345"
    assert d1["recolored"] is True
    primary_accent = d1["palette"]["role"]["accent"]
    assert f"img -o DP-3 {wall_primary.resolve()} --transition-type none" in awww_log.read_text()

    r2 = run_look(env, "set-wallpaper", str(wall_secondary), "--mode", "dark", "--output", "eDP-1")
    assert r2.returncode == 0, r2.stderr
    d2 = json.loads(r2.stdout)
    assert d2["output"] == "eDP-1"
    assert d2["outputId"] == "BOE 0x095F"
    assert d2["recolored"] is False
    assert f"img -o eDP-1 {wall_secondary.resolve()} --transition-type none" in awww_log.read_text()

    status = json.loads(run_look(env, "status").stdout)
    assert status["palette"]["role"]["accent"] == primary_accent
    assert Path(status["wallpaper"]).resolve() == wall_primary.resolve()

    saved = json.loads((tmp_path / "state/kuwai/wallpapers.json").read_text())
    assert saved["screens"]["Acer XV272U V 12345"] == str(wall_primary.resolve())
    assert saved["screens"]["BOE 0x095F"] == str(wall_secondary.resolve())
    assert "DP-3" not in saved["screens"] and "eDP-1" not in saved["screens"]

    listed = json.loads(run_look(env, "list").stdout)
    assert listed["screenWallpapers"]["DP-3"] == str(wall_primary.resolve())
    assert listed["screenWallpapers"]["eDP-1"] == str(wall_secondary.resolve())

    awww_log.unlink()
    monitors_replugged = [
        {"id": 0, "name": "HDMI-A-1", "description": "Acer XV272U V 12345 (HDMI-A-1)", "focused": True},
        {"id": 1, "name": "eDP-1", "description": "BOE 0x095F", "focused": False},
    ]
    monitors_file.write_text(json.dumps(monitors_replugged))
    r_restore = run_look(env, "restore", "--output", "HDMI-A-1")
    assert r_restore.returncode == 0, r_restore.stderr
    d_restore = json.loads(r_restore.stdout)
    assert len(d_restore["restored"]) == 1
    assert d_restore["restored"][0]["output"] == "HDMI-A-1"
    assert d_restore["restored"][0]["wallpaper"] == str(wall_primary.resolve())
    assert f"img -o HDMI-A-1 {wall_primary.resolve()} --transition-type none" in awww_log.read_text()

    awww_log.unlink()
    r_wall_restore = subprocess.run(
        [str(ROOT / "bin/kuwai-wall"), "restore"],
        env=env,
        capture_output=True,
        text=True,
        timeout=30,
    )
    assert r_wall_restore.returncode == 0, r_wall_restore.stderr
    log_all = awww_log.read_text()
    assert f"img -o HDMI-A-1 {wall_primary.resolve()} --transition-type none" in log_all
    assert f"img -o eDP-1 {wall_secondary.resolve()} --transition-type none" in log_all


def test_global_wallpaper_clears_per_screen_overrides(tmp_path):
    monitors = [
        {"id": 0, "name": "DP-3", "description": "Acer XV272U", "focused": True},
        {"id": 1, "name": "eDP-1", "description": "BOE 0x095F", "focused": False},
    ]
    env, _, awww_log = make_env(tmp_path, monitors)
    wall_a = paint(tmp_path / "a.png", (30, 50, 90))
    wall_b = paint(tmp_path / "b.png", (20, 90, 60))

    assert run_look(env, "set-wallpaper", str(wall_a), "--output", "eDP-1").returncode == 0
    saved1 = json.loads((tmp_path / "state/kuwai/wallpapers.json").read_text())
    assert saved1["screens"]["BOE 0x095F"] == str(wall_a.resolve())

    awww_log.unlink()
    assert run_look(env, "set-wallpaper", str(wall_b)).returncode == 0
    saved2 = json.loads((tmp_path / "state/kuwai/wallpapers.json").read_text())
    assert saved2["default"] == str(wall_b.resolve())
    assert saved2["screens"] == {}
    assert f"img {wall_b.resolve()} --transition-type none" in awww_log.read_text()


def test_focus_switch_preserves_legacy_default_and_does_not_reapply_wallpaper(tmp_path):
    monitors = [
        {"name": "DP-1", "description": "External panel", "focused": True},
        {"name": "eDP-1", "description": "Laptop panel", "focused": False},
    ]
    env, monitors_file, awww_log = make_env(tmp_path, monitors)
    original = paint(tmp_path / "original.png", (20, 60, 180))
    custom = paint(tmp_path / "custom.png", (180, 60, 20))
    link = tmp_path / "state/kuwai/wallpaper"
    link.parent.mkdir(parents=True)
    link.symlink_to(original)
    assert run_look(env, "set-wallpaper", str(custom), "--output", "DP-1").returncode == 0
    assert link.resolve() == custom
    assert run_look(env, "mode", "light", "--no-apply").returncode == 0
    assert link.resolve() == custom

    monitors[0]["focused"] = False
    monitors[1]["focused"] = True
    monitors_file.write_text(json.dumps(monitors))
    awww_log.unlink()
    assert run_look(env, "focus-wallpaper", "--no-apply").returncode == 0
    assert link.resolve() == original
    assert not awww_log.exists()
    assert json.loads(run_look(env, "status").stdout)["wallpaper"] == str(original)


def test_variant_changes_only_outputs_inheriting_the_default(tmp_path):
    monitors = [
        {"name": "DP-1", "description": "External panel", "focused": True},
        {"name": "eDP-1", "description": "Laptop panel", "focused": False},
    ]
    env, _, awww_log = make_env(tmp_path, monitors)
    custom = paint(tmp_path / "custom.png", (20, 50, 80))
    dawn = paint(tmp_path / "dawn.png", (80, 50, 20))
    assert run_look(env, "set-wallpaper", str(custom), "--output", "DP-1").returncode == 0
    assert run_look(env, "apply-variant", str(dawn), "--boundary", "2026-11-28:day").returncode == 0
    assert awww_log.read_text().splitlines()[-1] == f"img -o eDP-1 {dawn} --transition-type none"
    saved = json.loads((tmp_path / "state/kuwai/wallpapers.json").read_text())
    assert saved["default"] == str(dawn)
    assert saved["screens"] == {"External panel": str(custom)}
    assert (tmp_path / "state/kuwai/wallpaper").resolve() == custom

    assert run_look(env, "set-wallpaper", str(custom)).returncode == 0
    awww_log.unlink()
    assert run_look(env, "apply-variant", str(dawn), "--boundary", "2026-11-28:day").returncode == 0
    assert not awww_log.exists()
    assert (tmp_path / "state/kuwai/wallpaper").resolve() == custom


def test_focus_uses_wallpaper_mode_after_a_secondary_only_change(tmp_path):
    monitors = [
        {"name": "DP-1", "description": "External panel", "focused": True},
        {"name": "eDP-1", "description": "Laptop panel", "focused": False},
    ]
    env, monitor_file, _ = make_env(tmp_path, monitors)
    custom = paint(tmp_path / "custom.png", (50, 90, 180))
    assert run_look(env, "theme", "earthlight", "--no-apply").returncode == 0
    assert run_look(env, "set-wallpaper", str(custom), "--mode", "light", "--output", "eDP-1").returncode == 0
    monitors[0]["focused"], monitors[1]["focused"] = False, True
    monitor_file.write_text(json.dumps(monitors))
    assert run_look(env, "focus-wallpaper", "--no-apply").returncode == 0
    status = json.loads(run_look(env, "status").stdout)
    assert status["state"]["mode"] == "light"
    assert status["wallpaper"] == str(custom)


def test_backend_record_replaces_overrides_without_applying_awww_again(tmp_path):
    env, _, awww_log = make_env(tmp_path, [
        {"name": "DP-1", "description": "External panel", "focused": True},
    ])
    one = paint(tmp_path / "one.png", (20, 50, 80))
    shared = paint(tmp_path / "shared.png", (80, 50, 20))
    assert run_look(env, "set-wallpaper", str(one), "--output", "DP-1").returncode == 0
    awww_log.unlink()
    assert run_look(env, "record-wallpaper", str(shared), "--mode", "dark", "--no-apply").returncode == 0
    status = json.loads(run_look(env, "status").stdout)
    assert status["state"]["wallpaper"] == str(shared)
    saved = json.loads((tmp_path / "state/kuwai/wallpapers.json").read_text())
    assert saved["default"] == str(shared) and not saved["screens"]
    assert not awww_log.exists()


def run_wall(env, *args):
    return subprocess.run([str(ROOT / "bin/kuwai-wall"), *args], env=env, capture_output=True, text=True, timeout=30)


def test_restore_brings_back_every_screen_from_hyde_wall_when_kuwai_kept_none(tmp_path):
    monitors = [
        {"name": "DP-3", "description": "Acer XV272U", "focused": True},
        {"name": "eDP-1", "description": "BOE 0x095F", "focused": False},
    ]
    env, _, awww_log = make_env(tmp_path, monitors)
    custom = paint(tmp_path / "custom.png", (30, 60, 90))
    hyde_pick = paint(tmp_path / "hyde.png", (90, 60, 30))
    state = tmp_path / "state/kuwai"
    state.mkdir(parents=True)
    (state / "wallpapers.json").write_text(json.dumps({"schema": 1, "default": "", "screens": {"Acer XV272U": str(custom)}}))
    hyde_cache = tmp_path / "cache/hyde"
    hyde_cache.mkdir(parents=True)
    (hyde_cache / "wall.set").symlink_to(hyde_pick)

    r = run_wall(env, "restore")
    assert r.returncode == 0, r.stderr
    log = awww_log.read_text()
    assert f"img -o DP-3 {custom} --transition-type none" in log
    assert f"img -o eDP-1 {hyde_pick} --transition-type none" in log

    awww_log.unlink()
    r = run_wall(env, "restore")
    assert r.returncode == 0, r.stderr
    assert f"img -o DP-3 {custom} --transition-type none" in awww_log.read_text()


def test_day_night_pairs_keep_the_old_file_shape_until_set(tmp_path):
    monitors = [
        {"name": "DP-3", "description": "Acer XV272U", "focused": True},
        {"name": "eDP-1", "description": "BOE 0x095F", "focused": False},
    ]
    env, _, _ = make_env(tmp_path, monitors)
    one = paint(tmp_path / "one.png", (20, 50, 80))
    assert run_look(env, "set-wallpaper", str(one), "--no-apply").returncode == 0
    saved = json.loads((tmp_path / "state/kuwai/wallpapers.json").read_text())
    assert "dayNight" not in saved
    listed = json.loads(run_look(env, "list").stdout)
    assert listed["dayNight"] == {"default": {"day": "", "night": ""}, "screens": {}}


def test_day_night_pairs_switch_each_screen_at_the_boundary(tmp_path):
    monitors = [
        {"name": "DP-3", "description": "Acer XV272U", "focused": True},
        {"name": "eDP-1", "description": "BOE 0x095F", "focused": False},
        {"name": "HDMI-A-1", "description": "Dell U2720Q", "focused": False},
    ]
    env, _, awww_log = make_env(tmp_path, monitors)
    sunrise = paint(tmp_path / "sunrise.png", (220, 140, 80))
    dusk = paint(tmp_path / "dusk.png", (12, 16, 28))
    acer_day = paint(tmp_path / "acer-day.png", (200, 200, 120))
    fixed = paint(tmp_path / "fixed.png", (40, 40, 40))

    assert run_look(env, "set-wallpaper", str(fixed), "--output", "HDMI-A-1", "--no-apply").returncode == 0
    for phase, image, extra in (("day", sunrise, []), ("night", dusk, []), ("day", acer_day, ["--output", "DP-3"])):
        r = run_look(env, "set-day-night", phase, str(image), *extra)
        assert r.returncode == 0, r.stderr

    saved = json.loads((tmp_path / "state/kuwai/wallpapers.json").read_text())
    assert saved["dayNight"]["default"] == {"day": str(sunrise), "night": str(dusk)}
    assert saved["dayNight"]["screens"] == {"Acer XV272U": {"day": str(acer_day), "night": ""}}
    listed = json.loads(run_look(env, "list").stdout)
    assert listed["dayNight"]["screens"] == {"DP-3": {"day": str(acer_day), "night": ""}}

    day = json.loads(run_look(env, "variant", "day").stdout)
    assert day["path"] == str(sunrise)
    assert day["outputs"] == ["eDP-1"]
    assert day["perOutput"] == {"DP-3": str(acer_day), "eDP-1": str(sunrise)}
    assert day["current"] is False

    awww_log.write_text("")
    assert run_look(env, "apply-variant", day["path"], "--boundary", "2026-12-09:day").returncode == 0
    log = awww_log.read_text()
    assert f"img -o DP-3 {acer_day} --transition-type none" in log
    assert f"img -o eDP-1 {sunrise} --transition-type none" in log
    assert "HDMI-A-1" not in log
    saved = json.loads((tmp_path / "state/kuwai/wallpapers.json").read_text())
    assert saved["default"] == str(sunrise)
    assert saved["screens"] == {"Acer XV272U": str(acer_day), "Dell U2720Q": str(fixed)}
    assert (tmp_path / "state/kuwai/wallpaper").resolve() == acer_day

    night = json.loads(run_look(env, "variant", "night").stdout)
    assert night["path"] == str(dusk)
    assert sorted(night["outputs"]) == ["DP-3", "eDP-1"]
    assert "perOutput" not in night
    awww_log.write_text("")
    assert run_look(env, "apply-variant", night["path"], "--boundary", "2026-12-09:night").returncode == 0
    assert f"img -o DP-3,eDP-1 {dusk} --transition-type none" in awww_log.read_text()
    saved = json.loads((tmp_path / "state/kuwai/wallpapers.json").read_text())
    assert saved["screens"] == {"Dell U2720Q": str(fixed)}

    assert run_look(env, "set-day-night", "day", "--clear", "--output", "DP-3").returncode == 0
    assert run_look(env, "set-day-night", "night", "--clear").returncode == 0
    saved = json.loads((tmp_path / "state/kuwai/wallpapers.json").read_text())
    assert saved["dayNight"] == {"default": {"day": str(sunrise), "night": ""}, "screens": {}}


def test_a_pair_that_comes_with_kuwai_changes_with_the_sun(tmp_path):
    env, _, awww_log = make_env(tmp_path, [{"name": "eDP-1", "description": "BOE 0x095F", "focused": True}])
    walls = {w["name"]: w["path"] for w in json.loads(run_look(env, "list").stdout)["wallpapers"]}
    for pair, date in (("Mountain", "2026-12-09"), ("Kanazawa", "2026-12-10")):
        for phase in ("day", "night"):
            assert run_look(env, "set-day-night", phase, walls[f"{pair}, {phase}"]).returncode == 0
        for phase in ("day", "night"):
            plan = json.loads(run_look(env, "variant", phase).stdout)
            assert plan["path"] == walls[f"{pair}, {phase}"] and plan["outputs"] == ["eDP-1"]
        awww_log.write_text("")
        assert run_look(env, "apply-variant", plan["path"], "--boundary", f"{date}:night").returncode == 0
        assert f"img -o eDP-1 {walls[f'{pair}, night']} " in awww_log.read_text()


def test_a_screen_pair_alone_switches_without_a_shared_picture(tmp_path):
    monitors = [
        {"name": "DP-3", "description": "Acer XV272U", "focused": False},
        {"name": "eDP-1", "description": "BOE 0x095F", "focused": True},
    ]
    env, _, awww_log = make_env(tmp_path, monitors)
    acer_night = paint(tmp_path / "acer-night.png", (10, 10, 30))
    assert run_look(env, "set-day-night", "night", str(acer_night), "--output", "DP-3").returncode == 0
    plan = json.loads(run_look(env, "variant", "night").stdout)
    assert plan["path"] == "" and plan["outputs"] == []
    assert plan["perOutput"] == {"DP-3": str(acer_night)}
    assert run_look(env, "apply-variant", "", "--boundary", "2026-12-09:night").returncode == 0
    assert f"img -o DP-3 {acer_night} --transition-type none" in awww_log.read_text()
    saved = json.loads((tmp_path / "state/kuwai/wallpapers.json").read_text())
    assert saved["screens"] == {"Acer XV272U": str(acer_night)} and saved["default"] == ""
