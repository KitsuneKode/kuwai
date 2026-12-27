"""greeter/sync: what a program running as you may write into the login screen.

The login screen takes the login password, so its code is root's
(greeter/install); sync, which runs as you at every login, copies data only.
A directory from before that split (all yours) keeps working as it did.
"""
import json
import os
import shutil
import stat
import subprocess
import sys
from pathlib import Path

import pytest

REPO = Path(__file__).resolve().parents[2]
SYNC = REPO / "greeter" / "sync"


def run(dest, home):
    env = {"PATH": os.environ["PATH"], "HOME": str(home), "KUWAI_GREETER_DIR": str(dest)}
    return subprocess.run([str(SYNC)], env=env, capture_output=True, text=True)


def home_with_data(tmp_path):
    home = tmp_path / "home"
    (home / ".config/kuwai").mkdir(parents=True)
    (home / ".config/kuwai/settings.json").write_text('{"clock24": true, "weatherLocation": "Home Street", "agentServers": ["x"]}')
    (home / ".face").write_bytes(b"png")
    return home


def test_locked_layout_gets_data_only(tmp_path):
    home = home_with_data(tmp_path)
    dest = tmp_path / "greeter"
    (dest / "home").mkdir(parents=True)
    (dest / "start").write_text("#!/bin/sh\n# root's\n")
    (dest / "shell").mkdir()
    (dest / "shell" / "greeter.qml").write_text("// root's\n")
    os.chmod(dest / "shell", 0o555)
    os.chmod(dest, 0o555)
    try:
        r = run(dest, home)
        assert r.returncode == 0, r.stderr
        assert (dest / "start").read_text() == "#!/bin/sh\n# root's\n"
        assert (dest / "shell" / "greeter.qml").read_text() == "// root's\n"
        assert not (dest / "user").exists() and not (dest / "face").exists()
        assert (dest / "home/.kuwai-user").read_text().strip()
        assert (dest / "home/.face").read_bytes() == b"png"
        assert json.loads((dest / "home/.config/kuwai/settings.json").read_text()) == {"clock24": True}, "display fields only"
        assert not (dest / "home/.config/kuwai/settings.json").stat().st_mode & 0o007, "not readable by everyone"
        assert "still writable" not in r.stderr
    finally:
        os.chmod(dest, 0o755)
        os.chmod(dest / "shell", 0o755)


def test_not_installed_does_nothing(tmp_path):
    home = home_with_data(tmp_path)
    dest = tmp_path / "missing"
    assert run(dest, home).returncode == 0
    assert not dest.exists()


@pytest.mark.skipif(os.geteuid() == 0, reason="as root every folder is writable: the check only applies to the user")
def test_a_login_screen_you_can_write_gets_no_code_and_says_how_to_close_it(tmp_path):
    home = home_with_data(tmp_path)
    dest = tmp_path / "greeter"
    dest.mkdir()
    r = run(dest, home)
    assert r.returncode == 0, r.stderr
    assert "greeter/install --code" in r.stderr
    assert list(dest.iterdir()) == []


@pytest.mark.skipif(os.geteuid() == 0, reason="as root every folder is writable: the check only applies to the user")
def test_the_way_to_close_it_is_one_root_will_run(tmp_path):
    home = home_with_data(tmp_path)
    dest = tmp_path / "greeter"
    dest.mkdir()
    sysroot = tmp_path / "sys"
    lib = sysroot / "usr/local/lib/kuwai"
    lib.mkdir(parents=True)
    env = {"PATH": os.environ["PATH"], "HOME": str(home), "KUWAI_GREETER_DIR": str(dest), "KUWAI_SYSROOT": str(sysroot)}
    r = subprocess.run([str(SYNC)], env=env, capture_output=True, text=True)
    assert f"sudo {REPO}/greeter/install --code --trust-clone" in r.stderr and "trusting" in r.stderr
    (lib / "current").symlink_to("releases/v1.0.0")
    r = subprocess.run([str(SYNC)], env=env, capture_output=True, text=True)
    assert f"sudo {lib}/current/greeter/install --code" in r.stderr and "--trust-clone" not in r.stderr


def test_install_script_keeps_the_code_roots():
    text = (REPO / "greeter" / "install").read_text()
    assert 'own=(-o root -g root); [ -z "$SYS" ] || own=()' in text, "root owns it, outside a stand-in root"
    assert 'install -d -m755 "${own[@]}" "$DEST"' in text
    assert '-o "$USER_NAME" "$DEST/home"' in text
    assert '-o "$USER_NAME" "$DEST"\n' not in text


