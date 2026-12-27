import hashlib
import json
import os
import runpy
import shutil
import subprocess
import sys
from pathlib import Path

import pytest


ROOT = Path(__file__).resolve().parents[1]


def test_install_stage_and_system_sync_share_the_manifest(tmp_path):
    stage = tmp_path / "stage"
    stage.mkdir(mode=0o700)
    shutil.copytree(ROOT / "greeter", stage / "greeter")
    (stage / "shell").mkdir()
    for entry in ("shell.qml", "greeter.qml"):
        (stage / "shell" / entry).write_text("import QtQuick\nItem {}\n")
    (stage / "code-revision").write_text("v1.2.3\n")
    modules = stage / "lib/brightness"
    modules.mkdir(parents=True)
    for name in ("brightness-client.py", "brightness.py"):
        shutil.copy2(ROOT / "lib/brightness" / name, modules / name)
    (modules / "untracked.py").write_text("unexpected")
    env = {"PATH": "/usr/bin:/bin", "KUWAI_SYSROOT": str(tmp_path), "HOME": str(tmp_path)}
    dest = tmp_path / "var/lib/kuwai-greeter"
    dest.mkdir(parents=True)
    result = subprocess.run([ROOT / "greeter/sync", "--stage-code", stage], env=env,
                            capture_output=True, text=True, timeout=10, check=True)
    subprocess.run([sys.executable, "-I", ROOT / "greeter/stage.py", "publish", stage, result.stdout.strip()],
                   env=env, capture_output=True, timeout=10, check=True)
    assert (dest / "current").readlink() == Path("generations") / result.stdout.strip()
    assert (dest / "shell").readlink() == Path("current/shell")
    manifest = json.loads((dest / "code-manifest.json").read_text())
    for name in ("brightness.py", "brightness-client.py"):
        path = f"lib/brightness/{name}"
        assert manifest[path] == hashlib.sha256((modules / name).read_bytes()).hexdigest()
        assert (dest / path).stat().st_mode & 0o777 == 0o644
    assert not (dest / "lib/brightness/untracked.py").exists()
    assert (dest / "keys").stat().st_mode & 0o777 == 0o755
    assert not (dest / "home").exists()


def test_generation_switch_and_rollback(tmp_path, monkeypatch):
    stage = runpy.run_path(str(ROOT / "greeter/stage.py"))
    src = tmp_path / "src"
    dest = tmp_path / "dest"
    dest.mkdir()
    shutil.copytree(ROOT / "greeter", src / "greeter")
    (src / "shell").mkdir()
    (src / "greeter/keys").write_text('#!/bin/sh\necho "$0"\n')
    publish = stage["publish"]

    def prepare(version):
        (src / "shell/shell.qml").write_text(version)
        (src / "code-revision").write_text(version)
        folder = tmp_path / version
        return folder, stage["prepare"](src, folder)

    first, old = prepare("first")
    second, new = prepare("second")
    publish(first, dest, tmp_path, old)
    links = {name: (dest / name).lstat().st_ino for name in stage["ENTRIES"]}
    original = stage["active_code"]

    def fail_after_switch(*args):
        base = original(*args)
        if base.name == new:
            assert (dest / "code-revision").read_text() == (dest / "shell/shell.qml").read_text() == "second"
            raise RuntimeError("failed after switch")
        return base

    settled = []
    monkeypatch.setitem(publish.__globals__, "on_disk", lambda top: settled.append((dest / "generations" / new).exists()))
    with monkeypatch.context() as patch:
        patch.setitem(publish.__globals__, "active_code", fail_after_switch)
        with pytest.raises(RuntimeError, match="after switch"):
            publish(second, dest, tmp_path, new)
    assert (dest / "current").resolve().name == old
    assert (dest / "code-revision").read_text() == (dest / "shell/shell.qml").read_text() == "first"
    assert not (dest / "generations" / new).exists()
    publish(second, dest, tmp_path, new)
    assert settled == [False, False], "its files are on the disk before the login screen points at them"
    assert links == {name: (dest / name).lstat().st_ino for name in stage["ENTRIES"]}
    assert (dest / "current").resolve().name == new
    keys = subprocess.check_output([dest / "keys"], text=True, env={"PATH": "/usr/bin:/bin"}).strip()
    assert Path(keys) == dest / "generations" / new / "keys"
    assert stage["check_dest"](dest, tmp_path, os.geteuid()) == Path(keys).parent


@pytest.mark.parametrize("legacy", [False, True])
def test_a_cut_during_the_first_entry_swaps_can_resume(tmp_path, legacy):
    stage = runpy.run_path(str(ROOT / "greeter/stage.py"))
    src, dest = tmp_path / "src", tmp_path / "dest"
    dest.mkdir()
    shutil.copytree(ROOT / "greeter", src / "greeter")
    (src / "shell").mkdir()
    (src / "shell/shell.qml").write_text("new")
    (src / "code-revision").write_text("new")
    folder = tmp_path / "prepared"
    expected = stage["prepare"](src, folder)
    if legacy:
        shutil.copytree(folder, dest, dirs_exist_ok=True)
        (dest / "shell/shell.qml").write_text("old")
    pid = os.fork()
    if not pid:
        def cut(a, b):
            stage["swap"](a, b)
            if b == dest / "keys":
                os._exit(9)
        stage["publish"].__globals__["swap"] = cut
        try:
            stage["publish"](folder, dest, tmp_path, expected)
        finally:
            os._exit(1)
    assert os.waitstatus_to_exitcode(os.waitpid(pid, 0)[1]) == 9
    stage["check_dest"](dest, tmp_path, os.geteuid())
    stage["publish"](folder, dest, tmp_path, expected)
    assert (dest / "current").resolve().name == expected
    assert (dest / "shell/shell.qml").read_text() == "new"
    assert not (dest / ".migrating").exists()
