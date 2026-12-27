"""Isolated tests for `kuwai system status` and `kuwai system sync`."""
import json
import shutil
from pathlib import Path
import subprocess

import pytest

ROOT = Path(__file__).resolve().parents[1]
GIT_ENV = {"PATH": "/usr/bin:/bin", "GIT_CONFIG_GLOBAL": "/dev/null", "GIT_CONFIG_NOSYSTEM": "1", "LC_ALL": "C"}


def git(cwd: Path, *args: str) -> str:
    return subprocess.run(
        ["git", "-C", str(cwd), *args],
        env=GIT_ENV,
        capture_output=True,
        text=True,
        check=True,
    ).stdout.strip()


def make_stub(path: Path, body: str) -> None:
    path.write_text("#!/bin/sh\n" + body + "\n")
    path.chmod(0o755)


def make_stable_repo(tmp_path: Path):
    repo = tmp_path / "stable"
    for d in ("shell/assets/fonts", "greeter", "shell-auth", "bin", "system", "systemd"):
        (repo / d).mkdir(parents=True)
    (repo / "shell/shell.qml").write_text("import QtQuick\nItem {}\n")
    (repo / "shell/assets/fonts/test.ttf").write_text("font-v1\n")
    for s in ("start", "session-start", "compositor-start", "keys", "wait-drm", "login-recover"):
        p = repo / "greeter" / s
        p.write_text("#!/bin/sh\necho v1\n")
        p.chmod(0o755)
    (repo / "greeter/hyprland.lua").write_text("return 1\n")
    (repo / "lib/brightness").mkdir(parents=True)
    for name in ("brightness.py", "brightness-client.py"):
        shutil.copyfile(ROOT / "lib/brightness" / name, repo / "lib/brightness" / name)
    (repo / "shell-auth/shell.qml").write_text("import QtQuick\nItem { property int v: 1 }\n")
    (repo / "bin/kuwai-auth-ctl").write_text("#!/bin/sh\necho auth-v1\n")
    (repo / "bin/kuwai-auth-ctl").chmod(0o755)
    (repo / "bin/kuwai-update-root").write_text("#!/bin/sh\necho upd-v1\n")
    (repo / "bin/kuwai-update-root").chmod(0o755)
    (repo / "systemd/kuwai-auth.service").write_text("[Service]\nExecStart=/usr/bin/qs -p /tmp/dev/shell-auth\n")
    (repo / "system/kuwai-wake-root").write_text("#!/bin/sh\necho wake-v1\n")
    (repo / "system/kuwai-wake-root").chmod(0o755)
    (repo / "system/kuwai-wake.path").write_text("[Path]\nPathChanged=/var/lib/kuwai-wake/at\n")
    (repo / "system/kuwai-wake.service").write_text("[Service]\nExecStart=/usr/local/libexec/kuwai-wake-root\n")

    git(repo, "init", "-q", "-b", "stable")
    git(repo, "config", "user.email", "test@example.invalid")
    git(repo, "config", "user.name", "Test")
    git(repo, "add", "-A")
    git(repo, "commit", "-qm", "v1")
    rev1 = git(repo, "rev-parse", "HEAD")
    git(repo, "tag", "v0.1.0", rev1)

    (repo / "shell/shell.qml").write_text("import QtQuick\nItem { property int v: 2 }\n")
    (repo / "shell-auth/shell.qml").write_text("import QtQuick\nItem { property int v: 2 }\n")
    (repo / "system/kuwai-wake-root").write_text("#!/bin/sh\necho wake-v2\n")
    (repo / "bin/kuwai-update-root").write_text("#!/bin/sh\necho upd-v2\n")
    git(repo, "add", "-A")
    git(repo, "commit", "-qm", "v2")
    rev2 = git(repo, "rev-parse", "HEAD")
    git(repo, "tag", "v0.2.0", rev2)
    return repo, rev1, rev2


def populate_drifted_sysroot(sysroot: Path, rev1: str):
    gdir = sysroot / "var/lib/kuwai-greeter"
    (gdir / "shell").mkdir(parents=True)
    (gdir / "code-revision").write_text(rev1 + "\n")
    (gdir / "shell").chmod(0o755)
    (gdir / "code-revision").chmod(0o644)

    adir = sysroot / "usr/local/share/kuwai/shell-auth"
    adir.mkdir(parents=True)
    (adir / "shell.qml").write_text("import QtQuick\nItem { property int v: 1 }\n")
    (adir / "kuwai-auth-ctl").write_text("#!/bin/sh\necho auth-v1\n")
    aunit = sysroot / "etc/systemd/user/kuwai-auth.service"
    aunit.parent.mkdir(parents=True)
    aunit.write_text("[Service]\nExecStart=/bin/sh -c 'c=9; while [ $c = 9 ]; do /usr/bin/qs -p /usr/local/share/kuwai/shell-auth; c=$?; done; exit $c'\n")

    wake_bin = sysroot / "usr/local/libexec/kuwai-wake-root"
    wake_bin.parent.mkdir(parents=True)
    wake_bin.write_text("#!/bin/sh\necho wake-v1\n")
    wake_sys = sysroot / "etc/systemd/system"
    wake_sys.mkdir(parents=True)
    (wake_sys / "kuwai-wake.path").write_text("[Path]\nPathChanged=/var/lib/kuwai-wake/at\n")
    (wake_sys / "kuwai-wake.service").write_text("[Service]\nExecStart=/usr/local/libexec/kuwai-wake-root\n")

    upd = sysroot / "usr/local/lib/kuwai/kuwai-update-root"
    upd.parent.mkdir(parents=True)
    upd.write_text("#!/bin/sh\necho upd-v1\n")