LUA = shutil.which("lua")
JQ = shutil.which("jq")
CONF = "home/.config/kuwai-greeter.conf"

MONITORS = [
    {"name": "DP-3", "description": "Acer Technologies XV272U X1 7626041D84232", "width": 2560, "height": 1440,
     "refreshRate": 200.0, "x": 1920, "y": 0, "scale": 1, "transform": 0, "currentFormat": "XBGR2101010",
     "disabled": False, "mirrorOf": "none", "colorManagementPreset": "srgb"},
    {"name": "eDP-1", "description": "California Institute of Technology 0x1509", "width": 2560, "height": 1440,
     "refreshRate": 165.00301, "x": 0, "y": 360, "scale": 1.3333334, "transform": 0, "currentFormat": "XRGB8888",
     "disabled": False, "mirrorOf": "none", "colorManagementPreset": "srgb"},
]
HOSTILE = [
    {"name": "HDMI-A-1", "description": 'Evil "]] os.execute("id") --[[', "width": 1920, "height": 1080,
     "refreshRate": 60, "x": 0, "y": 0, "scale": 1, "transform": 0, "currentFormat": "XRGB8888"},
    {"name": "HDMI-A-2", "description": "Two\nlines", "width": 1920, "height": 1080,
     "refreshRate": 60, "x": 0, "y": 0, "scale": 1, "transform": 0},
    {"name": "HDMI-A-3", "description": "Huge", "width": 1e12, "height": 1080,
     "refreshRate": 60, "x": 0, "y": 0, "scale": 1, "transform": 0},
    {"name": "HDMI-A-4", "description": "Strings", "width": "1920", "height": 1080,
     "refreshRate": 60, "x": 0, "y": 0, "scale": 1, "transform": 0},
    {"name": "DP-9", "description": "Turned off", "width": 1920, "height": 1080, "refreshRate": 60,
     "x": 0, "y": 0, "scale": 1, "transform": 0, "disabled": True},
    {"name": "DP-8", "description": "A mirror", "width": 1920, "height": 1080, "refreshRate": 60,
     "x": 0, "y": 0, "scale": 1, "transform": 0, "mirrorOf": "DP-3"},
    {"name": "DP-7", "description": "HDR on", "width": 3840, "height": 2160, "refreshRate": 144,
     "x": 4480, "y": 0, "scale": 1.5, "transform": 0, "currentFormat": "XBGR2101010", "colorManagementPreset": "hdr"},
]


def fake_hyprctl(tmp_path, monitors, options):
    """A hyprctl that answers `-j monitors` and `-j getoption NAME` from fixtures."""
    tools = tmp_path / "tools"
    tools.mkdir(exist_ok=True)
    data = tmp_path / "hyprctl.json"
    data.write_text(json.dumps({"monitors": monitors, "options": options}))
    script = tools / "hyprctl"
    script.write_text(f"""#!{sys.executable}
import json, sys
d = json.load(open({str(data)!r}))
a = [x for x in sys.argv[1:] if x != "-j"]
if a[:1] == ["monitors"]: print(json.dumps(d["monitors"]))
elif a[:1] == ["getoption"]: print(json.dumps({{"option": a[1], "str": d["options"].get(a[1], ""), "set": True}}))
else: sys.exit(1)
""")
    script.chmod(0o755)
    return tools


def locked(tmp_path):
    dest = tmp_path / "greeter"
    (dest / "home").mkdir(parents=True)
    os.chmod(dest, 0o555)
    return dest


def run_with(dest, home, tools=None, hyprland=True):
    env = {"PATH": (str(tools) + ":" if tools else "") + os.environ["PATH"], "HOME": str(home),
           "KUWAI_GREETER_DIR": str(dest)}
    if hyprland:
        env["HYPRLAND_INSTANCE_SIGNATURE"] = "fixture"
    return subprocess.run([str(SYNC)], env=env, capture_output=True, text=True)


def greeter_reads(conf):
    """What greeter/hyprland.lua makes of the file (tests/greeter/parse_conf.lua)."""
    r = subprocess.run([LUA, str(REPO / "tests/greeter/parse_conf.lua"), str(conf)], cwd=REPO,
                       capture_output=True, text=True)
    assert r.returncode == 0, r.stderr
    return r.stdout.splitlines()


