"""bin/kuwai-keys: your own chords for kuwai's shortcuts, in a file updates never touch."""
import json
import stat
import subprocess
from pathlib import Path

BIN = Path(__file__).resolve().parents[1] / "bin" / "kuwai-keys"


def run(tmp_path, *args):
    env = {"PATH": "/usr/bin:/bin", "XDG_CONFIG_HOME": str(tmp_path), "XDG_RUNTIME_DIR": str(tmp_path)}
    return subprocess.run([str(BIN), *args, "--no-apply"], env=env, capture_output=True, text=True, timeout=10)


def listed(tmp_path):
    r = run(tmp_path, "list", "--json")
    assert r.returncode == 0, r.stderr
    return json.loads(r.stdout)


def test_set_reset_and_the_file(tmp_path):
    assert listed(tmp_path) == {}
    assert run(tmp_path, "set", "SUPER+E", "SUPER + CTRL + E", "Files").returncode == 0
    assert listed(tmp_path) == {"SUPER+E": {"keys": "SUPER + CTRL + E", "text": "Files"}}
    f = tmp_path / "kuwai" / "keys.tsv"
    assert f.read_text() == "SUPER+E\tSUPER + CTRL + E\tFiles\n"
    assert stat.S_IMODE(f.stat().st_mode) == 0o600
    assert run(tmp_path, "reset", "SUPER+E").returncode == 0
    assert listed(tmp_path) == {}


def test_a_workspace_key_moves_by_keycode_and_none_is_allowed(tmp_path):
    r = run(tmp_path, "set", "SUPER+CODE:10", "SUPER + CTRL + code:10", "Workspace 1", "SUPER+T", "", "Terminal")
    assert r.returncode == 0, r.stderr
    assert listed(tmp_path) == {"SUPER+CODE:10": {"keys": "SUPER + CTRL + code:10", "text": "Workspace 1"},
                                "SUPER+T": {"keys": "", "text": "Terminal"}}


def test_the_default_chord_again_is_a_reset(tmp_path):
    run(tmp_path, "set", "SUPER+E", "SUPER + CTRL + E", "Files")
    assert run(tmp_path, "set", "SUPER+E", "SUPER + E", "Files").returncode == 0
    assert listed(tmp_path) == {}


def test_bad_input_changes_nothing(tmp_path):
    run(tmp_path, "set", "SUPER+E", "SUPER + CTRL + E", "Files")
    for args in (["set", "SUPER+E", "SUPER + E + SHIFT", "Files"], ["set", "SUPER+E", "SUPER + $(reboot)", "Files"],
                 ["set", "super e", "SUPER + E", "Files"], ["set", "SUPER+E", "SUPER + SUPER + E", "Files"],
                 ["set", "SUPER+E", "SUPER + CTRL + E"], ["nope"]):
        assert run(tmp_path, *args).returncode == 2, args
    assert listed(tmp_path) == {"SUPER+E": {"keys": "SUPER + CTRL + E", "text": "Files"}}


def test_two_actions_on_one_chord_are_refused(tmp_path):
    run(tmp_path, "set", "SUPER+E", "SUPER + CTRL + E", "Files")
    r = run(tmp_path, "set", "SUPER+T", "CTRL + SUPER + E", "Terminal")
    assert r.returncode == 2 and "two actions" in r.stderr
    assert run(tmp_path, "set", "SUPER+T", "SUPER + CTRL + E", "Terminal", "SUPER+E", "", "Files").returncode == 0


def test_names_cannot_break_lines(tmp_path):
    run(tmp_path, "set", "SUPER+E", "SUPER + CTRL + E", "Files\tand\nmore")
    assert (tmp_path / "kuwai" / "keys.tsv").read_text().count("\n") == 1
    assert run(tmp_path, "reset-all").returncode == 0
    assert listed(tmp_path) == {}


def test_a_hand_edited_bad_line_is_skipped(tmp_path):
    d = tmp_path / "kuwai"
    d.mkdir()
    (d / "keys.tsv").write_text("SUPER+E\tSUPER + CTRL + E\tFiles\ngarbage\nSUPER+T\tSUPER + ; rm\tTerminal\n")
    assert listed(tmp_path) == {"SUPER+E": {"keys": "SUPER + CTRL + E", "text": "Files"}}


def test_a_bare_key_is_refused_and_lock_keeps_a_chord(tmp_path):
    for keys in ("Return", "A", "SHIFT + A", "code:36"):
        assert run(tmp_path, "set", "SUPER+E", keys, "Files").returncode == 2, keys
    assert run(tmp_path, "set", "SUPER+E", "F7", "Files").returncode == 0
    r = run(tmp_path, "set", "SUPER+L", "", "Lock")
    assert r.returncode == 2 and "Lock" in r.stderr
    assert run(tmp_path, "set", "SUPER+L", "SUPER + ALT + L", "Lock").returncode == 0


