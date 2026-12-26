"""Tests for `kuwai greeter` CLI subcommand."""
import shutil
import subprocess
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]


def make_stub(path: Path, body: str) -> None:
    path.write_text("#!/bin/sh\n" + body + "\n")
    path.chmod(0o755)


def run_kuwai(args, *, env):
    return subprocess.run(
        [str(ROOT / "bin/kuwai"), *args],
        env=env,
        capture_output=True,
        text=True,
        timeout=10,
    )


def test_greeter_status_when_not_installed(tmp_path):
    env = {
        "PATH": "/usr/bin:/bin",
        "HOME": str(tmp_path),
        "KUWAI_GREETER_DIR": str(tmp_path / "missing"),
    }
    r = run_kuwai(["greeter", "status"], env=env)
    assert r.returncode == 0, r.stderr
    assert "not installed" in r.stdout


def test_greeter_status_reports_revision_and_config(tmp_path):
    dest = tmp_path / "greeter"
    (dest / "home/.config").mkdir(parents=True)
    head = subprocess.check_output(["git", "-C", str(ROOT), "rev-parse", "HEAD"], text=True).strip()
    (dest / "code-revision").write_text(head + "\n")
    (dest / "home/.kuwai-user").write_text("alice\n")
    (dest / "home/.config/kuwai-greeter.conf").write_text("kb_layout=us\nmonitor=1920x1080@60;0;0;1;0;8;;Test\n")

    env = {
        "PATH": "/usr/bin:/bin",
        "HOME": str(tmp_path),
        "KUWAI_GREETER_DIR": str(dest),
    }
    r = run_kuwai(["greeter", "status"], env=env)
    assert r.returncode == 0, r.stderr
    assert f"code: {head[:8]} (current with this checkout)" in r.stdout
    assert "user: alice" in r.stdout
    assert "config: 1 monitor(s), layout us" in r.stdout


def test_greeter_update_refuses_untrusted_clone_without_release(tmp_path):
    sysroot = tmp_path / "sys"
    sysroot.mkdir()
    env = {
        "PATH": "/usr/bin:/bin",
        "HOME": str(tmp_path),
        "KUWAI_SYSROOT": str(sysroot),
    }
    r = run_kuwai(["greeter", "update"], env=env)
    assert r.returncode == 1
    assert "--trust-clone" in r.stderr


def test_greeter_update_uses_root_release_when_present(tmp_path):
    sysroot = tmp_path / "sys"
    rel = sysroot / "usr/local/lib/kuwai/current/greeter"
    rel.mkdir(parents=True)
    make_stub(rel / "install", "exit 0")

    tools = tmp_path / "tools"
    tools.mkdir()
    sudo_log = tmp_path / "sudo.log"
    make_stub(tools / "sudo", f'printf "%s\\n" "$*" > "{sudo_log}"')

    env = {
        "PATH": f"{tools}:/usr/bin:/bin",
        "HOME": str(tmp_path),
        "KUWAI_SYSROOT": str(sysroot),
    }
    r = run_kuwai(["greeter", "update", "--yes"], env=env)
    assert r.returncode == 0, r.stderr
    assert sudo_log.read_text().strip() == f"{rel / 'install'} --code --yes"


def test_greeter_update_trust_clone_passes_flags_to_sudo(tmp_path):
    tools = tmp_path / "tools"
    tools.mkdir()
    sudo_log = tmp_path / "sudo.log"
    make_stub(tools / "sudo", f'printf "%s\\n" "$*" > "{sudo_log}"')

    env = {
        "PATH": f"{tools}:/usr/bin:/bin",
        "HOME": str(tmp_path),
        "KUWAI_SYSROOT": str(tmp_path / "empty-sys"),
    }
    r = run_kuwai(["greeter", "update", "--trust-clone", "--dirty"], env=env)
    assert r.returncode == 0, r.stderr
    assert sudo_log.read_text().strip() == f"{ROOT / 'greeter/install'} --trust-clone --code --dirty"