def run_kuwai(args, *, env):
    return subprocess.run(
        [str(ROOT / "bin/kuwai"), *args],
        env=env,
        capture_output=True,
        text=True,
        timeout=20,
    )


def test_system_status_reports_drift_in_json_and_check_mode(tmp_path):
    repo, rev1, rev2 = make_stable_repo(tmp_path)
    sysroot = tmp_path / "sysroot"
    populate_drifted_sysroot(sysroot, rev1)

    env = {
        "PATH": "/usr/bin:/bin",
        "HOME": str(tmp_path / "home"),
        "KUWAI_STABLE_DIR": str(repo),
        "KUWAI_SYSROOT": str(sysroot),
    }
    r = run_kuwai(["system", "status", "--stable", "--json"], env=env)
    assert r.returncode == 0, r.stderr
    data = json.loads(r.stdout)
    assert data["in_sync"] is False
    assert data["target"]["channel"] == "stable"
    assert data["target"]["rev"] == rev2
    assert set(data["drifted"]) == {"greeter", "auth", "units", "updater"}
    assert data["pieces"]["greeter"]["commits_behind"] == 1

    rc = run_kuwai(["system", "status", "--stable", "--check"], env=env)
    assert rc.returncode == 0, rc.stderr
    assert "warn\tgreeter is 1 commits behind stable" in rc.stdout
    assert "warn\tkuwai-auth pin lags behind stable" in rc.stdout
    assert "warn\tsystem units lag behind stable" in rc.stdout


def test_system_sync_stable_updates_all_drifted_pieces_in_one_pkexec_call(tmp_path):
    repo, rev1, rev2 = make_stable_repo(tmp_path)
    sysroot = tmp_path / "sysroot"
    populate_drifted_sysroot(sysroot, rev1)

    tools = tmp_path / "tools"
    tools.mkdir()
    pkexec_count = tmp_path / "pkexec.count"
    make_stub(tools / "pkexec", f'echo call >> "{pkexec_count}"\nexec "$@"')
    make_stub(tools / "systemctl", "exit 0")
    make_stub(tools / "sudo", "exit 99")

    env = {
        "PATH": f"{tools}:/usr/bin:/bin",
        "HOME": str(tmp_path / "home"),
        "KUWAI_STABLE_DIR": str(repo),
        "KUWAI_SYSROOT": str(sysroot),
        "WAYLAND_DISPLAY": "wayland-1",
    }
    r = run_kuwai(["system", "sync", "--stable", "--json"], env=env)
    assert r.returncode == 0, r.stderr
    out = json.loads(r.stdout)
    assert out["in_sync"] is True
    assert set(out["synced"]) == {"greeter", "auth", "units", "updater"}
    assert len(pkexec_count.read_text().splitlines()) == 1

    assert (sysroot / "var/lib/kuwai-greeter/code-revision").read_text().strip() == rev2
    assert "property int v: 2" in (sysroot / "var/lib/kuwai-greeter/shell/shell.qml").read_text()
    assert "property int v: 2" in (sysroot / "usr/local/share/kuwai/shell-auth/shell.qml").read_text()
    assert "wake-v2" in (sysroot / "usr/local/libexec/kuwai-wake-root").read_text()
    assert "upd-v2" in (sysroot / "usr/local/lib/kuwai/kuwai-update-root").read_text()

    r2 = run_kuwai(["system", "status", "--stable", "--json"], env=env)
    assert r2.returncode == 0, r2.stderr
    after = json.loads(r2.stdout)
    assert after["in_sync"] is True
    assert after["drifted"] == []

    r3 = run_kuwai(["system", "sync", "--stable"], env=env)
    assert r3.returncode == 0, r3.stderr
    assert len(pkexec_count.read_text().splitlines()) == 1
    (sysroot / "usr/local/share/kuwai/shell-auth/assets/fonts/test.ttf").write_text("old font")
    changed = run_kuwai(["system", "status", "--stable", "--json"], env=env)
    assert json.loads(changed.stdout)["drifted"] == ["auth"]


