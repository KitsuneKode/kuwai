"""What somebody at a keyboard is asked. The installer pipes its phases through a log, so "is there a terminal" is easy to get wrong."""
import os
import pty
import subprocess

from installer_kit import INSTALL, base_env, fakes, machine  # noqa: F401


def select(fakes, machine, tmp_path, answers, **more):
    home = tmp_path / "home"
    home.mkdir()
    chosen = tmp_path / "chosen"
    env = base_env(fakes, home, **machine.env(), KUWAI_SELECTION=str(chosen), KUWAI_TUI_NO_GUM="1", **more)
    ours, theirs = pty.openpty()
    p = subprocess.Popen([INSTALL / "phases/00-preflight.sh", "select"], env=env, stdin=theirs, stdout=theirs, stderr=theirs, close_fds=True)
    os.close(theirs)
    os.write(ours, answers.encode())
    said = b""
    while True:
        try:
            part = os.read(ours, 4096)
        except OSError:
            break
        if not part:
            break
        said += part
    os.close(ours)
    assert p.wait(timeout=20) == 0, said.decode()
    return dict(line.split("=", 1) for line in chosen.read_text().splitlines()), said.decode()


def test_every_choice_is_asked_and_the_answer_kept(fakes, machine, tmp_path):
    kept, said = select(fakes, machine, tmp_path, "minimal\nnone\nn\nn\nn\ny\nn\n")
    assert kept == {"profile": "minimal", "suite": "", "greeter": "off", "plymouth": "off", "tune": "off", "clipboard": "on", "feeds": "off"}
    for asked in ("Package profile", "Companion apps", "login screen", "boot splash", "system/tune", "clipboard history", "Gmail"):
        assert asked in said


def test_yes_asks_nothing(fakes, machine, tmp_path):
    kept, said = select(fakes, machine, tmp_path, "", KUWAI_YES="1", KUWAI_TUI_YES="1")
    assert kept["greeter"] == "on" and "Package profile" not in said