def test_edits_at_the_same_time_all_land(tmp_path):
    env = {"PATH": "/usr/bin:/bin", "XDG_CONFIG_HOME": str(tmp_path), "XDG_RUNTIME_DIR": str(tmp_path)}
    keys = [f"SUPER + CTRL + ALT + F{n}" for n in range(1, 13)] + [f"SUPER + CTRL + SHIFT + F{n}" for n in range(1, 9)]
    procs = [subprocess.Popen([str(BIN), "set", f"SUPER+F{n}", k, f"Action {n}", "--no-apply"], env=env,
                              stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL) for n, k in enumerate(keys)]
    assert all(p.wait(timeout=30) == 0 for p in procs)
    lines = (tmp_path / "kuwai/keys.tsv").read_text().splitlines()
    assert len([l for l in lines if l.strip()]) == len(keys), "every concurrent edit was kept"


def test_digits_are_the_same_as_physical_keys(tmp_path):
    for n in range(1, 11):
        key = str(n % 10)
        physical = f"code:{9 + n}"
        assert run(tmp_path, "set", "SUPER+E", f"SUPER + {physical}", "Files").returncode == 0
        assert run(tmp_path, "set", "SUPER+T", f"SUPER + {key}", "Terminal").returncode == 2
        assert run(tmp_path, "set", f"SUPER+{key}", "CTRL + U", "Workspace").returncode == 0
        assert f"SUPER+{physical.upper()}" in listed(tmp_path)
        assert run(tmp_path, "set", f"SUPER+{physical.upper()}", f"SUPER + {key}", "Workspace").returncode == 0
        assert list(listed(tmp_path)) == ["SUPER+E"]


def test_protect_lock_and_hold_destinations(tmp_path):
    (tmp_path / "kuwai").mkdir()
    (tmp_path / "kuwai/palette.json").write_text(json.dumps([
        {"aid": "CTRL+F12", "fixed": True}, {"aid": "SUPER+ALT+L", "text": "Lock"}
    ]))
    for key in ("SUPER + L", "SUPER + ALT + L", "F9", "F10", "CTRL + F12"):
        assert run(tmp_path, "set", "SUPER+E", key, "Files").returncode == 2
    for aid in ("F9", "F10", "CTRL+F12"):
        assert run(tmp_path, "set", aid, "SUPER + E", "Hold").returncode == 2
    assert run(tmp_path, "set", "SUPER+L", "", "Renamed").returncode == 2
    assert listed(tmp_path) == {}


def test_caffeine_shortcut_commands(tmp_path):
    qs = tmp_path / "qs"
    qs.write_text('#!/bin/sh\nif [ "$4" = call ]; then shift 4; printf "%s\\n" "$@"; fi\n')
    qs.chmod(0o755)
    env = {"HOME": str(tmp_path), "PATH": f"{tmp_path}:/usr/bin:/bin", "XDG_RUNTIME_DIR": str(tmp_path)}

    def caffeine(args):
        return subprocess.run([BIN.with_name("kuwai-ctl"), "caffeine", *args.split()],
                              env=env, capture_output=True, text=True, timeout=5)

    commands = {"": ["toggle"], "on": ["on", ""], "off": ["off"], "status": ["status"],
                "stay": ["stay", "toggle"], "stay on": ["stay", "on"], "stay off": ["stay", "off"],
                "present": ["present", ""]}
    for span in ("1h", "until", "charging"):
        for verb in ("on", "stay", "stay on", "present"):
            commands[f"{verb} {span}"] = [verb.split()[0], span]
    for args, expected in commands.items():
        result = caffeine(args)
        assert result.returncode == 0 and result.stdout.splitlines() == ["caffeine", *expected], (args, result)
    for args in ("stay 10d", "on later", "stay on off", "present now", "stay off until", "stay on 1h extra"):
        result = caffeine(args)
        assert result.returncode == 2 and not result.stdout and "charging" in result.stderr, args