@pytest.mark.parametrize("cut", ["before the journal", "0 swapped", "1 swapped", "2 swapped", "all swapped", "journal gone"])
def test_a_cut_between_two_root_pieces_is_finished_by_the_next_run(tmp_path, cut):
    repo, rev1, rev2 = make_stable_repo(tmp_path)
    sysroot = tmp_path / "sysroot"
    populate_drifted_sysroot(sysroot, rev1)
    tools = tmp_path / "tools"
    tools.mkdir()
    stand_ins(tools)
    env = {"PATH": f"{tools}:/usr/bin:/bin", "HOME": str(tmp_path / "home"), "KUWAI_STABLE_DIR": str(repo),
           "KUWAI_SYSROOT": str(sysroot), "WAYLAND_DISPLAY": "wayland-1"}
    broken = tmp_path / "broken"
    shutil.copytree(ROOT / "bin", broken / "bin", ignore=shutil.ignore_patterns("__pycache__"))
    shutil.copytree(ROOT / "greeter", broken / "greeter")
    script = broken / "bin/kuwai-system"
    text = script.read_text()
    place, die = {
        "before the journal": ("    pending.replace(journal)\n", "    os._exit(9)\n"),
        "all swapped": ("    (top / JOURNAL).unlink()\n", "    os._exit(9)\n"),
        "journal gone": ("    (top / JOURNAL).unlink()\n", "    (top / JOURNAL).unlink()\n    os._exit(9)\n"),
    }.get(cut, ("            swap(beside(path), path)\n",
                f"            if len(done) == {cut[0]}: os._exit(9)\n            done.append(1)\n            swap(beside(path), path)\n"))
    assert text.count(place) == 1
    script.write_text(text.replace(place, die).replace('JOURNAL = "', 'done = []\nJOURNAL = "', 1))
    first = subprocess.run([str(script), "sync", "--stable"], env=env, capture_output=True, text=True, timeout=60)
    assert first.returncode == 9, first.stderr
    ages = pieces_of(sysroot)
    expected = {"before the journal": 0, "all swapped": 3, "journal gone": 3}.get(cut, int(cut[0]) if cut[0].isdigit() else 0)
    assert ages.count(2) == expected, ages

    second = run_kuwai(["system", "sync", "--stable"], env=env)
    assert second.returncode == 0, second.stderr
    assert ("interrupted run" in second.stderr) == (cut not in ("before the journal", "journal gone"))
    assert pieces_of(sysroot) == [2] * 3
    assert not [p for p in sysroot.rglob(".kuwai-next.*")] and not (sysroot / "var/lib/kuwai/pieces.json").exists()
    assert (sysroot / "var/lib/kuwai-greeter/code-revision").read_text().strip() == rev2


def stand_ins(tools):
    make_stub(tools / "pkexec", 'exec "$@"')
    make_stub(tools / "systemctl", "exit 0")
    make_stub(tools / "sudo", "exit 99")


def pieces_of(sysroot):
    marks = {"usr/local/share/kuwai/shell-auth/shell.qml": "v: 2", "usr/local/libexec/kuwai-wake-root": "v2",
             "usr/local/lib/kuwai/kuwai-update-root": "v2"}
    return [2 if mark in (sysroot / rel).read_text() else 1 for rel, mark in marks.items()]


def test_a_journal_others_wrote_is_refused(tmp_path):
    repo, rev1, _ = make_stable_repo(tmp_path)
    sysroot = tmp_path / "sysroot"
    populate_drifted_sysroot(sysroot, rev1)
    tools = tmp_path / "tools"
    tools.mkdir()
    stand_ins(tools)
    env = {"PATH": f"{tools}:/usr/bin:/bin", "HOME": str(tmp_path / "home"), "KUWAI_STABLE_DIR": str(repo),
           "KUWAI_SYSROOT": str(sysroot), "WAYLAND_DISPLAY": "wayland-1"}
    journal = sysroot / "var/lib/kuwai/pieces.json"
    journal.parent.mkdir(parents=True, exist_ok=True)
    for text, mode in (('{"kuwai-wake-root": "00"}', 0o666), ('{"passwd": "00"}', 0o644), ('{"kuwai-wake-root": "00"}', 0o644)):
        journal.write_text(text)
        journal.chmod(mode)
        done = run_kuwai(["system", "sync", "--stable"], env=env)
        assert done.returncode == 1 and "journal" not in done.stdout and journal.exists(), done.stderr
    assert pieces_of(sysroot) == [1] * 3


def test_system_sync_tag_syncs_specific_git_ref_and_says_nobody_checked_it(tmp_path):
    repo, rev1, _ = make_stable_repo(tmp_path)
    sysroot = tmp_path / "sysroot"
    populate_drifted_sysroot(sysroot, "0000000000000000000000000000000000000000")

    env = {
        "PATH": "/usr/bin:/bin",
        "HOME": str(tmp_path / "home"),
        "KUWAI_STABLE_DIR": str(repo),
        "KUWAI_SYSROOT": str(sysroot),
        "KUWAI_SYSTEM_DIRECT": "1",
    }
    r = run_kuwai(["system", "sync", "--tag", rev1, "--json"], env=env)
    assert r.returncode == 0, r.stderr
    out = json.loads(r.stdout)
    assert out["in_sync"] is True
    assert (sysroot / "var/lib/kuwai-greeter/code-revision").read_text().strip() == rev1
    assert "v: 2" not in (sysroot / "var/lib/kuwai-greeter/shell/shell.qml").read_text()
    assert "not a signed release" in r.stderr


