"""The Computers helper against a real sshd and tmux, in a jail with its own home, users, network and /tmp."""
import json
import shutil
import subprocess
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[2]
JAIL = ROOT / "tests/helpers/computers_jail.py"
NEEDED = ("bwrap", "sshd", "ssh", "ssh-keygen", "tmux", "tar")


def usable():
    return all(shutil.which(n) for n in NEEDED) and subprocess.run(
        ["bwrap", "--unshare-all", "--ro-bind", "/", "/", "true"], capture_output=True).returncode == 0


pytestmark = pytest.mark.skipif(not usable(), reason="needs bubblewrap, sshd and tmux")


def inside(tmp_path, part):
    uid = tmp_path.stat().st_uid
    (tmp_path / "passwd").write_text(f"tester:x:{uid}:{uid}::/home/tester:/bin/bash\n")
    (tmp_path / "group").write_text(f"tester:x:{uid}:\n")
    (tmp_path / "hosts").write_text("127.0.0.1 localhost\n")
    run = subprocess.run(
        ["bwrap", "--unshare-all", "--die-with-parent", "--new-session", "--clearenv",
         "--ro-bind", "/usr", "/usr", "--symlink", "usr/bin", "/bin", "--symlink", "usr/bin", "/sbin",
         "--symlink", "usr/lib", "/lib", "--symlink", "usr/lib", "/lib64", "--proc", "/proc", "--dev", "/dev",
         "--tmpfs", "/tmp", "--tmpfs", "/home", "--dir", "/home/tester", "--perms", "0700", "--dir", "/run/me",
         "--ro-bind", str(tmp_path / "passwd"), "/etc/passwd", "--ro-bind", str(tmp_path / "group"), "/etc/group",
         "--ro-bind", str(tmp_path / "hosts"), "/etc/hosts",
         "--ro-bind", str(ROOT), "/kuwai", "--setenv", "HOME", "/home/tester", "--setenv", "XDG_RUNTIME_DIR", "/run/me",
         "--setenv", "PATH", "/usr/bin", "--setenv", "TERM", "xterm-256color", "--setenv", "LANG", "C.UTF-8",
         "--setenv", "PYTHONDONTWRITEBYTECODE", "1", "--chdir", "/home/tester",
         "python3", "/kuwai/tests/helpers/computers_jail.py", "/kuwai", part],
        stdin=subprocess.DEVNULL, capture_output=True, text=True, timeout=110)
    assert run.returncode == 0, run.stderr[-3000:]
    return json.loads(run.stdout.splitlines()[-1])


def test_files_arrive_whole_and_never_over_another(tmp_path):
    got = inside(tmp_path, "send")
    assert got["list"] == {"box": True, "stranger": True, "off": False}
    assert got["sent"]["state"] == "done" and got["sent"]["count"] == 3, got["sent"]
    assert got["again"]["state"] == "done"
    stem = got["odd"][:-4]
    assert got["there"] == sorted([got["odd"], f"{stem} (2).txt", ".hidden", "a folder", "a folder/inner", "a folder/inner/deep.txt"])
    assert not got["owned"]
    assert got["stranger"] == {"state": "failed", "reason": "identity"}
    assert got["off"] == {"state": "failed", "reason": "reach"}
    assert got["cut"] == [True, 0]
    assert got["left"] == []


def test_the_session_outlives_the_connection_and_says_what_ended(tmp_path):
    got = inside(tmp_path, "terminal")
    assert got["watching"] and got["lasts"] and got["pids"]
    assert got["running"] == "sleep"
    assert got["done"] == {"command": "sleep", "status": None} and 5 <= got["seconds"] <= 12
    assert got["cleared"]
    assert got["needs"].startswith("python")
    assert got["lost"] and got["back"] and got["said"]
    assert got["closed"] and got["still_watching"]
    assert got["after_close"].startswith("python")
    assert got["gone"] and got["disconnected"] and got["session_kept"]
