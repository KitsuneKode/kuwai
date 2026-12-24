"""`kuwai import`: a saved machine is shown in groups and put back after a yes; the file is never trusted."""
import importlib.machinery
import importlib.util
import json
import os
from pathlib import Path
import stat
import subprocess
import sys

import pytest

ROOT = Path(__file__).resolve().parents[1]
MINE = (ROOT / "VERSION").read_text().strip()
SCREENS = [{"id": "dell-u2723qe", "name": "DP-3", "label": "Dell U2723QE", "scale": 1, "rate": 60, "place": "extend"},
           {"id": "built-in", "name": "eDP-1", "label": "Built-in", "scale": 1.6, "rate": 165, "place": "extend"}]


def script(path, text):
    path.write_text("#!/bin/sh\n" + text)
    path.chmod(0o755)


@pytest.fixture
def m(tmp_path, monkeypatch):
    bin_ = tmp_path / "bin"
    bin_.mkdir()
    log = tmp_path / "log"
    script(bin_ / "pacman", 'case "$1" in\n -Qq) printf "bash\\nfirefox\\nyay\\n" ;;\n -Qqe) printf "bash\\nfirefox\\nyay\\n" ;;\n -Qqm) echo yay ;;\n'
           ' -Slq) printf "bash\\nfirefox\\nripgrep\\nmpv\\nnvidia-open\\nlinux-lts\\n" ;;\n *) exit 1 ;;\nesac\n')
    script(bin_ / "flatpak", 'case "$1" in\n list) echo org.gimp.GIMP ;;\n remote-ls) printf "org.gimp.GIMP\\norg.kde.krita\\n" ;;\nesac\n')
    script(bin_ / "systemctl", "exit 0\n")
    screens = tmp_path / "screens.json"
    screens.write_text(json.dumps(SCREENS))
    script(bin_ / "hyprctl", f'echo "$*" >> {log}\ncase "$2" in\n *screens_saved*) cat {screens} ;;\n *confirm*) echo "DP-3: confirmed" ;;\n'
           ' *kuwai.screen\\(*) echo "DP-3: 3840x2160@60 · scale 1" ;;\n *take_state*) echo no ;;\nesac\n')
    script(bin_ / "update", f'echo "$*" >> {log}\necho \'{{"started": true}}\'\n')
    for k in list(os.environ):
        if k.startswith("XDG_") or k == "HYPRLAND_INSTANCE_SIGNATURE":
            monkeypatch.delenv(k)
    monkeypatch.setenv("HOME", str(tmp_path / "home"))
    monkeypatch.setenv("PATH", f"{bin_}:/usr/bin:/bin")
    monkeypatch.setenv("HYPRLAND_INSTANCE_SIGNATURE", "test")
    monkeypatch.setenv("KUWAI_NO_GREETER_SYNC", "1")
    (tmp_path / "home/.config/kuwai").mkdir(parents=True)
    loader = importlib.machinery.SourceFileLoader("kuwai_profile_test", str(ROOT / "bin/kuwai-profile"))
    P = importlib.util.module_from_spec(importlib.util.spec_from_loader(loader.name, loader))
    loader.exec_module(P)
    M = P.kuwai_machine
    monkeypatch.setattr(M, "UPDATE", str(bin_ / "update"))
    monkeypatch.setattr(sys.stdin, "isatty", lambda: True, raising=False)
    monkeypatch.setattr(sys, "stdin", type("Tty", (), {"isatty": lambda self: True})())

    class Box:
        home, folder, calls = tmp_path / "home", tmp_path, staticmethod(lambda: log.read_text() if log.exists() else "")

        def file(self, name="saved.json", **more):
            p = tmp_path / name
            p.write_text(json.dumps({"schema": 1, "kuwaiVersion": MINE, "exportedAt": 1766000000, "packages": {"repo": [], "foreign": []}, **more}))
            return p

        def run(self, path, *answers, flags=()):
            left = list(answers)
            return M.command([str(path), *flags], P.collect_manifest, P.kuwai_version(), ask=lambda q: left.pop(0) if left else "")

        def settings(self):
            p = self.home / ".config/kuwai/settings.json"
            return json.loads(p.read_text()) if p.exists() else {}

        def everything(self):
            return {str(p): p.read_bytes() for p in sorted(tmp_path.rglob("*")) if p.is_file() and p != log}

    box = Box()
    box.M, box.P, box.screens = M, P, screens
    return box


def full(m):
    return m.file(packages={"repo": ["bash", "ripgrep", "nvidia-open"], "foreign": ["yay", "some-aur"]}, flatpaks=["org.kde.krita", "org.gimp.GIMP", "com.evil.App"],
                  settings={"clock24": False, "breakMins": 25}, session={"feature.night_light": "on"},
                  screens=[{"id": "dell-u2723qe", "label": "Dell U2723QE", "scale": 1.5, "rate": 60, "place": "extend"},
                           {"id": "tv", "label": "Living room TV", "scale": 2, "rate": 120, "place": "left"}],
                  keys={"SUPER+E": {"keys": "SUPER + CTRL + E", "text": "Files"}}, launchKeys={"app:firefox": {"keys": "SUPER + CTRL + 8", "text": "Firefox"}})