def test_screenshot_shortcuts_never_capture_while_locked(tmp_path):
    runtime = tmp_path / "kuwai"
    runtime.mkdir()
    (runtime / "locked-test").touch()
    shot = tmp_path / "kuwai-shot"
    shot.write_bytes(BIN.with_name("kuwai-shot").read_bytes())
    shot.chmod(0o755)
    for name in ("kuwai-reaper", "grim", "slurp", "wl-copy", "hyprctl"):
        command = tmp_path / name
        command.write_text('#!/bin/sh\ntouch "$HOME/called"\nexit 1\n')
        command.chmod(0o755)
    env = {"HOME": str(tmp_path), "PATH": f"{tmp_path}:/usr/bin:/bin",
           "XDG_RUNTIME_DIR": str(tmp_path), "HYPRLAND_INSTANCE_SIGNATURE": "test"}
    for mode in ("all", "monitor", "delay", "area", "annotate", "quick", "freeze", "window", "ocr", "scroll"):
        subprocess.run([shot, mode], env=env, timeout=5, check=True)
        assert not (tmp_path / "called").exists() and not (tmp_path / "Pictures").exists(), mode


def test_lock_during_capture_discards_pixels(tmp_path):
    (tmp_path / "kuwai").mkdir()
    grim = tmp_path / "grim"
    grim.write_text('#!/bin/sh\nprintf pixels > "$1"\ntouch "$HOME/kuwai/locked-test"\n')
    grim.chmod(0o755)
    copy = tmp_path / "wl-copy"
    copy.write_text('#!/bin/sh\ntouch "$HOME/copied"\n')
    copy.chmod(0o755)
    env = {"HOME": str(tmp_path), "PATH": f"{tmp_path}:/usr/bin:/bin", "KUWAI_SHOT_ENGINE": "grim",
           "XDG_RUNTIME_DIR": str(tmp_path), "HYPRLAND_INSTANCE_SIGNATURE": "test"}
    subprocess.run([BIN.with_name("kuwai-shot"), "all"], env=env, timeout=5, check=True)
    assert (tmp_path / "kuwai/locked-test").exists()
    assert not list(tmp_path.rglob("*.png")) and not (tmp_path / "copied").exists()


def given(tmp_path):
    return json.loads(run(tmp_path, "given", "--json").stdout)


def test_a_launcher_result_gets_and_loses_its_own_chord(tmp_path):
    assert given(tmp_path) == {}
    assert run(tmp_path, "give", "SUPER + CTRL + ALT + 7", "app:org.kde.dolphin", "Dolphin").returncode == 0
    f = tmp_path / "kuwai" / "launch-keys.tsv"
    assert f.read_text() == "SUPER + CTRL + ALT + 7\tapp:org.kde.dolphin\tDolphin\n"
    assert stat.S_IMODE(f.stat().st_mode) == 0o600
    assert run(tmp_path, "give", "SUPER + F12", "app:org.kde.dolphin", "Dolphin").returncode == 0
    assert given(tmp_path) == {"app:org.kde.dolphin": {"keys": "SUPER + F12", "text": "Dolphin"}}
    assert run(tmp_path, "take", "app:org.kde.dolphin").returncode == 0
    assert given(tmp_path) == {}
    assert listed(tmp_path) == {}


def test_a_chord_in_use_or_malformed_is_never_given(tmp_path):
    (tmp_path / "kuwai").mkdir()
    (tmp_path / "kuwai" / "palette.json").write_text(json.dumps([
        {"kind": "bind", "aid": "SUPER+E", "keys": "SUPER + E", "text": "Files"},
        {"kind": "bind", "aid": "SUPER+L", "keys": "SUPER + L", "text": "Lock"},
        {"kind": "bind", "aid": "F10", "keys": "F10", "text": "Talk", "fixed": True}]))
    assert run(tmp_path, "give", "SUPER + F12", "action:Notes", "Notes").returncode == 0
    for args, why in ((["SUPER + E", "app:kitty", "kitty"], "taken by Files"), (["SUPER + L", "app:kitty", "kitty"], "Lock"),
                      (["F10", "app:kitty", "kitty"], "hold"), (["SUPER + F12", "app:kitty", "kitty"], "already opens"),
                      (["K", "app:kitty", "kitty"], "not a chord"), (["SUPER + F11", "$(reboot)", "x"], "not something"),
                      (["SUPER + F11", "app:a\tb", "x"], "not something")):
        r = run(tmp_path, "give", *args)
        assert r.returncode == 2 and why in r.stderr, (args, r.stderr)
    assert list(given(tmp_path)) == ["action:Notes"]


def test_a_chord_an_action_left_can_be_given(tmp_path):
    (tmp_path / "kuwai").mkdir()
    (tmp_path / "kuwai" / "palette.json").write_text(json.dumps([{"kind": "bind", "aid": "SUPER+E", "keys": "SUPER + E", "text": "Files"}]))
    assert run(tmp_path, "set", "SUPER+E", "SUPER + CTRL + E", "Files").returncode == 0
    assert run(tmp_path, "give", "SUPER + CTRL + E", "app:kitty", "kitty").returncode == 2
    assert run(tmp_path, "give", "SUPER + E", "app:kitty", "kitty").returncode == 0