@pytest.mark.skipif(JQ is None, reason="jq is not installed")
def test_screens_and_keyboard_from_the_session(tmp_path):
    home = home_with_data(tmp_path)
    dest = locked(tmp_path)
    tools = fake_hyprctl(tmp_path, MONITORS, {"input:kb_layout": "us,de", "input:kb_variant": ",nodeadkeys",
                                              "input:kb_options": "grp:alt_shift_toggle"})
    try:
        r = run_with(dest, home, tools)
        assert r.returncode == 0, r.stderr
        conf = dest / CONF
        lines = [l for l in conf.read_text().splitlines() if not l.startswith("#")]
        assert lines == [
            "kb_layout=us,de", "kb_variant=,nodeadkeys", "kb_options=grp:alt_shift_toggle",
            "monitor=2560x1440@200;1920;0;1;0;8;;Acer Technologies XV272U X1 7626041D84232",
            "monitor=2560x1440@165.003;0;360;1.333333;0;8;;California Institute of Technology 0x1509",
        ]
        assert stat.S_IMODE(conf.stat().st_mode) == 0o640
        assert not list((dest / "home/.config").glob(".kuwai-greeter.*")), "the temporary file is left behind"
        if LUA:
            got = greeter_reads(conf)
            assert got[0] == "monitor desc:Acer Technologies XV272U X1 7626041D84232|2560x1440@200.000|1920x0|1|0||"
            assert got[1].startswith("monitor desc:California Institute of Technology 0x1509|2560x1440@165.003|0x360|1.333333|0||")
            assert got[2] == "monitor |preferred|auto|1|||"
            if os.path.exists("/usr/share/X11/xkb/symbols/de"):
                assert got[3] == "keyboard us,de|,nodeadkeys|grp:alt_shift_toggle"
    finally:
        os.chmod(dest, 0o755)


@pytest.mark.skipif(JQ is None, reason="jq is not installed")
def test_hostile_screens_and_layouts_are_not_written(tmp_path):
    home = home_with_data(tmp_path)
    dest = locked(tmp_path)
    tools = fake_hyprctl(tmp_path, MONITORS[:1] + HOSTILE, {"input:kb_layout": 'us"; reboot; "', "input:kb_variant": "$(id)"})
    try:
        r = run_with(dest, home, tools)
        assert r.returncode == 0, r.stderr
        text = (dest / CONF).read_text()
        assert "kb_" not in text, "a layout with metacharacters was written"
        monitors = [l for l in text.splitlines() if l.startswith("monitor=")]
        assert monitors == [
            "monitor=2560x1440@200;1920;0;1;0;8;;Acer Technologies XV272U X1 7626041D84232",
            "monitor=3840x2160@144;4480;0;1.5;0;8;;HDR on",
        ]
        if LUA:
            got = greeter_reads(dest / CONF)
            assert len(got) == 4 and got[-1] == "keyboard us||", got
    finally:
        os.chmod(dest, 0o755)


def test_keyboard_from_kuwai_state_outside_hyprland(tmp_path):
    home = home_with_data(tmp_path)
    (home / ".local/state/kuwai").mkdir(parents=True)
    (home / ".local/state/kuwai/state").write_text("mode=focus\nkb_layout=de\nkb_variant=nodeadkeys\nkb_switch=caps\n")
    dest = locked(tmp_path)
    try:
        r = run_with(dest, home, hyprland=False)
        assert r.returncode == 0, r.stderr
        lines = [l for l in (dest / CONF).read_text().splitlines() if not l.startswith("#")]
        assert lines == ["kb_layout=de", "kb_variant=nodeadkeys", "kb_options=grp:caps_toggle"]
    finally:
        os.chmod(dest, 0o755)


@pytest.mark.skipif(LUA is None, reason="lua is not installed")
def test_a_tampered_file_falls_back_to_defaults(tmp_path):
    conf = tmp_path / "kuwai-greeter.conf"
    conf.write_text('kb_layout=us\nmonitor=1920x1080@60;0;0;1;0;8;;x"]]..os.execute("id")..[["\n')
    assert greeter_reads(conf) == ["monitor |preferred|auto|1|||", "keyboard us||"]
    assert greeter_reads(tmp_path / "missing.conf") == ["monitor |preferred|auto|1|||", "keyboard us||"]


def test_install_shows_its_plan_and_copies_only_committed_code():
    text = (REPO / "greeter" / "install").read_text()
    assert "--noconfirm" not in text, "pacman shows the packages and asks"
    assert "Go ahead? [y/N]" in text and "Nothing changed." in text
    assert "git -C \"$KUWAI\" archive HEAD shell greeter" in text
    assert "--no-links" in text and "rsync -a" not in text
    assert "uncommitted changes" in text


