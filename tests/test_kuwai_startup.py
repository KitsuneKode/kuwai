"""What starts when you log in: the list, its switch, and that it never stops or starts anything now."""
import json
import os
from pathlib import Path
import subprocess
import sys

import pytest

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "lib"))
import kuwai_startup as startup  # noqa: E402

SERVICE = "[Unit]\nDescription={about}\n[Service]\nType={type}\nExecStart=/bin/true\n[Install]\nWantedBy=default.target\n"


@pytest.fixture
def home(tmp_path, monkeypatch):
    base = tmp_path / "config/systemd/user"
    (base / "default.target.wants").mkdir(parents=True)
    monkeypatch.setenv("XDG_CONFIG_HOME", str(tmp_path / "config"))
    monkeypatch.setenv("XDG_STATE_HOME", str(tmp_path / "state"))
    monkeypatch.setattr(startup.units, "find", lambda _: {})
    return base


def add(base, name, about="A thing", kind="simple", on=True):
    (base / name).write_text(SERVICE.format(about=about, type=kind))
    if on:
        (base / "default.target.wants" / name).symlink_to(base / name)


class Systemctl:
    def __init__(self, base, code=0):
        self.base, self.code, self.calls = base, code, []

    def __call__(self, argv, **_):
        self.calls.append(argv)
        if self.code == 0:
            link = self.base / "default.target.wants" / argv[-1]
            link.unlink(missing_ok=True)
            if argv[2] == "enable":
                link.symlink_to(self.base / argv[-1])
        return subprocess.CompletedProcess(argv, self.code, "", "")


def test_lists_what_was_added_not_what_belongs_to_the_desktop(home):
    add(home, "ollama.service")
    add(home, "gain.service", kind="oneshot")
    for own in ("kuwai-shell.service", "pipewire.service", "xdg-desktop-portal.service"):
        add(home, own)
    (home / "default.target.wants/gone.service").symlink_to(home / "gone.service")
    rows = startup.items(home)
    assert [(r["name"], r["on"], r["once"]) for r in rows] == [("Gain", True, True), ("Ollama", True, False)]


def test_the_biggest_comes_first(home, monkeypatch):
    add(home, "a.service")
    add(home, "b.service")
    monkeypatch.setattr(startup.units, "find", lambda _: {"a.service": "a", "b.service": "b"})
    monkeypatch.setattr(startup.units, "memory", lambda at: (10, 5) if at == "a" else (100, 0))
    assert [(r["name"], r["bytes"], r["running"]) for r in startup.items(home)] == [("B", 100, True), ("A", 15, True)]


def test_off_counts_from_the_next_login_and_can_be_undone(home, capsys):
    add(home, "ollama.service")
    ctl = Systemctl(home)
    assert startup.main(["off", "ollama"], ctl) == 0
    assert "until then" in capsys.readouterr().out
    assert ctl.calls == [["systemctl", "--user", "disable", "--", "ollama.service"]]
    assert [(r["name"], r["on"]) for r in startup.items(home)] == [("Ollama", False)]
    assert startup.main(["on", "ollama.service"], ctl) == 0
    assert startup.items(home)[0]["on"] and startup.turned_off() == []
    assert not any("--now" in c for c in ctl.calls)


def test_a_refusal_changes_nothing(home, capsys):
    add(home, "ollama.service")
    assert startup.main(["off", "ollama"], Systemctl(home, code=1)) == 1
    assert "Nothing changed" in capsys.readouterr().err
    assert startup.items(home)[0]["on"] and startup.turned_off() == []


def test_a_service_that_could_not_be_turned_back_on_is_left_alone(home, capsys):
    add(home, "odd.service")
    (home / "odd.service").write_text("[Service]\nExecStart=/bin/true\n")
    ctl = Systemctl(home)
    assert startup.main(["off", "odd"], ctl) == 1
    assert ctl.calls == [] and "Nothing changed" in capsys.readouterr().err


def test_unknown_unclear_and_wrong_words(home, capsys):
    add(home, "sync-one.service")
    add(home, "sync-two.service")
    ctl = Systemctl(home)
    assert startup.main(["off", "sync"], ctl) == 1
    assert startup.main(["off", "nothing"], ctl) == 1
    assert startup.main(["stop", "sync-one"], ctl) == 2
    assert ctl.calls == []


def test_a_broken_note_of_what_is_off_is_ignored(home):
    startup.remembered().parent.mkdir(parents=True)
    for text in ("{", "7", json.dumps(["../x.service", "kuwai-shell.service", 3])):
        startup.remembered().write_text(text)
        assert startup.turned_off() == []


def test_the_command_runs_on_an_empty_home(tmp_path):
    env = {"HOME": str(tmp_path), "PATH": os.environ["PATH"], "XDG_RUNTIME_DIR": str(tmp_path)}
    r = subprocess.run([str(ROOT / "bin/kuwai"), "startup"], env=env, capture_output=True, text=True, timeout=20)
    assert (r.returncode, r.stdout) == (0, "Nothing you added starts when you log in.\n")