def test_greeter_unknown_subcommand_exits_2(tmp_path):
    env = {"PATH": "/usr/bin:/bin", "HOME": str(tmp_path)}
    r = run_kuwai(["greeter", "bogus"], env=env)
    assert r.returncode == 2


def test_greeter_update_uses_pkexec_when_kuwai_auth_is_active(tmp_path):
    sysroot = tmp_path / "sys"
    rel = sysroot / "usr/local/lib/kuwai/current/greeter"
    rel.mkdir(parents=True)
    make_stub(rel / "install", "exit 0")

    tools = tmp_path / "tools"
    tools.mkdir()
    pkexec_log = tmp_path / "pkexec.log"
    make_stub(tools / "pkexec", f'printf "%s\\n" "$*" > "{pkexec_log}"')
    make_stub(tools / "systemctl", "exit 0")
    make_stub(tools / "sudo", "exit 99")

    env = {
        "PATH": f"{tools}:/usr/bin:/bin",
        "HOME": str(tmp_path),
        "KUWAI_SYSROOT": str(sysroot),
        "KUWAI_GREETER_DIR": str(tmp_path / "missing"),
        "WAYLAND_DISPLAY": "wayland-1",
    }
    r = run_kuwai(["greeter", "update", "--yes"], env=env)
    assert r.returncode == 0, r.stderr
    assert pkexec_log.read_text().strip() == f"{rel / 'install'} --code --yes"


def test_greeter_install_resolves_user_from_pkexec_uid(tmp_path):
    import os
    env = {
        "PATH": "/usr/bin:/bin",
        "HOME": str(tmp_path),
        "KUWAI_SYSROOT": str(tmp_path),
        "PKEXEC_UID": str(os.getuid()),
    }
    r = subprocess.run(
        [str(ROOT / "greeter/install"), "--bogus"],
        env=env,
        capture_output=True,
        text=True,
        timeout=10,
    )
    assert r.returncode == 2
    assert "usage:" in r.stderr


def test_a_locked_start_that_did_not_work_is_told_and_retried(tmp_path):
    env = {"PATH": "/usr/bin:/bin", "HOME": str(tmp_path), "KUWAI_ROOT": str(tmp_path / "an-older-build")}
    failed = tmp_path / ".local/state/kuwai/locked-start.failed"
    failed.parent.mkdir(parents=True)
    failed.write_text("2026-12-23 no lock screen after 30 seconds\n")
    r = run_kuwai(["greeter", "locked"], env=env)
    assert r.returncode == 0 and "No such file" not in r.stderr
    assert "no lock screen after 30 seconds" in r.stdout and "kuwai greeter locked retry" in r.stdout
    assert run_kuwai(["greeter", "locked", "retry"], env=env).returncode == 0
    assert not failed.exists()


def test_turning_the_locked_start_on_needs_a_source_root_can_trust(tmp_path):
    env = {"PATH": "/usr/bin:/bin", "HOME": str(tmp_path), "KUWAI_SYSROOT": str(tmp_path / "sys")}
    r = run_kuwai(["greeter", "locked", "on"], env=env)
    assert r.returncode == 1 and "signed release" in r.stderr
    assert run_kuwai(["greeter", "locked", "on", "--nonsense"], env=env).returncode == 2
    assert run_kuwai(["greeter", "locked", "sideways"], env=env).returncode == 2


def test_locked_status_without_session_history(tmp_path):
    system = tmp_path / "system"
    config = system / "etc/greetd/config.toml"
    config.parent.mkdir(parents=True)
    config.write_text('command = "/var/lib/kuwai-greeter/session-start --locked"\n')
    env = {"PATH": "/usr/bin:/bin", "HOME": str(tmp_path), "KUWAI_SYSROOT": str(system)}
    result = run_kuwai(["greeter", "locked", "status"], env=env)
    assert "locked start: on" in result.stdout
    assert result.returncode == 0
    log = tmp_path / ".local/state/kuwai/handoff.log"
    log.parent.mkdir(parents=True, exist_ok=True)
    log.write_text("12:00 user locked-start ready\n")
    result = run_kuwai(["greeter", "locked", "status"], env=env)
    assert result.returncode == 0 and "ready" in result.stdout
