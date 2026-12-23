"""When the shell can't stay up, one small window offers a way back that needs neither the shell nor a terminal."""
import os
import shutil
import subprocess
from pathlib import Path

import pytest

REPO = Path(__file__).resolve().parents[2]
GIT = ("git", "-c", "user.name=t", "-c", "user.email=t@t", "-c", "commit.gpgsign=false")


def stub(path, body):
    path.write_text("#!/bin/sh\n" + body + "\n")
    path.chmod(0o755)


@pytest.fixture
def desk(tmp_path):
    fake, stable, calls = tmp_path / "fake", tmp_path / "share/kuwai", tmp_path / "calls"
    fake.mkdir()
    (stable / "bin").mkdir(parents=True)
    (stable / "shell").mkdir()
    (stable / "shell/shell.qml").write_text("")
    shutil.copy(REPO / "bin/kuwai-rescue", stable / "bin/kuwai-rescue")
    stub(stable / "bin/kuwai", f'echo "kuwai $*" >>{calls}; [ "$1" != "${{REFUSE:-}}" ] || {{ echo "kuwai: refusing" >&2; exit 1; }}')
    stub(stable / "bin/kuwai-term", f'echo "term" >>{calls}')
    stub(fake / "systemd-run", 'while [ "$1" != -- ]; do shift; done; shift; exec "$@"')
    stub(fake / "hyprland-dialog", f'printf "%s\\n" "$@" >>{tmp_path}/shown; echo "--" >>{tmp_path}/shown; '
                                   f'head -n 1 {tmp_path}/answers; sed -i 1d {tmp_path}/answers')
    subprocess.run([*GIT, "init", "-q", "-b", "stable", str(stable)], check=True)
    subprocess.run([*GIT, "-C", str(stable), "add", "-A"], check=True)
    subprocess.run([*GIT, "-C", str(stable), "commit", "-qm", "one"], check=True)

    def updated():
        subprocess.run([*GIT, "-C", str(stable), "branch", "stable-prev"], check=True)
        subprocess.run([*GIT, "-C", str(stable), "commit", "-q", "--allow-empty", "-m", "two"], check=True)

    def answer(*said, root=stable, refuse=""):
        (tmp_path / "answers").write_text("\n".join(said) + "\n")
        env = {"PATH": f"{fake}:/usr/bin:/bin", "HOME": str(tmp_path), "XDG_DATA_HOME": str(tmp_path / "share"),
               "WAYLAND_DISPLAY": "none", "REFUSE": refuse}
        subprocess.run([str(root / "bin/kuwai-rescue")], env=env, check=False, timeout=20)
        read = lambda p: p.read_text() if p.exists() else ""
        return read(calls), read(tmp_path / "shown")
    return type("Desk", (), {"updated": staticmethod(updated), "answer": staticmethod(answer), "stable": stable, "tmp": tmp_path})


def test_start_it_again_restarts_the_shell(desk):
    calls, shown = desk.answer("Start it again")
    assert calls == "kuwai restart\n"
    assert "Go back" not in shown, "with no earlier version there is nothing to go back to"
    assert "Super + Ctrl + Alt + Backspace" in shown


def test_after_an_update_going_back_comes_first(desk):
    desk.updated()
    calls, shown = desk.answer("Go back a version")
    assert calls == "kuwai rollback\n"
    assert "Go back a version;Start it again;What went wrong" in shown and "updated today at" in shown


def test_what_went_wrong_leaves_the_window_open(desk):
    calls, shown = desk.answer("What went wrong", "Start it again")
    assert calls == "term\nkuwai restart\n" and shown.count("\n--\n") == 2


def test_a_refused_way_back_says_so_and_can_still_start_it(desk):
    desk.updated()
    calls, shown = desk.answer("Go back a version", "Start it again", refuse="rollback")
    assert calls == "kuwai rollback\nkuwai restart\n"
    assert "That didn’t work" in shown and "refusing" in shown


def test_a_test_build_offers_the_stable_version(desk):
    dev = desk.tmp / "dev"
    shutil.copytree(desk.stable / "bin", dev / "bin")
    calls, shown = desk.answer("Use the stable version", root=dev)
    assert calls == "kuwai channel stable\n" and "Start it again;Use the stable version" in shown


def test_closing_it_changes_nothing(desk):
    desk.updated()
    calls, _ = desk.answer("")
    assert calls == ""


def test_the_fallback_opens_it_and_says_it_in_plain_words():
    body = (REPO / "bin/kuwai-shell").read_text().split("fall_back() {", 1)[1].split("\n}", 1)[0]
    assert body.rstrip().endswith('"$KUWAI/bin/kuwai-rescue" >/dev/null 2>&1 </dev/null &')
    assert "QML" not in body.split("else", 1)[0], "the stable version never tells its owner to fix a file"
    assert os.access(REPO / "bin/kuwai-rescue", os.X_OK)
