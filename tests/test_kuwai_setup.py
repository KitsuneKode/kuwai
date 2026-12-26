import json
import os
import pty
import stat
import subprocess
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[1]


def setup(tmp_path, keys, *args, link=None, digest=None):
    repo = tmp_path / "repo"
    repo.mkdir()
    (repo / "install.sh").write_text("exit 1")
    keys.git(repo, "init", "-q")
    if link:
        name, target = link
        path = repo / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.symlink_to(target)
    keys.git(repo, "add", ".")
    keys.git(repo, "commit", "-qm", "fixture")
    keys.release(repo, "v1.2.3", digest=digest)
    keys.signers(tmp_path / "release-signers", keys.mine)
    tools = tmp_path / "bin"
    tools.mkdir()
    for name in ("kuwai-setup", "kuwai-verify"):
        (tools / name).write_bytes((ROOT / "bin" / name).read_bytes())
    return subprocess.run(["bash", tools / "kuwai-setup", "--prepare-sync", "--source", repo, *args],
                          env={"PATH": "/usr/bin:/bin", "HOME": str(tmp_path)}, text=True, capture_output=True,
                          timeout=30)


def test_private_stage(tmp_path, release_keys):
    r = setup(tmp_path, release_keys)
    assert r.returncode == 0, r.stderr
    tree = Path(json.loads(r.stdout)["stage"])
    assert (tree / "install.sh").is_file()
    for folder in (tree, tree.parent, tree.parent.parent):
        assert stat.S_IMODE(folder.stat().st_mode) == 0o700


@pytest.mark.parametrize("link", [("link", "install.sh"), ("escape", "../../outside"),
                                  ("bin/compat/alias", "/bin/sh"), ("bin/compat/alias", "../kuwai/../../escape")])
def test_signed_link_refused(tmp_path, release_keys, link):
    r = setup(tmp_path, release_keys, link=link)
    assert r.returncode and "unsafe link" in r.stderr
    assert not list((tmp_path / ".cache/kuwai/releases").iterdir())


def test_digest_mismatch_refused(tmp_path, release_keys):
    r = setup(tmp_path, release_keys, digest="0" * 64)
    assert r.returncode and "aren't the ones its signature names" in r.stderr
    assert not list((tmp_path / ".cache/kuwai/releases").iterdir())


def test_tag_never_chooses_temp_path(tmp_path, release_keys):
    r = setup(tmp_path, release_keys, "--tag", "../../escape")
    assert r.returncode == 2 and not (tmp_path / ".cache").exists()


def test_cache_link_refused(tmp_path, release_keys):
    cache = tmp_path / ".cache/kuwai"
    cache.mkdir(parents=True)
    (cache / "releases").symlink_to(tmp_path)
    r = setup(tmp_path, release_keys)
    assert r.returncode and "linked release cache" in r.stderr


@pytest.mark.parametrize("teed", [True, False])
def test_the_installers_log_does_not_hide_the_terminal_from_sudo(tmp_path, release_keys, teed):
    setup(tmp_path, release_keys)
    fakes = tmp_path / "fakes"
    fakes.mkdir()
    (fakes / "sudo").write_text('#!/bin/sh\necho "$@" >"$HOME/sudo"\n')
    (fakes / "sudo").chmod(0o755)
    env = {"PATH": f"{fakes}:/usr/bin:/bin", "HOME": str(tmp_path)}
    if teed:
        env["KUWAI_LOG_TEED"] = "1"
    ours, theirs = pty.openpty()
    r = subprocess.run(["bash", tmp_path / "bin/kuwai-setup", "--system", "--source", tmp_path / "repo"],
                       env=env, stdin=theirs, text=True, capture_output=True, timeout=30)
    os.close(ours)
    os.close(theirs)
    assert r.returncode == 0, r.stderr
    assert (tmp_path / "sudo").exists() == teed
    assert ("needs sudo and a terminal" in r.stdout) != teed