def test_sync_copies_font_profiles_and_strips_private_settings(tmp_path):
    home = tmp_path / "home"
    (home / ".config/kuwai").mkdir(parents=True)
    (home / ".config/kuwai/settings.json").write_text(json.dumps({
        "clock24": True,
        "fontProfile": "geist",
        "clockFont": "sf-rounded",
        "monoFont": "monolisa",
        "weatherLocation": "Secret",
    }))
    dest = locked(tmp_path)
    try:
        r = run(dest, home)
        assert r.returncode == 0, r.stderr
        got = json.loads((dest / "home/.config/kuwai/settings.json").read_text())
        assert got == {
            "clock24": True,
            "fontProfile": "geist",
            "clockFont": "sf-rounded",
            "monoFont": "monolisa",
        }
    finally:
        os.chmod(dest, 0o755)


def test_repeated_offline_sync_preserves_greeter_group_and_monitor_snapshot(tmp_path):
    home = home_with_data(tmp_path)
    dest = locked(tmp_path)
    existing = dest / CONF
    existing.parent.mkdir()
    existing.write_text(
        "kb_layout=us\n"
        "monitor=1920x1080@60;0;0;1;0;8;;Test display\n"
    )
    greeter_home = dest / "home"
    greeter_home.chmod(0o2750)
    try:
        for _ in range(2):
            result = run_with(dest, home, hyprland=False)
            assert result.returncode == 0, result.stderr
            assert "kb_layout=us\n" in existing.read_text()
            assert "monitor=1920x1080@60;0;0;1;0;8;;Test display\n" in existing.read_text()
            for directory in (greeter_home, existing.parent, existing.parent / "kuwai"):
                assert stat.S_IMODE(directory.stat().st_mode) == 0o2750
            for file in (existing, existing.parent / "kuwai/settings.json", greeter_home / ".kuwai-user"):
                assert stat.S_IMODE(file.stat().st_mode) == 0o640
                assert file.stat().st_gid == greeter_home.stat().st_gid
    finally:
        dest.chmod(0o755)


def test_lock_wallpaper_syncs_and_prunes(tmp_path):
    home = home_with_data(tmp_path)
    dest = locked(tmp_path)
    state_dir = home / ".local/state/kuwai"
    state_dir.mkdir(parents=True)
    lock_src = home / "lock-frame.jpg"
    lock_src.write_bytes(b"jpg-lock-frame")
    (state_dir / "lock-wallpaper").symlink_to(lock_src)
    synced = dest / "home/.local/state/kuwai/lock-wallpaper"
    try:
        r1 = run(dest, home)
        assert r1.returncode == 0, r1.stderr
        assert synced.is_file() and not synced.is_symlink()
        assert synced.read_bytes() == b"jpg-lock-frame"
        (state_dir / "lock-wallpaper").unlink()
        r2 = run(dest, home)
        assert r2.returncode == 0, r2.stderr
        assert not synced.exists()
    finally:
        dest.chmod(0o755)


def test_sync_copies_per_screen_wallpapers_and_uses_flock(tmp_path):
    dest = tmp_path / "greeter"
    home = tmp_path / "home"
    (dest / "home").mkdir(parents=True)
    look_dir = home / ".local" / "state" / "kuwai" / "look"
    look_dir.mkdir(parents=True)
    (look_dir / "screens.json").write_text('{"DP-3":"/tmp/a.jpg"}\n', encoding="utf-8")
    dest.chmod(0o555)
    try:
        r = run(dest, home)
        assert r.returncode == 0, r.stderr
        copied = dest / "home" / ".local" / "state" / "kuwai" / "look" / "screens.json"
        assert copied.is_file()
        assert "DP-3" in copied.read_text(encoding="utf-8")
    finally:
        dest.chmod(0o755)


def test_power_cut_before_account_publication_preserves_the_name(tmp_path, monkeypatch):
    home = home_with_data(tmp_path)
    dest = tmp_path / "greeter"
    (dest / "home").mkdir(parents=True)
    name = dest / "home/.kuwai-user"
    name.write_text("previous\n")
    tools = tmp_path / "tools"
    tools.mkdir()
    fail = tools / "sync"
    fail.write_text("#!/bin/sh\nexit 1\n")
    fail.chmod(0o755)
    monkeypatch.setenv("PATH", f"{tools}:/usr/bin:/bin")
    dest.chmod(0o555)
    try:
        result = run(dest, home)
        assert result.returncode and name.read_text() == "previous\n"
    finally:
        dest.chmod(0o755)