def test_a_release_name_in_your_own_clone_is_never_taken_as_the_release(tmp_path):
    repo, rev1, _ = make_stable_repo(tmp_path)
    sysroot = tmp_path / "sysroot"
    populate_drifted_sysroot(sysroot, rev1)
    setup = tmp_path / "setup/bin"
    setup.mkdir(parents=True)
    asked = tmp_path / "asked"
    make_stub(setup / "kuwai-setup", f'echo "$*" > "{asked}"\necho "it is a plain tag" >&2\nexit 1')
    env = {
        "PATH": "/usr/bin:/bin",
        "HOME": str(tmp_path / "home"),
        "KUWAI_ROOT": str(setup.parent),
        "KUWAI_STABLE_DIR": str(repo),
        "KUWAI_SYSROOT": str(sysroot),
        "KUWAI_SYSTEM_DIRECT": "1",
    }
    r = subprocess.run([ROOT / "bin/kuwai-system", "sync", "--tag", "v0.2.0"], env=env, capture_output=True, text=True, timeout=20)
    assert r.returncode == 1
    assert "upd-v1" in (sysroot / "usr/local/lib/kuwai/kuwai-update-root").read_text()
    assert asked.read_text().strip() == "--prepare-sync --tag v0.2.0"


def test_root_pieces_are_staged_on_disk_in_a_folder_of_yours(tmp_path):
    repo, rev1, _ = make_stable_repo(tmp_path)
    sysroot = tmp_path / "sysroot"
    populate_drifted_sysroot(sysroot, rev1)
    tools = tmp_path / "tools"
    tools.mkdir()
    seen = tmp_path / "seen"
    make_stub(tools / "pkexec", f'stage=$5\nprintf "%s\\n" "$stage" > "{seen}"\n'
              f'stat -c %a "$stage" "$(dirname "$stage")" >> "{seen}"\nexec "$@"')
    make_stub(tools / "systemctl", "exit 0")
    make_stub(tools / "sudo", "exit 99")
    home = tmp_path / "home"
    env = {
        "PATH": f"{tools}:/usr/bin:/bin",
        "HOME": str(home),
        "TMPDIR": str(tmp_path / "full"),
        "KUWAI_STABLE_DIR": str(repo),
        "KUWAI_SYSROOT": str(sysroot),
        "WAYLAND_DISPLAY": "wayland-1",
    }
    (tmp_path / "full").mkdir()
    (tmp_path / "full").chmod(0o500)
    r = run_kuwai(["system", "sync", "--stable"], env=env)
    assert r.returncode == 0, r.stderr
    stage, *modes = seen.read_text().split()
    assert Path(stage).parent == home / ".cache/kuwai/system"
    assert modes == ["700", "700"]
    assert not Path(stage).exists()

    shutil.rmtree(home / ".cache/kuwai/system")
    (tmp_path / "elsewhere").mkdir()
    (home / ".cache/kuwai/system").symlink_to(tmp_path / "elsewhere")
    (sysroot / "usr/local/lib/kuwai/kuwai-update-root").write_text("old")
    linked = run_kuwai(["system", "sync", "--stable"], env=env)
    assert linked.returncode == 1
    assert "linked" in linked.stderr
    assert (sysroot / "usr/local/lib/kuwai/kuwai-update-root").read_text() == "old"

    (home / ".cache/kuwai/system").unlink()
    disk = tmp_path / "big-disk"
    (home / ".cache/kuwai").rename(disk)
    (home / ".cache/kuwai").symlink_to(disk)
    disk.chmod(0o777)
    shared = run_kuwai(["system", "sync", "--stable"], env=env)
    assert shared.returncode == 1
    assert "other people can change" in shared.stderr
    disk.chmod(0o755)
    moved = run_kuwai(["system", "sync", "--stable"], env=env)
    assert moved.returncode == 0, moved.stderr
    assert Path(seen.read_text().split()[0]).parent == disk / "system"


def test_system_sync_refuses_dirty_stable_checkout(tmp_path):
    repo, rev1, _ = make_stable_repo(tmp_path)
    sysroot = tmp_path / "sysroot"
    populate_drifted_sysroot(sysroot, rev1)
    (repo / "shell/shell.qml").write_text("dirty\n")

    env = {
        "PATH": "/usr/bin:/bin",
        "HOME": str(tmp_path / "home"),
        "KUWAI_STABLE_DIR": str(repo),
        "KUWAI_SYSROOT": str(sysroot),
        "KUWAI_SYSTEM_DIRECT": "1",
    }
    r = run_kuwai(["system", "sync", "--stable"], env=env)
    assert r.returncode == 1
    assert "uncommitted changes" in r.stderr