def test_it_shows_plain_groups_and_changes_nothing_without_a_yes(m, capsys):
    f = full(m)
    before = m.everything()
    assert m.run(f, flags=["--dry-run"]) == 0
    dry = capsys.readouterr().out
    for words in ("Install 1 Arch package: ripgrep", "Install 1 Flatpak app: org.kde.krita", "Dell U2723QE: scale 1 → 1.5", "Living room TV isn't connected",
                  "24-hour time: on → off", "night light: as it came → on", "Files (SUPER+E): SUPER+E → SUPER + CTRL + E", "Open firefox: none → SUPER + CTRL + 8",
                  "nvidia-open", "some-aur", "com.evil.App"):
        assert words in dry
    assert m.everything() == before
    for no in ("", "none", "no"):
        assert m.run(f, no) == 0
        said = capsys.readouterr().out
        assert said.startswith(dry.rstrip()) and "Nothing was changed." in said
    assert m.everything() == before and "kuwai.screen(" not in m.calls() and "start" not in m.calls()


def test_only_the_groups_somebody_picks_are_put_back(m, capsys):
    assert m.run(full(m), "maybe", "settings") == 0
    assert "Type one or more of" in capsys.readouterr().out
    assert m.settings()["clock24"] is False and m.settings()["breakMins"] == 25
    assert (m.home / ".local/state/kuwai/state").read_text() == "feature.night_light=on\n"
    assert not (m.home / ".config/kuwai/keys.tsv").exists() and "kuwai.screen(" not in m.calls() and "start" not in m.calls()


def test_everything_goes_back_and_the_file_beside_it_undoes_it(m, capsys):
    m.home.joinpath(".config/kuwai/settings.json").write_text(json.dumps({"_schemaVersion": 1, "breakMins": 40, "mine": "kept"}))
    f = full(m)
    assert m.run(f, "all", "y") == 0
    calls = m.calls()
    assert "return kuwai.screen('DP-3', 'scale', '1.5')" in calls and "'DP-3', 'confirm'" in calls
    assert "start --add ripgrep --flatpak-add flathub:org.kde.krita" in calls
    assert "later.tv.scale=2\n" in (m.home / ".local/state/kuwai/state").read_text()
    assert (m.home / ".config/kuwai/keys.tsv").read_text() == "SUPER+E\tSUPER + CTRL + E\tFiles\n"
    (kept,) = m.folder.glob("saved-before-*.json")
    assert stat.S_IMODE(kept.stat().st_mode) == 0o600 and str(kept) in capsys.readouterr().out
    assert m.run(kept, "settings, keys, screens") == 0
    assert m.settings() == {"_schemaVersion": 1, "breakMins": 40, "mine": "kept"}
    assert (m.home / ".config/kuwai/keys.tsv").read_text() == "" and (m.home / ".local/state/kuwai/state").read_text() == ""


def test_screens_nobody_confirms_go_back(m, capsys):
    assert m.run(full(m), "screens", "") == 1
    assert "'DP-3', 'revert'" in m.calls() and "confirm" not in m.calls()
    assert "The screens are as they were." in capsys.readouterr().out


@pytest.mark.parametrize("theirs", [{"kuwaiVersion": "99.0.0"}, {"schema": 2}])
def test_a_file_from_a_newer_kuwai_stops(m, capsys, theirs):
    before = m.everything()
    f = m.file(settings={"clock24": False}, **theirs)
    assert m.run(f, "all") == 1
    assert "A newer kuwai saved this machine" in capsys.readouterr().err
    f.unlink()
    assert m.everything() == before


@pytest.mark.parametrize("text", ["", "{", "[]", "null", '{"schema": 1}', '{"schema": true, "packages": {}, "kuwaiVersion": "0.1.0"}', '{"schema":1,"schema":1}',
                                  '{"kind": "kuwai-settings", "settings": {}}', "[" * 100000, '{"schema": 1, "packages": {}, "kuwaiVersion": "$(id)"}'])
def test_what_isnt_a_saved_machine_is_refused(m, capsys, text):
    f = m.folder / "odd.json"
    f.write_text(text)
    assert m.run(f, "all") == 1
    said = capsys.readouterr()
    assert said.out == "" and "Traceback" not in said.err and str(f) not in said.err


def test_a_pipe_a_folder_or_a_huge_file_is_refused(m, capsys):
    os.mkfifo(m.folder / "pipe")
    (m.folder / "big").write_text(" " * (1 << 20) + "{}")
    for name in ("pipe", "big", "home", "gone"):
        assert m.run(m.folder / name, "all") == 1


