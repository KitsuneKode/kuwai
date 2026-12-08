"""kuwai-done: once-only markers, kept where they can't be steered outside their folder."""
import os
import re

import pytest

from installer_kit import BIN, base_env, fakes, run  # noqa: F401

DONE = BIN / "kuwai-done"


@pytest.fixture
def env(tmp_path, fakes):
    home = tmp_path / "home"
    home.mkdir()
    return base_env(fakes, home, XDG_STATE_HOME=tmp_path / "state")


def done_dir(env):
    return os.path.join(env["XDG_STATE_HOME"], "kuwai", "done")


def test_mark_check_list_clear_round_trip(env):
    assert run([DONE, "check", "installer-10"], env).returncode == 1
    assert run([DONE, "mark", "installer-10"], env).returncode == 0
    assert run([DONE, "check", "installer-10"], env).returncode == 0
    stamp = open(os.path.join(done_dir(env), "installer-10")).read().strip()
    assert re.match(r"^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}", stamp)
    listed = run([DONE, "list"], env).stdout.splitlines()
    assert [l.split("\t")[0] for l in listed] == ["installer-10"]
    assert run([DONE, "clear", "installer-10"], env).returncode == 0
    assert run([DONE, "check", "installer-10"], env).returncode == 1
    assert oct(os.stat(done_dir(env)).st_mode & 0o777) == "0o700"


@pytest.mark.parametrize("name", ["../escape", "a/b", "..", ".hidden", "Upper", "x" * 65, "-rf", "a b", "a*", ""])
def test_names_that_could_leave_the_folder_are_refused(env, tmp_path, name):
    for cmd in ("check", "mark", "clear"):
        r = run([DONE, cmd, name], env)
        assert r.returncode == 2, (cmd, name, r.stdout, r.stderr)
    r = run([DONE, "ensure", name, "--", "true"], env)
    assert r.returncode == 2
    assert not (tmp_path / "escape").exists()
    assert not os.path.exists(os.path.join(env["XDG_STATE_HOME"], "kuwai", "escape"))
    assert not os.path.isdir(done_dir(env)) or os.listdir(done_dir(env)) == []


def test_ensure_runs_once_and_only_marks_success(env, tmp_path):
    counter = tmp_path / "count"
    cmd = ["sh", "-c", 'echo x >> "$1"', "sh", str(counter)]
    assert run([DONE, "ensure", "first-run-welcome", "--", *cmd], env).returncode == 0
    assert run([DONE, "ensure", "first-run-welcome", "--", *cmd], env).returncode == 0
    assert counter.read_text() == "x\n"
    r = run([DONE, "ensure", "first-run-gtk", "--", "false"], env)
    assert r.returncode != 0
    assert run([DONE, "check", "first-run-gtk"], env).returncode == 1


def test_clear_by_prefix_leaves_the_others(env):
    for name in ("installer-00-preflight", "installer-system", "full-install"):
        run([DONE, "mark", name], env)
    assert run([DONE, "clear", "--prefix", "installer-"], env).returncode == 0
    names = [l.split("\t")[0] for l in run([DONE, "list"], env).stdout.splitlines()]
    assert names == ["full-install"]
    for bad in ("../", "*", "", "a/b"):
        assert run([DONE, "clear", "--prefix", bad], env).returncode == 2
    assert run([DONE, "check", "full-install"], env).returncode == 0


def test_a_linked_marker_folder_is_refused(env, tmp_path):
    elsewhere = tmp_path / "elsewhere"
    elsewhere.mkdir()
    os.makedirs(os.path.dirname(done_dir(env)), exist_ok=True)
    os.symlink(elsewhere, done_dir(env))
    r = run([DONE, "mark", "full-install"], env)
    assert r.returncode == 1
    assert list(elsewhere.iterdir()) == []


def test_a_linked_marker_is_not_done(env, tmp_path):
    run([DONE, "mark", "real"], env)
    os.symlink(os.path.join(done_dir(env), "real"), os.path.join(done_dir(env), "fake"))
    assert run([DONE, "check", "fake"], env).returncode == 1