def test_system_status_no_installed_pieces_is_clean(tmp_path):
    repo, _, _ = make_stable_repo(tmp_path)
    sysroot = tmp_path / "empty-sysroot"
    sysroot.mkdir()

    env = {
        "PATH": "/usr/bin:/bin",
        "HOME": str(tmp_path / "home"),
        "KUWAI_STABLE_DIR": str(repo),
        "KUWAI_SYSROOT": str(sysroot),
    }
    r = run_kuwai(["system", "status", "--stable", "--json"], env=env)
    assert r.returncode == 0, r.stderr
    data = json.loads(r.stdout)
    assert data["in_sync"] is True
    assert data["drifted"] == []
    assert data["pieces"]["greeter"]["state"] == "not_installed"
    assert data["pieces"]["auth"]["state"] == "unpinned"
    assert data["pieces"]["units"]["state"] == "not_installed"


@pytest.mark.parametrize("previous", ["v0.4.0", "v0.5.0"])
@pytest.mark.parametrize("automatic", [False, True])
def test_signed_sync_from_installed_verifier(tmp_path, release_keys, previous, automatic):
    old = subprocess.run(["git", "-C", ROOT, "show", previous + ":bin/kuwai-verify"],
                         env=GIT_ENV, capture_output=True)
    if old.returncode:
        pytest.skip("release history unavailable")
    repo, rev1, _ = make_stable_repo(tmp_path)
    sysroot = tmp_path / "sysroot"
    populate_drifted_sysroot(sysroot, rev1)
    lib = sysroot / "usr/local/lib/kuwai"
    installed = lib / "releases" / previous
    (installed / "bin").mkdir(parents=True)
    (installed / "bin/kuwai-verify").write_bytes(old.stdout)
    release_keys.signers(installed / "release-signers", release_keys.mine)
    (lib / "signers").mkdir()
    (lib / "signers/fingerprints").write_text(release_keys.mine + "\n")
    current = lib / "current"
    current.symlink_to("releases/" + previous)
    release_keys.signers(repo / "release-signers", release_keys.mine)
    for path in ("bin/kuwai-system", "bin/kuwai-verify", "greeter/stage.py"):
        shutil.copy2(ROOT / path, repo / path)
    git(repo, "add", "-A")
    git(repo, "commit", "-qm", "new release")
    release_keys.release(repo, "v9.8.7")
    git(repo, "update-ref", "refs/kuwai/release/v9.8.7", "refs/tags/v9.8.7")
    tools = tmp_path / "setup/bin"
    tools.mkdir(parents=True)
    release_keys.signers(tools.parent / "release-signers", release_keys.mine)
    shutil.copy2(ROOT / "bin/kuwai-setup", tools / "setup")
    shutil.copy2(ROOT / "bin/kuwai-verify", tools / "kuwai-verify")
    make_stub(tools / "kuwai-setup", 'exec "$(dirname "$0")/setup" "$@" --source "$TEST_REPO"')
    make_stub(tools / "systemctl", "exit 0")
    make_stub(tools / "sudo", "exit 99")
    make_stub(tools / "pkexec", """set -eu
echo call >> "$HOME/prompts"
[ "$1" = /usr/bin/systemd-run ]
[ "$2" = --user ]
while [ "$1" != -- ]; do
    case $1 in --property=ExecStartPost=*) post=${1#*=ExecStartPost=} ;; esac
    shift
done
shift
[ "$3" = "$KUWAI_SYSROOT/usr/local/lib/kuwai/$(readlink "$KUWAI_SYSROOT/usr/local/lib/kuwai/current")/bin/kuwai-verify" ]
[ "$4" = install ]
"$@"
set -- $post
[ "$3" = "$KUWAI_SYSROOT/usr/local/lib/kuwai/current/bin/kuwai-verify" ]
[ "$4" = sync ]
exec "$@"
""")
    env = dict(GIT_ENV, PATH=f"{tools}:/usr/bin:/bin", HOME=str(tmp_path), KUWAI_ROOT=str(tools.parent),
               KUWAI_SYSROOT=str(sysroot), WAYLAND_DISPLAY="wayland-test", TEST_REPO=str(repo),
               KUWAI_STABLE_DIR=str(repo))
    args = [ROOT / "bin/kuwai-system", "sync", "--json"]
    if automatic:
        status = subprocess.run([args[0], "status", "--json"], env=env, capture_output=True, text=True, check=True)
        report = json.loads(status.stdout)
        assert report["target"]["channel"] == "tag" and report["target"]["rev"] == "v9.8.7"
        assert "greeter" in report["drifted"]
    else:
        (lib / "releases/v9.8.7").mkdir()
        args += ["--tag", "v9.8.7"]
    if automatic:
        (lib / "signers/fingerprints").write_text(release_keys.theirs + "\n")
        denied = subprocess.run(args, env=env, capture_output=True, text=True, timeout=30)
        assert denied.returncode and current.resolve() == installed
        assert not (lib / "releases/v9.8.7").exists()
        assert (sysroot / "var/lib/kuwai-greeter/code-revision").read_text().strip() == rev1
        (lib / "signers/fingerprints").write_text(release_keys.mine + "\n")
        (tmp_path / "prompts").unlink()
    sync = subprocess.run(args, env=env, capture_output=True, text=True, timeout=30)
    assert sync.returncode == 0, sync.stderr
    assert json.loads(sync.stdout)["in_sync"]
    assert (tmp_path / "prompts").read_text().splitlines() == ["call"]
    assert current.resolve().name == "v9.8.7"
    assert (sysroot / "var/lib/kuwai-greeter/code-revision").read_text().strip() == "v9.8.7"