HOSTILE = {
    "packages": {"repo": ["ripgrep; id", "--config=/tmp/x", "../../etc/passwd", "/tmp/evil.pkg.tar.zst", "$(id)", "mpv\nid", 7, {"a": 1}, "not-in-any-list"],
                 "foreign": ["-rf", "a;b"], "repos": [{"name": "evil", "server": "https://evil"}]},
    "flatpaks": ["https://evil/app.flatpakref", "--user", "evil:org.kde.krita", "org.evil.App"],
    "units": ["kuwai-evil.service"],
    "settings": {"screensaverFolder": "/home/other/Pictures", "bar": "$(id)", "breakMins": "id", "launcherPins": "x", "unknown": "/bin/sh", "assistantOptIn": True, "_schemaVersion": 99},
    "session": {"feature.night_light": "$(id)", "sharing": "0", "wsbase.DP-3": "1", "PATH": "/tmp", "motion": "full\nsharing=0"},
    "screens": [{"id": "x'); os.execute('id", "scale": 1, "rate": 60, "place": "left"}, {"id": "dell-u2723qe", "scale": "1'); os.execute('id", "rate": 60, "place": "left"},
                {"id": "built-in", "scale": 99, "rate": 60, "place": "left"}, {"id": "tv", "scale": 1, "rate": 60, "place": "mirror:$(id)"}, "id"],
    "keys": {"SUPER+E": {"keys": "$(id)", "text": "x"}, "x y": {"keys": "SUPER+J", "text": "x"}, "SUPER+J": {"keys": "SUPER+L", "text": "x"}, "SUPER+L": {"keys": "", "text": "x"},
             "SUPER+K": "id"},
    "launchKeys": {"exec:id": {"keys": "SUPER + CTRL + 8", "text": "x"}, "app:x\nid": {"keys": "SUPER + CTRL + 9", "text": "x"}},
}


def test_a_hostile_file_offers_nothing(m, capsys):
    before = m.everything()
    f = m.file(**HOSTILE)
    assert m.run(f, "all", "y") == 0
    out = capsys.readouterr().out
    assert "Nothing to put back" in out and "Left out" in out
    f.unlink()
    assert m.everything() == before and "start" not in m.calls() and "kuwai.screen(" not in m.calls()


def test_words_from_the_file_cant_touch_the_terminal(m, capsys):
    f = m.file(screens=[{"id": "tv", "label": "\x1b[2J\x1b]0;x\x07TV\u202e\nApps\r", "scale": 1, "rate": 60, "place": "extend"}],
               settings={"notifPrivateSenders": "\x1b[31mred\u2066"}, launchKeys={"app:\u202efirefox": {"keys": "SUPER + CTRL + 8", "text": "x"}})
    assert m.run(f, flags=["--dry-run"]) == 0
    out = capsys.readouterr().out
    assert not [c for c in out if ord(c) < 32 and c != "\n" or c in "\x7f\u202e\u2066"] and "\nApps" not in out


def test_what_makes_the_computer_less_private_is_said_first(m, capsys):
    f = m.file(settings={"clock24": False, "notifPrivacy": "never", "idleLockAc": 0, "updatesAutoRoutine": True}, session={"feature.screenshare_privacy": "off"})
    assert m.run(f, flags=["--dry-run"]) == 0
    out = capsys.readouterr().out
    first = out[out.index("Look at these first"):out.index("24-hour time")]
    assert all(w in first for w in ("Message privacy", "Lock:", "Approve version bumps", "screenshare privacy"))


def test_a_shortcut_two_actions_would_share_is_left_out(m, capsys):
    f = m.file(keys={"SUPER+E": {"keys": "SUPER+CTRL+E", "text": "Files"}, "SUPER+J": {"keys": "SUPER+CTRL+E", "text": "Other"}})
    assert m.run(f, "keys") == 0
    assert "1 shortcut that can't be used here" in capsys.readouterr().out
    assert (m.home / ".config/kuwai/keys.tsv").read_text() == "SUPER+E\tSUPER+CTRL+E\tFiles\n"


def test_nothing_changes_when_the_present_machine_cant_be_written_down(m, monkeypatch, capsys):
    f = full(m)
    before = m.everything()
    real = os.open
    monkeypatch.setattr(m.M.os, "open", lambda p, *a, **k: (_ for _ in ()).throw(PermissionError()) if "-before-" in str(p) else real(p, *a, **k))
    assert m.run(f, "all", "y") == 1
    monkeypatch.undo()
    assert "nothing was changed" in capsys.readouterr().err
    assert m.everything() == before


def test_an_export_comes_back_as_it_was(m, capsys):
    data = m.P.collect_manifest()
    assert [s["id"] for s in data["screens"]] == ["dell-u2723qe", "built-in"] and all("name" not in s for s in data["screens"])
    assert "notifPrivateSenders" not in data["settings"] and data["settings"]["clock24"] is True
    f = m.folder / "now.json"
    f.write_text(json.dumps(data))
    assert m.run(f) == 0
    assert "Nothing to put back" in capsys.readouterr().out


def test_without_a_terminal_it_only_shows(m, tmp_path):
    f = full(m)
    r = subprocess.run([str(ROOT / "bin/kuwai-profile"), "import", str(f)], stdin=subprocess.DEVNULL, capture_output=True, text=True, timeout=60)
    assert r.returncode == 0 and "Nothing was changed. Run this in a terminal" in r.stdout, r.stderr
    assert not list(m.folder.glob("saved-before-*"))
