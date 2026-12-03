"""`--stable`: the greeter and the password prompt from the clean stable checkout.

A developer's main checkout is usually dirty, and --trust-clone refuses a dirty
tree (rightly). --stable points the same root-owned install at the stable
checkout (~/.local/share/kuwai, here KUWAI_STABLE_DIR) once it is a git
checkout of its own with nothing uncommitted; the dirty-tree refusals say so.
sudo and systemctl are stubs that only log, so nothing is installed.
"""
import subprocess
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]


def stub(path: Path, body: str) -> None:
    path.write_text("#!/bin/sh\n" + body + "\n")
    path.chmod(0o755)


def git(repo: Path, *args: str) -> None:
    subprocess.run(["git", "-C", str(repo), *args], check=True, capture_output=True,
                   env={"PATH": "/usr/bin:/bin", "HOME": str(repo.parent), "GIT_CONFIG_NOSYSTEM": "1",
                        "GIT_AUTHOR_NAME": "t", "GIT_AUTHOR_EMAIL": "t@example.invalid",
                        "GIT_COMMITTER_NAME": "t", "GIT_COMMITTER_EMAIL": "t@example.invalid"})


def checkout(path: Path) -> Path:
    for rel, body in {
        "greeter/install": "#!/bin/sh\nexit 0\n",
        "shell/shell.qml": "Item {}\n",
        "shell/assets/fonts/x.ttf": "font\n",
        "shell-auth/shell.qml": "Item {}\n",
        "bin/kuwai-auth-ctl": "#!/bin/sh\nexit 0\n",
        "systemd/kuwai-auth.service": "[Service]\nExecStart=/usr/bin/qs -p somewhere\n",
    }.items():
        f = path / rel
        f.parent.mkdir(parents=True, exist_ok=True)
        f.write_text(body)
    git(path, "init", "-q")
    git(path, "add", "-A")
    git(path, "commit", "-qm", "snapshot")
    return path


def run(tmp_path: Path, args, **env_extra):
    tools = tmp_path / "tools"
    tools.mkdir(exist_ok=True)
    log = tmp_path / "sudo.log"
    stub(tools / "sudo", f'printf "%s\\n" "$*" >> "{log}"')
    stub(tools / "systemctl", "exit 0")
    env = {"PATH": f"{tools}:/usr/bin:/bin", "HOME": str(tmp_path), "KUWAI_SYSROOT": str(tmp_path / "empty-sys"),
           "XDG_CONFIG_HOME": str(tmp_path / "config"), "GIT_CONFIG_NOSYSTEM": "1", **env_extra}
    r = subprocess.run([str(ROOT / "bin/kuwai"), *args], env=env, capture_output=True, text=True, timeout=30)
    return r, (log.read_text() if log.exists() else "")


def test_greeter_update_stable_installs_from_the_clean_stable_checkout(tmp_path):
    stable = checkout(tmp_path / "stable")
    r, sudo = run(tmp_path, ["greeter", "update", "--stable", "--yes"], KUWAI_STABLE_DIR=str(stable))
    assert r.returncode == 0, r.stderr
    assert sudo.strip() == f"{stable.resolve() / 'greeter/install'} --trust-clone --code --yes"
    assert "--stable" in r.stderr


def test_greeter_install_stable_refuses_a_dirty_or_missing_stable_checkout(tmp_path):
    stable = checkout(tmp_path / "stable")
    (stable / "shell/shell.qml").write_text("Item { id: edited }\n")
    r, sudo = run(tmp_path, ["greeter", "install", "--stable"], KUWAI_STABLE_DIR=str(stable))
    assert r.returncode == 1
    assert "uncommitted" in r.stderr and sudo == ""

    r, sudo = run(tmp_path, ["greeter", "install", "--stable"], KUWAI_STABLE_DIR=str(tmp_path / "nowhere"))
    assert r.returncode == 1
    assert "no stable checkout" in r.stderr and sudo == ""

    plain = tmp_path / "plain"
    plain.mkdir()
    r, sudo = run(tmp_path, ["greeter", "install", "--stable"], KUWAI_STABLE_DIR=str(plain))
    assert r.returncode == 1
    assert "isn't a kuwai checkout" in r.stderr and sudo == ""


def test_greeter_stable_and_dirty_do_not_go_together(tmp_path):
    stable = checkout(tmp_path / "stable")
    r, sudo = run(tmp_path, ["greeter", "update", "--stable", "--dirty"], KUWAI_STABLE_DIR=str(stable))
    assert r.returncode == 2
    assert sudo == ""


def test_greeter_trust_clone_on_a_dirty_tree_points_at_stable_before_asking_for_sudo(tmp_path):
    dev = checkout(tmp_path / "dev")
    (dev / "greeter/install").write_text("#!/bin/sh\necho edited\n")
    r, sudo = run(tmp_path, ["greeter", "update", "--trust-clone"], KUWAI_ROOT=str(dev))
    assert r.returncode == 1
    assert "--stable" in r.stderr and "--dirty" in r.stderr
    assert sudo == ""

    r, sudo = run(tmp_path, ["greeter", "update", "--trust-clone", "--dirty"], KUWAI_ROOT=str(dev))
    assert r.returncode == 0, r.stderr
    assert sudo.strip() == f"{dev / 'greeter/install'} --trust-clone --code --dirty"


def test_auth_pin_stable_pins_the_stable_checkouts_prompt(tmp_path):
    stable = checkout(tmp_path / "stable")
    dev = checkout(tmp_path / "dev")
    (dev / "shell-auth/shell.qml").write_text("Item { id: edited }\n")
    r, sudo = run(tmp_path, ["auth", "pin", "--stable"], KUWAI_ROOT=str(dev), KUWAI_STABLE_DIR=str(stable))
    assert r.returncode == 0, r.stderr
    assert "--stable: pinning the stable checkout's prompt" in r.stderr
    assert "/usr/local/share/kuwai/shell-auth" in sudo


def test_auth_pin_refuses_a_dirty_tree_and_names_stable(tmp_path):
    dev = checkout(tmp_path / "dev")
    (dev / "shell-auth/shell.qml").write_text("Item { id: edited }\n")
    r, sudo = run(tmp_path, ["auth", "pin", "--trust-clone"], KUWAI_ROOT=str(dev))
    assert r.returncode == 1
    assert "kuwai auth pin --stable" in r.stderr
    assert sudo == ""

    stable = checkout(tmp_path / "stable")
    (stable / "bin/kuwai-auth-ctl").write_text("#!/bin/sh\necho edited\n")
    r, sudo = run(tmp_path, ["auth", "pin", "--stable"], KUWAI_ROOT=str(dev), KUWAI_STABLE_DIR=str(stable))
    assert r.returncode == 1
    assert "uncommitted" in r.stderr and sudo == ""