def test_signed_release_sync_prepares_without_installing_and_prompts_once(tmp_path, release_keys):
    repo, rev1, _ = make_stable_repo(tmp_path)
    release_keys.signers(repo / "release-signers", release_keys.mine)
    for path in ("bin/kuwai-system", "bin/kuwai-verify", "greeter/stage.py"):
        shutil.copy2(ROOT / path, repo / path)
    git(repo, "add", "-A")
    git(repo, "commit", "-qm", "signers")
    release_keys.release(repo, "v9.8.7")
    sysroot = tmp_path / "sysroot"
    populate_drifted_sysroot(sysroot, rev1)
    setup = tmp_path / "setup"
    tools = setup / "bin"
    tools.mkdir(parents=True)
    release_keys.signers(setup / "release-signers", release_keys.mine)
    shutil.copy2(ROOT / "bin/kuwai-setup", tools / "setup")
    shutil.copy2(ROOT / "bin/kuwai-verify", tools / "kuwai-verify")
    make_stub(tools / "kuwai-setup", 'exec "$(dirname "$0")/setup" "$@" --source "$TEST_REPO"')
    count = tmp_path / "prompts"
    package = sysroot / "usr/lib/kuwai"
    (package / "bin").mkdir(parents=True)
    release_keys.signers(package / "release-signers", release_keys.mine)
    shutil.copy2(ROOT / "bin/kuwai-verify", package / "bin/kuwai-verify")
    make_stub(tools / "pkexec", f'echo call >> "{count}"\n[ "$3" = "{package}/bin/kuwai-verify" ] || exit 77\nexec "$@"')
    make_stub(tools / "systemctl", "exit 0")
    make_stub(tools / "sudo", "exit 99")
    env = {
        "PATH": f"{tools}:/usr/bin:/bin", "HOME": str(tmp_path / "home"),
        "KUWAI_ROOT": str(setup), "KUWAI_SYSROOT": str(sysroot),
        "WAYLAND_DISPLAY": "wayland-test", "TEST_REPO": str(repo),
    }
    args = [ROOT / "bin/kuwai-system", "sync", "--tag", "v9.8.7", "--json"]
    current = sysroot / "usr/local/lib/kuwai/current"
    dry = subprocess.run([*args, "--dry-run"], env=env, capture_output=True, text=True, timeout=30)
    assert dry.returncode == 0, dry.stderr
    assert "greeter" in json.loads(dry.stdout)["would_sync"]
    assert not count.exists() and not current.exists()
    sync = subprocess.run(args, env=env, capture_output=True, text=True, timeout=30)
    assert sync.returncode == 0, sync.stderr
    assert json.loads(sync.stdout)["in_sync"]
    assert count.read_text().splitlines() == ["call"]
    assert current.resolve().name == "v9.8.7"
    assert (sysroot / "var/lib/kuwai-greeter/code-revision").read_text().strip() == "v9.8.7"
    again = subprocess.run(args, env=env, capture_output=True, text=True, timeout=30)
    assert again.returncode == 0, again.stderr
    assert json.loads(again.stdout)["synced"] == []
    assert count.read_text().splitlines() == ["call"]

    installed = current.resolve() / "bin/kuwai-verify"
    make_stub(tools / "pkexec", f'[ "$3" = "{installed}" ] || exit 77\nexec "$@"')
    updater = sysroot / "usr/local/lib/kuwai/kuwai-update-root"
    updater.write_text("old")
    repaired = subprocess.run(args, env=env, capture_output=True, text=True, timeout=30)
    assert repaired.returncode == 0 and "upd-v2" in updater.read_text()
    (current / "bin/kuwai-update-root").write_text("changed")
    refused = subprocess.run(args, env=env, capture_output=True, text=True, timeout=30)
    assert refused.returncode and "changed since" in refused.stderr
    assert "upd-v2" in updater.read_text()


def test_failed_activation_never_looks_synced(tmp_path, monkeypatch, capsys):
    import runpy
    from types import SimpleNamespace

    module = runpy.run_path(str(ROOT / "bin/kuwai-system"))
    sync = module["sync_target"]
    target = {"source": str(tmp_path)}
    monkeypatch.setitem(sync.__globals__, "compute_status", lambda _: {"drifted": ["auth"], "target": target, "service_ok": True})
    monkeypatch.setitem(sync.__globals__, "stage_pieces", lambda *_: {})
    monkeypatch.setitem(sync.__globals__, "as_root_prefix", lambda: [])
    monkeypatch.setenv("XDG_CONFIG_HOME", str(tmp_path))
    monkeypatch.delenv("KUWAI_SYSROOT", raising=False)

    def fake(argv, **kwargs):
        if argv[:3] == ["systemctl", "--user", "restart"]:
            raise subprocess.CalledProcessError(1, argv)
        return subprocess.CompletedProcess(argv, 0)

    monkeypatch.setattr(subprocess, "run", fake)
    assert sync(SimpleNamespace(json=True, dry_run=False), target, tmp_path, []) == 1
    report = json.loads(capsys.readouterr().out)
    assert report["synced"] == ["auth"]
    assert not report["service_ok"] and not report["in_sync"]
    assert "restart" in report["service_error"]

    monkeypatch.setitem(sync.__globals__, "compute_status", lambda _: {"drifted": [], "target": target, "service_ok": False})
    monkeypatch.setitem(sync.__globals__, "install_pieces", lambda *_: 99)
    assert sync(SimpleNamespace(json=True, dry_run=False), target, tmp_path, []) == 1
    retry = json.loads(capsys.readouterr().out)
    assert not retry["synced"] and not retry["in_sync"] and not retry["service_ok"]


def test_status_checks_activation_even_when_files_match(monkeypatch):
    import runpy

    compute = runpy.run_path(str(ROOT / "bin/kuwai-system"))["compute_status"]
    for name in ("greeter", "auth", "units", "updater"):
        monkeypatch.setitem(compute.__globals__, "inspect_" + name, lambda _: {"state": "current", "drifted": False})
    monkeypatch.delenv("KUWAI_SYSROOT", raising=False)
    monkeypatch.setitem(compute.__globals__, "auth_active", lambda: False)
    report = compute(dict(channel="stable", ref="stable", rev="abc", short="abc", source="fixture"))
    assert not report["drifted"]
    assert not report["in_sync"] and not report["service_ok"] and report["service_error"]


def test_status_rejects_metadata_drift_with_unchanged_content(tmp_path):
    repo, rev, _ = make_stable_repo(tmp_path)
    root = tmp_path / "sysroot"
    populate_drifted_sysroot(root, rev)
    env = {"PATH": "/usr/bin:/bin", "HOME": str(tmp_path), "KUWAI_SYSROOT": str(root),
           "KUWAI_STABLE_DIR": str(repo), "KUWAI_SYSTEM_DIRECT": "1"}
    result = run_kuwai(["system", "sync", "--stable", "--json"], env=env)
    assert result.returncode == 0, result.stderr
    assert json.loads(run_kuwai(["system", "status", "--stable", "--json"], env=env).stdout)["metadata_ok"]
    (root / "var/lib/kuwai-greeter/start").chmod(0o644)
    (root / "usr/local/share/kuwai/shell-auth/shell.qml").chmod(0o666)
    (root / "etc/systemd/system").chmod(0o775)
    updater = root / "usr/local/lib/kuwai/kuwai-update-root"
    saved = updater.rename(tmp_path / "helper")
    updater.symlink_to(saved)
    data = json.loads(run_kuwai(["system", "status", "--stable", "--json"], env=env).stdout)
    assert not data["in_sync"] and not data["metadata_ok"]
    for name, piece in data["pieces"].items():
        assert not piece["metadata_ok"] and piece["drifted"]
        assert piece["security_issues"] == data["security_issues"][name]
        assert piece["security_issues"]


def test_status_compares_greeter_to_target_even_when_manifest_matches(tmp_path):
    import hashlib

    repo, rev, _ = make_stable_repo(tmp_path)
    root = tmp_path / "sysroot"
    populate_drifted_sysroot(root, rev)
    env = {"PATH": "/usr/bin:/bin", "HOME": str(tmp_path), "KUWAI_SYSROOT": str(root),
           "KUWAI_STABLE_DIR": str(repo), "KUWAI_SYSTEM_DIRECT": "1"}
    assert run_kuwai(["system", "sync", "--stable"], env=env).returncode == 0
    base = root / "var/lib/kuwai-greeter"
    (base / "shell/shell.qml").write_bytes(b"changed")
    manifest = base / "code-manifest.json"
    hashes = json.loads(manifest.read_text())
    hashes["shell/shell.qml"] = hashlib.sha256(b"changed").hexdigest()
    manifest.write_text(json.dumps(hashes))
    report = json.loads(run_kuwai(["system", "status", "--stable", "--json"], env=env).stdout)
    assert report["metadata_ok"] and report["pieces"]["greeter"]["manifest_valid"]
    assert not report["in_sync"] and report["drifted"] == ["greeter"]


def test_status_knows_a_release_by_its_name_or_its_commit(tmp_path):
    import hashlib

    repo, older, _ = make_stable_repo(tmp_path)
    root = tmp_path / "sysroot"
    populate_drifted_sysroot(root, older)
    env = {"PATH": "/usr/bin:/bin", "HOME": str(tmp_path), "KUWAI_SYSROOT": str(root),
           "KUWAI_STABLE_DIR": str(repo), "KUWAI_SYSTEM_DIRECT": "1"}
    assert run_kuwai(["system", "sync", "--stable"], env=env).returncode == 0
    base = root / "var/lib/kuwai-greeter"
    installed = (base / "code-revision").read_text().strip()

    def drifted(name):
        (base / "code-revision").write_text(name + "\n")
        manifest = base / "code-manifest.json"
        hashes = json.loads(manifest.read_text())
        hashes["code-revision"] = hashlib.sha256((name + "\n").encode()).hexdigest()
        manifest.write_text(json.dumps(hashes))
        return json.loads(run_kuwai(["system", "status", "--stable", "--json"], env=env).stdout)["drifted"]

    assert drifted("v1.2.3") == ["greeter"]
    git(repo, "tag", "v1.2.3", older)
    assert drifted("v1.2.3") == ["greeter"]
    git(repo, "tag", "-f", "v1.2.3", installed)
    assert drifted("v1.2.3") == []
    assert drifted(installed + "+dirty") == ["greeter"]


def test_status_rejects_unexpected_owner_and_group(tmp_path, monkeypatch):
    import os
    import runpy

    monkeypatch.setenv("KUWAI_SYSROOT", str(tmp_path))
    inspect = runpy.run_path(str(ROOT / "bin/kuwai-system"))["inspect_updater"]
    for method in ("geteuid", "getegid"):
        with monkeypatch.context() as patch:
            wrong = getattr(os, method)() + 1
            patch.setattr(os, method, lambda: wrong)
            piece = inspect({})
            assert not piece["metadata_ok"] and piece["drifted"] and piece["security_issues"]


def test_system_tune_previews_applies_with_one_prompt_and_undoes(tmp_path):
    repo, _, _ = make_stable_repo(tmp_path)
    shutil.copytree(ROOT / "system/tune", repo / "system/tune")
    shutil.copy(ROOT / "system/release.sh", repo / "system/release.sh")
    git(repo, "add", "-A")
    git(repo, "commit", "-qm", "add tune")

    sysroot = tmp_path / "sysroot"
    (sysroot / "sys/kernel/mm/lru_gen").mkdir(parents=True)
    (sysroot / "sys/kernel/mm/lru_gen/min_ttl_ms").write_text("0\n")

    tools = tmp_path / "tools"
    tools.mkdir()
    pkexec_count = tmp_path / "pkexec.count"
    make_stub(tools / "pkexec", f'echo call >> "{pkexec_count}"\nexec "$@"')
    make_stub(tools / "systemctl", "exit 0")
    make_stub(tools / "sudo", "exit 99")

    env = {
        "PATH": f"{tools}:/usr/bin:/bin",
        "HOME": str(tmp_path / "home"),
        "KUWAI_STABLE_DIR": str(repo),
        "KUWAI_SYSROOT": str(sysroot),
        "WAYLAND_DISPLAY": "wayland-1",
    }
    listed = run_kuwai(["system", "tune", "--stable", "--list"], env=env)
    assert listed.returncode == 0 and "mglru" in listed.stdout
    assert not pkexec_count.exists()

    dry = run_kuwai(["system", "tune", "--stable", "--dry-run", "--only", "mglru,agent-limits"], env=env)
    assert dry.returncode == 0 and "would: install" in dry.stdout
    assert not pkexec_count.exists() and not (sysroot / "etc/tmpfiles.d/kuwai-mglru.conf").exists()

    applied = run_kuwai(["system", "tune", "--stable", "--only", "mglru,agent-limits"], env=env)
    assert applied.returncode == 0, applied.stderr + applied.stdout
    assert "would: install" in applied.stdout
    assert (sysroot / "etc/tmpfiles.d/kuwai-mglru.conf").is_file()
    assert (sysroot / "etc/systemd/user/app-t3code.slice.d/20-kuwai-limits.conf").is_file()
    assert len(pkexec_count.read_text().splitlines()) == 1

    undone = run_kuwai(["system", "tune", "--stable", "--undo", "--only", "mglru,agent-limits"], env=env)
    assert undone.returncode == 0, undone.stderr + undone.stdout
    assert not (sysroot / "etc/tmpfiles.d/kuwai-mglru.conf").exists()
    assert not (sysroot / "etc/systemd/user/app-t3code.slice.d/20-kuwai-limits.conf").exists()
    assert len(pkexec_count.read_text().splitlines()) == 2


def test_status_says_a_sync_is_running_and_a_second_one_waits_for_it(tmp_path):
    import fcntl
    repo, rev1, _ = make_stable_repo(tmp_path)
    sysroot = tmp_path / "sysroot"
    populate_drifted_sysroot(sysroot, rev1)
    env = {"PATH": "/usr/bin:/bin", "HOME": str(tmp_path / "home"), "KUWAI_STABLE_DIR": str(repo), "KUWAI_SYSROOT": str(sysroot)}
    status = lambda: json.loads(run_kuwai(["system", "status", "--stable", "--json"], env=env).stdout)
    assert status()["syncing"] is False
    work = tmp_path / "home/.cache/kuwai/system"
    work.mkdir(parents=True)
    with open(work / "sync.lock", "a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        assert status()["syncing"] is True
        second = run_kuwai(["system", "sync", "--stable"], env=env)
        assert second.returncode == 1 and "still running" in second.stderr
    assert status()["syncing"] is False
