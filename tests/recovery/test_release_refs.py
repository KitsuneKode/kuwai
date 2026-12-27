"""kuwai promote / rollback keep a usable recovery ref in disposable repos."""
import json
import os
import subprocess
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[2]
CTL = ROOT / "bin/kuwai-ctl"


GIT_ENV = {**os.environ, "GIT_CONFIG_GLOBAL": "/dev/null", "GIT_CONFIG_NOSYSTEM": "1"}


def git(cwd, *args):
    return subprocess.run(["git", "-C", str(cwd), *args], capture_output=True, text=True, check=True, env=GIT_ENV).stdout.strip()


def make_world(tmp_path):
    home = tmp_path / "home"
    data = home / ".local/share"
    state = home / ".local/state"
    stubs = tmp_path / "stubs"
    for d in (data, state, stubs):
        d.mkdir(parents=True)
    for name, body in {"qs": "echo '[]'", "hyprctl": "exit 0", "systemctl": "exit 0"}.items():
        p = stubs / name
        p.write_text(f"#!/bin/sh\n{body}\n")
        p.chmod(0o755)
    dev = home / "Projects/rice"
    (dev / "hypr").mkdir(parents=True)
    (dev / "bin").mkdir()
    (dev / "hypr/init.lua").write_text("return {}\n")
    for tool in ("kuwai-check", "kuwai-backup", "kuwai-loadtest", "kuwai-migrations", "kuwai-shell"):
        p = dev / "bin" / tool
        p.write_text(f'#!/bin/sh\n[ -n "$KUWAI_TEST_CALLS" ] && echo "{tool} $*" >> "$KUWAI_TEST_CALLS"\nexit 0\n')
        p.chmod(0o755)
    git(dev, "init", "-q", "-b", "main")
    git(dev, "config", "user.email", "t@example.invalid")
    git(dev, "config", "user.name", "t")
    git(dev, "add", "-A")
    git(dev, "commit", "-qm", "A")
    a = git(dev, "rev-parse", "HEAD")
    stable = data / "kuwai"
    git(dev, "worktree", "add", "-q", "-b", "stable", str(stable), a)
    (dev / "hypr/extra.lua").write_text("return 1\n")
    git(dev, "add", "-A")
    git(dev, "commit", "-qm", "B")
    b = git(dev, "rev-parse", "HEAD")
    env = {
        "PATH": f"{stubs}:{os.environ.get('PATH', '/usr/bin:/bin')}",
        "HOME": str(home),
        "XDG_DATA_HOME": str(data),
        "XDG_STATE_HOME": str(state),
        "XDG_RUNTIME_DIR": str(tmp_path / "run"),
        "GIT_CONFIG_GLOBAL": "/dev/null",
        "GIT_CONFIG_NOSYSTEM": "1",
    }
    return env, dev, stable, a, b


def ctl(env, *args):
    return subprocess.run([str(CTL), *args], env=env, capture_output=True, text=True, timeout=60)


def prev_of(stable):
    return git(stable, "rev-parse", "refs/heads/stable-prev")


def test_promote_then_rollback_round_trip(tmp_path):
    env, dev, stable, a, b = make_world(tmp_path)
    r = ctl(env, "promote")
    assert r.returncode == 0, r.stderr
    assert git(stable, "rev-parse", "HEAD") == b
    assert prev_of(stable) == a
    r = ctl(env, "rollback")
    assert r.returncode == 0, r.stderr
    assert git(stable, "rev-parse", "HEAD") == a
    assert prev_of(stable) == b


def test_promoting_the_same_commit_twice_keeps_the_rollback_target(tmp_path):
    env, dev, stable, a, b = make_world(tmp_path)
    assert ctl(env, "promote").returncode == 0
    r = ctl(env, "promote")
    assert r.returncode == 0, r.stderr
    assert "already" in (r.stdout + r.stderr)
    assert git(stable, "rev-parse", "HEAD") == b
    assert prev_of(stable) == a, "a no-op promote must not overwrite stable-prev"


def test_failed_fast_forward_leaves_the_rollback_target_alone(tmp_path):
    env, dev, stable, a, b = make_world(tmp_path)
    assert ctl(env, "promote").returncode == 0
    git(dev, "reset", "-q", "--hard", a)
    (dev / "hypr/other.lua").write_text("return 2\n")
    git(dev, "add", "-A")
    git(dev, "commit", "-qm", "C diverges from B")
    r = ctl(env, "promote")
    assert r.returncode != 0
    assert git(stable, "rev-parse", "HEAD") == b
    assert prev_of(stable) == a


def test_rollback_reports_failure_when_git_refuses_the_reset(tmp_path):
    env, dev, stable, a, b = make_world(tmp_path)
    assert ctl(env, "promote").returncode == 0
    gitdir = Path(git(stable, "rev-parse", "--absolute-git-dir"))
    (gitdir / "index.lock").write_text("")
    try:
        r = ctl(env, "rollback")
    finally:
        (gitdir / "index.lock").unlink()
    assert r.returncode != 0, r.stdout
    assert "rolled back" not in r.stdout
    assert git(stable, "rev-parse", "HEAD") == b
    assert prev_of(stable) == a, "a refused reset must not move stable-prev"


def with_origin(tmp_path, dev):
    origin = tmp_path / "origin.git"
    git(tmp_path, "init", "-q", "--bare", str(origin))
    git(dev, "remote", "add", "origin", str(origin))
    git(dev, "push", "-q", "origin", "main")
    return origin


def trust(env, keys, *fprs):
    return keys.signers(Path(env["HOME"]) / ".config/kuwai/release-signers", *(fprs or [keys.mine]))


def test_update_self_follows_the_newest_release_tag(tmp_path, release_keys):
    env, dev, stable, a, b = make_world(tmp_path)
    with_origin(tmp_path, dev)
    trust(env, release_keys)
    release_keys.release(dev, "v0.1.0", a)
    release_keys.release(dev, "v0.2.0", b)
    git(dev, "push", "-q", "origin", "--tags")
    r = ctl(env, "update-self")
    assert r.returncode == 0, r.stderr
    assert git(stable, "rev-parse", "HEAD") == b
    assert prev_of(stable) == a
    r = ctl(env, "update-self")
    assert r.returncode == 0, r.stderr
    assert "already up to date" in r.stdout


def test_update_self_never_moves_stable_back_to_an_older_tag(tmp_path, release_keys):
    env, dev, stable, a, b = make_world(tmp_path)
    with_origin(tmp_path, dev)
    trust(env, release_keys)
    git(stable, "merge", "--ff-only", "-q", b)
    release_keys.release(dev, "v0.1.0", a)
    git(dev, "push", "-q", "origin", "--tags")
    r = ctl(env, "update-self")
    assert r.returncode == 0, r.stderr
    assert "already up to date" in r.stdout
    assert git(stable, "rev-parse", "HEAD") == b


def test_version_names_the_release_and_the_stable_commit(tmp_path):
    env, dev, stable, a, b = make_world(tmp_path)
    git(dev, "tag", "v0.1.0", a)
    r = ctl(env, "version")
    assert r.returncode == 0, r.stderr
    version = (ROOT / "VERSION").read_text().strip()
    assert r.stdout.splitlines()[0] == f"kuwai {version}"
    assert "stable  v0.1.0" in r.stdout


def test_rollback_undoes_the_migrations_the_older_release_lacks(tmp_path):
    env, dev, stable, a, b = make_world(tmp_path)
    runner = dev / "bin/kuwai-migrations"
    runner.write_text('#!/bin/sh\n[ "$1" = --undo ] && echo "$@" >> "$XDG_STATE_HOME/undo-args"\nexit 0\n')
    (dev / "migrations").mkdir()
    (dev / "migrations/0009-new.sh").write_text("# what: x\n# touches: $XDG_STATE_HOME/kuwai/x\n")
    git(dev, "add", "-A")
    git(dev, "commit", "-qm", "C")
    assert ctl(env, "promote").returncode == 0
    done = Path(env["XDG_STATE_HOME"]) / "kuwai/migrations/done"
    done.mkdir(parents=True)
    (done / "0009-new.sh").write_text("now\n")
    r = ctl(env, "rollback")
    assert r.returncode == 0, r.stderr
    assert git(stable, "rev-parse", "HEAD") == a
    assert (Path(env["XDG_STATE_HOME"]) / "undo-args").read_text().split() == ["--undo", "0009-new.sh"]


def test_promote_and_rollback_with_a_standalone_stable_clone(tmp_path):
    env, dev, stable, a, b = make_world(tmp_path)
    git(dev, "worktree", "remove", "--force", str(stable))
    subprocess.run(["git", "clone", "-q", "--branch", "stable", str(dev), str(stable)], check=True, env=GIT_ENV)
    state = Path(env["XDG_STATE_HOME"]) / "kuwai"
    state.mkdir(parents=True, exist_ok=True)
    moved = tmp_path / "elsewhere"
    dev.rename(moved)
    (state / "dev-root").write_text(f"{moved}\n")
    r = ctl(env, "promote")
    assert r.returncode == 0, r.stderr
    assert git(stable, "rev-parse", "HEAD") == b
    r = ctl(env, "rollback")
    assert r.returncode == 0, r.stderr
    assert git(stable, "rev-parse", "HEAD") == a


def test_update_self_needs_a_release_or_an_explicit_ref(tmp_path):
    env, dev, stable, a, b = make_world(tmp_path)
    with_origin(tmp_path, dev)
    r = ctl(env, "update-self")
    assert r.returncode != 0 and "no release tag" in r.stderr
    assert git(stable, "rev-parse", "HEAD") == a, "no silent branch fallback"
    r = ctl({**env, "KUWAI_UPDATE_REF": "origin/main"}, "update-self")
    assert r.returncode != 0 and "ignored now" in r.stderr, "an ambient variable no longer moves stable"
    assert git(stable, "rev-parse", "HEAD") == a
    r = ctl(env, "update-self", "--ref", "origin/main")
    assert r.returncode == 0, r.stderr
    assert git(stable, "rev-parse", "HEAD") == b


def test_update_self_ignores_local_only_tags_and_refuses_a_moved_release(tmp_path, release_keys):
    env, dev, stable, a, b = make_world(tmp_path)
    origin = with_origin(tmp_path, dev)
    trust(env, release_keys)
    release_keys.release(dev, "v0.1.0", a)
    git(dev, "push", "-q", "origin", "--tags")
    release_keys.release(dev, "v9.0.0", b)
    r = ctl(env, "update-self")
    assert r.returncode == 0, r.stderr
    assert git(stable, "rev-parse", "HEAD") == a, "a tag origin doesn't have is never picked"
    git(dev, "tag", "-f", "-a", "-m", "moved", "v0.1.0", b)
    git(dev, "push", "-q", "-f", "origin", "v0.1.0")
    r = ctl(env, "update-self")
    assert r.returncode != 0 and "points somewhere else" in r.stderr
    assert git(stable, "rev-parse", "HEAD") == a


@pytest.mark.parametrize("tag, why", [
    ("unsigned", "isn't signed"),
    ("theirs", "isn't a kuwai release key"),
    ("no-digest", "digest of its files"),
    ("other-tree", "aren't the ones its signature names"),
])
def test_update_self_refuses_a_release_that_isnt_one(tmp_path, release_keys, tag, why):
    k = release_keys
    env, dev, stable, a, b = make_world(tmp_path)
    with_origin(tmp_path, dev)
    trust(env, k)
    if tag == "unsigned":
        git(dev, "tag", "-a", "-m", "r", "v0.2.0", b)
    elif tag == "theirs":
        k.release(dev, "v0.2.0", b, fpr=k.theirs)
    elif tag == "no-digest":
        k.release(dev, "v0.2.0", b, line=False)
    else:
        k.release(dev, "v0.2.0", b, digest=k.digest(dev, a))
    git(dev, "push", "-q", "origin", "--tags")
    r = ctl(env, "update-self")
    assert r.returncode != 0 and why in r.stderr, r.stderr
    assert git(stable, "rev-parse", "HEAD") == a


def test_update_self_refuses_everything_while_no_release_key_is_listed(tmp_path, release_keys):
    env, dev, stable, a, b = make_world(tmp_path)
    with_origin(tmp_path, dev)
    release_keys.release(dev, "v0.2.0", b)
    git(dev, "push", "-q", "origin", "--tags")
    r = ctl(env, "update-self")
    assert r.returncode != 0 and "holds no key" in r.stderr
    assert git(stable, "rev-parse", "HEAD") == a


def test_update_self_trusts_the_keys_the_running_release_lists(tmp_path, release_keys):
    k = release_keys
    env, dev, stable, a, b = make_world(tmp_path)
    k.signers(dev / "release-signers", k.mine)
    git(dev, "add", "release-signers")
    git(dev, "commit", "-qm", "signers")
    assert ctl(env, "promote").returncode == 0
    (dev / "hypr/next.lua").write_text("return 3\n")
    git(dev, "add", "-A")
    git(dev, "commit", "-qm", "D")
    with_origin(tmp_path, dev)
    k.release(dev, "v0.3.0")
    git(dev, "push", "-q", "origin", "--tags")
    r = ctl(env, "update-self")
    assert r.returncode == 0, r.stderr
    assert git(stable, "rev-parse", "HEAD") == git(dev, "rev-parse", "HEAD")


def test_kuwai_release_signs_with_the_listed_key_and_nothing_else(tmp_path, release_keys):
    k = release_keys
    env, dev, stable, a, b = make_world(tmp_path)
    env = {**env, "GNUPGHOME": k.home}
    k.signers(dev / "release-signers", k.mine)
    git(dev, "add", "release-signers")
    git(dev, "commit", "-qm", "signers")
    r = ctl({**env, "KUWAI_RELEASE_KEY": k.theirs}, "release", "v1.0.0")
    assert r.returncode != 0 and "isn't in release-signers" in r.stderr
    assert git(dev, "tag", "-l", "v1.0.0") == "", "no tag from a key that isn't listed"
    assert ctl(env, "release", "1.0").returncode == 2
    r = ctl(env, "release", "v1.0.0")
    assert r.returncode == 0, r.stderr
    raw = git(dev, "cat-file", "tag", "v1.0.0")
    assert "-----BEGIN PGP SIGNATURE-----" in raw
    assert f"kuwai-tree-sha256 {k.digest(dev, 'HEAD')}" in raw
    assert git(dev, "rev-parse", "v1.0.0^{commit}") == git(dev, "rev-parse", "HEAD")
    v = subprocess.run([str(ROOT / "bin/kuwai-verify"), "tag", str(dev), "v1.0.0", "--signers", str(dev / "release-signers")],
                       capture_output=True, text=True, env=GIT_ENV)
    assert v.returncode == 0 and k.mine in v.stdout, v.stderr


@pytest.mark.parametrize("where, attr", [(".gitattributes", "export-ignore"), ("hypr/.gitattributes", "export-subst"),
                                         (".git/info/attributes", "export-ignore")])
def test_kuwai_release_refuses_attributes_that_make_an_archive_differ_from_a_checkout(tmp_path, release_keys, where, attr):
    k = release_keys
    env, dev, stable, a, b = make_world(tmp_path)
    env = {**env, "GNUPGHOME": k.home}
    k.signers(dev / "release-signers", k.mine)
    (dev / where).parent.mkdir(parents=True, exist_ok=True)
    (dev / where).write_text(f"hypr/extra.lua {attr}\n")
    git(dev, "add", "-A")
    git(dev, "commit", "-qm", "attributes")
    r = ctl(env, "release", "v1.0.0")
    assert r.returncode != 0 and attr in r.stderr, r.stderr
    assert git(dev, "tag", "-l", "v1.0.0") == ""


def test_kuwai_release_refuses_while_release_signers_holds_no_key(tmp_path, release_keys):
    env, dev, stable, a, b = make_world(tmp_path)
    r = ctl({**env, "GNUPGHOME": release_keys.home}, "release", "v1.0.0")
    assert r.returncode != 0 and "holds no key" in r.stderr
    assert git(dev, "tag", "-l", "v1.0.0") == ""


def test_a_forward_rollback_whose_migration_fails_activates_nothing(tmp_path):
    env, dev, stable, a, b = make_world(tmp_path)
    fail = tmp_path / "fail-migrations"
    (dev / "bin/kuwai-migrations").write_text(
        '#!/bin/sh\n[ -n "$KUWAI_TEST_CALLS" ] && echo "kuwai-migrations $*" >> "$KUWAI_TEST_CALLS"\n'
        f'[ -z "$1" ] && [ -e "{fail}" ] && exit 1\nexit 0\n')
    git(dev, "add", "-A")
    git(dev, "commit", "-qm", "C")
    c = git(dev, "rev-parse", "HEAD")
    calls = tmp_path / "calls"
    env = {**env, "KUWAI_TEST_CALLS": str(calls)}
    assert ctl(env, "promote").returncode == 0
    assert ctl(env, "rollback").returncode == 0
    assert git(stable, "rev-parse", "HEAD") == a and prev_of(stable) == c
    state = Path(env["XDG_STATE_HOME"]) / "kuwai"
    state.mkdir(parents=True, exist_ok=True)
    (state / "channel").write_text("stable\n")
    fail.write_text("")
    calls.write_text("")
    r = ctl(env, "rollback")
    assert r.returncode != 0, r.stdout
    assert "nothing was rolled forward" in r.stderr
    assert git(stable, "rev-parse", "HEAD") == a, "stable stays where it was"
    assert prev_of(stable) == c, "the rollback target is kept for another try"
    assert "kuwai-shell" not in calls.read_text(), "nothing was activated"
    fail.unlink()
    r = ctl(env, "rollback")
    assert r.returncode == 0, r.stderr
    assert git(stable, "rev-parse", "HEAD") == c


def test_a_second_rollback_moves_forward_and_runs_the_migrations(tmp_path):
    env, dev, stable, a, b = make_world(tmp_path)
    calls = tmp_path / "calls"
    env = {**env, "KUWAI_TEST_CALLS": str(calls)}
    assert ctl(env, "promote").returncode == 0
    calls.write_text("")
    assert ctl(env, "rollback").returncode == 0
    assert git(stable, "rev-parse", "HEAD") == a
    assert "kuwai-migrations \n" not in calls.read_text(), "going back undoes; it doesn't run them forward"
    calls.write_text("")
    r = ctl(env, "rollback")
    assert r.returncode == 0, r.stderr
    assert git(stable, "rev-parse", "HEAD") == b
    assert "kuwai-migrations \n" in calls.read_text(), "going forward again runs that release's migrations"


def test_update_self_redials_a_connection_that_hangs_unless_you_set_your_own_ssh(tmp_path):
    env, dev, stable, a, b = make_world(tmp_path)
    git(dev, "remote", "add", "origin", "git@github.invalid:kuwai/kuwai.git")
    log = tmp_path / "ssh-args"
    for name in ("ssh", "my-ssh"):
        fake = tmp_path / "ssh-bin" / name
        fake.parent.mkdir(exist_ok=True)
        fake.write_text(f'#!/bin/sh\necho "{name} $*" >> "{log}"\nexit 1\n')
        fake.chmod(0o755)
    env = {**env, "PATH": f"{tmp_path / 'ssh-bin'}:{env['PATH']}"}
    assert ctl(env, "update-self").returncode != 0
    said = log.read_text()
    assert "ConnectTimeout=5" in said and "ConnectionAttempts=1" in said and said.count("ConnectTimeout=5") >= 3
    log.unlink()
    git(stable, "config", "core.sshCommand", str(tmp_path / "ssh-bin/my-ssh"))
    ctl(env, "update-self")
    assert log.read_text().startswith("my-ssh") and "ConnectTimeout" not in log.read_text()


@pytest.mark.parametrize("phase", ["fetch", "shell", "greeter", "merge", "previous", "migration", "activate"])
def test_update_retry_finishes_after_interruption(tmp_path, phase):
    import signal
    import time

    env, dev, stable, original, _ = make_world(tmp_path)
    trigger = tmp_path / "paused"
    calls = tmp_path / "finished"
    env.update(PAUSE_PHASE=phase, PAUSED=str(trigger), FINISHED=str(calls))
    pause = """
pause() {
    if [ "$PAUSE_PHASE" = "$1" ]; then
        touch "$PAUSED"
        exec /usr/bin/sleep 30
    fi
}
"""
    stub = tmp_path / "stubs/git"
    stub.write_text('#!/bin/sh\n' + pause + """
/usr/bin/git "$@" || exit $?
case "$*" in
    *" fetch "*) pause fetch ;;
    *" merge --ff-only "*) pause merge ;;
    *" branch -f stable-prev "*) pause previous ;;
esac
exit 0
""")
    stub.chmod(0o700)
    for tool, body in {
        "loadtest": 'if [ "$2" = greeter.qml ]; then pause greeter; else pause shell; fi',
        "migrations": 'pause migration; echo migrated >> "$FINISHED"',
        "shell": 'pause activate; echo started >> "$FINISHED"',
    }.items():
        (dev / "bin" / ("kuwai-" + tool)).write_text("#!/bin/sh\n" + pause + body + "\n")
    git(dev, "commit", "-qam", "Fixture tools")
    target = git(dev, "rev-parse", "HEAD")
    git(stable, "merge", "--ff-only", "-q", target)
    original = target
    (dev / "hypr/change.lua").write_text("return true\n")
    git(dev, "add", "hypr/change.lua")
    git(dev, "commit", "-qm", "Next release")
    target = git(dev, "rev-parse", "HEAD")
    with_origin(tmp_path, dev)
    channel = Path(env["XDG_STATE_HOME"]) / "kuwai/channel"
    channel.parent.mkdir()
    channel.write_text("stable\n")
    args = ["update-self", "--ref", "origin/main"]
    with subprocess.Popen([CTL, *args], env=env, start_new_session=True, stdout=subprocess.PIPE,
                          stderr=subprocess.PIPE) as child:
        try:
            deadline = time.monotonic() + 10
            while not trigger.exists() and child.poll() is None and time.monotonic() < deadline:
                time.sleep(0.02)
            assert trigger.exists()
        finally:
            if child.poll() is None:
                os.killpg(child.pid, signal.SIGKILL)
    env["PAUSE_PHASE"] = ""
    r = ctl(env, *args)
    assert r.returncode == 0, r.stderr
    assert git(stable, "rev-parse", "HEAD") == target
    assert prev_of(stable) == original
    assert calls.read_text().splitlines()[-2:] == ["migrated", "started"]
    before = calls.read_bytes()
    assert ctl(env, *args).returncode == 0
    assert calls.read_bytes() == before


def test_update_stays_put_when_pin_cannot_be_recorded(tmp_path, release_keys):
    env, dev, stable, original, _ = make_world(tmp_path)
    with_origin(tmp_path, dev)
    trust(env, release_keys)
    release_keys.release(dev, "v0.2.0")
    git(dev, "push", "-q", "origin", "--tags")
    pins = Path(env["XDG_STATE_HOME"]) / "kuwai/release-pins"
    pins.mkdir(parents=True)
    result = ctl(env, "update-self")
    assert result.returncode and git(stable, "rev-parse", "HEAD") == original


def test_failed_signed_upgrade_restores_previous_checkout(tmp_path, release_keys):
    env, dev, stable, a, b = make_world(tmp_path)
    trust(env, release_keys)
    (dev / "bin/kuwai-migrations").write_text('#!/bin/sh\n[ "$1" = --undo ]\n')
    git(dev, "commit", "-qam", "broken migration")
    release_keys.release(dev, "v0.1.0", a)
    release_keys.release(dev, "v0.2.0", git(dev, "rev-parse", "HEAD"))
    git(dev, "remote", "add", "origin", str(dev))
    result = ctl(env, "update-self")
    assert result.returncode and "rolled back" in result.stderr, result.stdout + result.stderr
    assert git(stable, "rev-parse", "HEAD") == a
    assert not (stable / "hypr/extra.lua").exists()
    assert not git(stable, "status", "--porcelain")


def test_connection_lost_after_listing_tags_keeps_the_checkout(tmp_path):
    env, dev, stable, a, b = make_world(tmp_path)
    git(dev, "remote", "add", "origin", str(dev))
    git(dev, "tag", "v1.0.0", b)
    shim = tmp_path / "stubs/git"
    shim.write_text("""#!/bin/sh
case " $* " in
    *" fetch "*) echo "connection reset during transfer" >&2; exit 1 ;;
esac
exec /usr/bin/git "$@"
""")
    shim.chmod(0o755)
    result = ctl(env, "update-self")
    assert result.returncode and "connection reset during transfer" in result.stderr
    assert "desktop is unchanged" in result.stderr and "Retry" in result.stderr
    assert git(stable, "rev-parse", "HEAD") == a
    assert not git(stable, "status", "--porcelain")


def test_signed_update_restarts_old_shell_when_new_shell_fails(tmp_path, release_keys):
    env, dev, stable, a, b = make_world(tmp_path)
    trust(env, release_keys)
    calls = tmp_path / "calls"
    env["KUWAI_TEST_CALLS"] = str(calls)
    state = Path(env["XDG_STATE_HOME"]) / "kuwai"
    state.mkdir()
    (state / "channel").write_text("stable\n")
    (dev / "bin/kuwai-shell").write_text('#!/bin/sh\necho failed-shell >> "$KUWAI_TEST_CALLS"\nexit 1\n')
    git(dev, "commit", "-qam", "shell cannot start")
    release_keys.release(dev, "v1.0.0", git(dev, "rev-parse", "HEAD"))
    git(dev, "remote", "add", "origin", str(dev))
    result = ctl(env, "update-self")
    assert result.returncode and "rolled back" in result.stderr, result.stdout + result.stderr
    assert "restored desktop" in result.stderr
    assert calls.read_text().splitlines()[-2:] == ["failed-shell", "kuwai-shell "]
    assert git(stable, "rev-parse", "HEAD") == a
    assert not git(stable, "status", "--porcelain")


@pytest.mark.parametrize("dies", [True, False])
def test_a_shell_that_starts_and_dies_again_is_rolled_back(tmp_path, dies):
    env, dev, stable, a, b = make_world(tmp_path)
    with_origin(tmp_path, dev)
    state = Path(env["XDG_STATE_HOME"]) / "kuwai"
    state.mkdir()
    (state / "channel").write_text("stable\n")
    env["KUWAI_SHELL_SETTLE"] = "0.1"
    pid = f'$(git -C "{stable}" rev-parse HEAD | grep -q {b} && date +%N || echo 41)' if dies else "41"
    (tmp_path / "stubs/systemctl").write_text(f'#!/bin/sh\ncase "$*" in *MainPID*) echo "{pid}" ;; esac\n')
    r = ctl(env, "update-self", "--ref", "origin/main")
    assert (r.returncode != 0) == dies, r.stdout + r.stderr
    assert git(stable, "rev-parse", "HEAD") == (a if dies else b)
    assert ("rolled back" in r.stderr) == dies


def test_failed_migration_undo_does_not_claim_full_recovery(tmp_path, release_keys):
    env, dev, stable, a, _ = make_world(tmp_path)
    trust(env, release_keys)
    done = Path(env["XDG_STATE_HOME"]) / "kuwai/migrations/done"
    done.mkdir(parents=True)
    (done / "0042-change.sh").touch()
    (dev / "bin/kuwai-migrations").write_text("#!/bin/sh\nexit 1\n")
    git(dev, "commit", "-qam", "migration and undo both fail")
    release_keys.release(dev, "v1.0.0", git(dev, "rev-parse", "HEAD"))
    git(dev, "remote", "add", "origin", str(dev))
    result = ctl(env, "update-self")
    assert result.returncode and "settings could not be restored" in result.stderr
    assert "rolled back" not in result.stderr
    assert git(stable, "rev-parse", "HEAD") == a


@pytest.mark.parametrize("damage", ["empty", "missing", "tag", "blob", "refs"])
def test_a_download_cut_by_a_power_loss_is_fetched_again(tmp_path, release_keys, damage):
    env, dev, stable, a, _ = make_world(tmp_path)
    git(dev, "worktree", "remove", "--force", str(stable))
    git(tmp_path, "clone", "-q", str(dev), str(stable))
    git(stable, "checkout", "-q", "-B", "stable", a)
    git(stable, "remote", "set-url", "origin", str(with_origin(tmp_path, dev)))
    trust(env, release_keys)
    (dev / "hypr/extra.lua").write_text("return 2\n")
    git(dev, "commit", "-qam", "C")
    release_keys.release(dev, "v0.2.0")
    git(dev, "push", "-q", "origin", "--tags")
    git(stable, "-c", "fetch.unpackLimit=1000", "fetch", "-q", "--no-tags", "origin", "+refs/tags/v0.2.0:refs/kuwai/release/v0.2.0")
    objects = stable / ".git/objects"
    want = git(dev, "rev-parse", "v0.2.0^{commit}")
    targets = (want, git(dev, "rev-parse", "v0.2.0^{tree}"), git(dev, "rev-parse", "v0.2.0:hypr/extra.lua"))
    if damage == "refs":
        targets = ()
        for path in ("refs/kuwai/release/v0.2.0", "refs/tags/v0.2.0"):
            (stable / ".git" / path).write_bytes(b"")
    elif damage == "tag":
        targets = (git(dev, "rev-parse", "v0.2.0"),)
    elif damage == "blob":
        targets = targets[-1:]
    for name in targets:
        path = objects / name[:2] / name[2:]
        path.chmod(0o644)
        if damage == "empty":
            path.write_bytes(b"")
        else:
            path.unlink()
    r = ctl(env, "update-self")
    assert r.returncode == 0, r.stdout + r.stderr
    assert "cut off" in r.stderr
    assert git(stable, "rev-parse", "HEAD") == want and (stable / "hypr/extra.lua").read_text() == "return 2\n"


def test_files_half_written_by_a_cut_update_do_not_block_the_next(tmp_path):
    env, dev, stable, a, b = make_world(tmp_path)
    with_origin(tmp_path, dev)
    git_dir = Path(git(stable, "rev-parse", "--absolute-git-dir"))
    (stable / "hypr/init.lua").write_text("")
    (stable / "hypr/extra.lua").write_text("")
    r = ctl(env, "update-self", "--ref", "origin/main")
    assert r.returncode and "uncommitted changes" in r.stderr, "without the note of an update they are yours"
    (git_dir / "kuwai-update-pending").write_text(f"{a} {b} -\n")
    r = ctl(env, "update-self", "--ref", "origin/main")
    assert r.returncode == 0, r.stdout + r.stderr
    assert git(stable, "rev-parse", "HEAD") == b and not git(stable, "status", "--porcelain")
    assert (stable / "hypr/init.lua").read_text() == "return {}\n"
    assert "cut off" in git(stable, "stash", "list")


def test_an_update_is_on_the_disk_before_its_note_and_before_it_goes_on(tmp_path):
    env, dev, stable, a, b = make_world(tmp_path)
    with_origin(tmp_path, dev)
    calls, pending = tmp_path / "syncs", Path(git(stable, "rev-parse", "--absolute-git-dir")) / "kuwai-update-pending"
    shim = tmp_path / "stubs/sync"
    shim.write_text(f'#!/bin/sh\n[ -e "{pending}" ] && p=noted || p=before\necho "$p $(git -C "{stable}" rev-parse HEAD)" >>"{calls}"\n')
    shim.chmod(0o755)
    assert ctl(env, "update-self", "--ref", "origin/main").returncode == 0
    assert calls.read_text().splitlines() == [f"before {a}", f"noted {a}", f"noted {b}", f"noted {b}"]


def test_versions_names_the_one_in_use_and_the_one_rollback_goes_to(tmp_path):
    env, _dev, stable, a, b = make_world(tmp_path)
    (Path(env["XDG_STATE_HOME"]) / "kuwai").mkdir(parents=True, exist_ok=True)
    (Path(env["XDG_STATE_HOME"]) / "kuwai/channel").write_text("stable\n")

    def versions():
        got = subprocess.run([CTL, "versions"], env=env, capture_output=True, text=True, timeout=30)
        assert got.returncode == 0, got.stderr
        return json.loads(got.stdout)

    assert versions() == {"channel": "stable", "now": versions()["now"], "other": None, "newer": False}
    git(stable, "branch", "-f", "stable-prev", b)
    now = versions()
    assert (now["now"]["id"], now["other"]["id"], now["newer"]) == (a[:8], b[:8], True)
    git(stable, "merge", "-q", "--ff-only", b)
    git(stable, "branch", "-f", "stable-prev", a)
    now = versions()
    assert (now["now"]["id"], now["other"]["id"], now["newer"]) == (b[:8], a[:8], False)
    assert now["now"]["at"] > 1_000_000_000_000


@pytest.mark.parametrize("starts", [True, False])
def test_hyprland_never_reads_files_half_changed(tmp_path, starts):
    env, dev, stable, a, b = make_world(tmp_path)
    calls = tmp_path / "calls"
    watching = tmp_path / "watching"
    watching.write_text("false")
    (tmp_path / "home/.local/state/kuwai").mkdir(parents=True)
    (tmp_path / "home/.local/state/kuwai/channel").write_text("stable\n")
    (tmp_path / "stubs/hyprctl").write_text(f'''#!/bin/sh
[ -e {stable}/hypr/extra.lua ] && has=new || has=old
case "$*" in
    getoption*) printf '{{"option": "misc:disable_autoreload", "bool": %s}}' "$(cat {watching})" ;;
    *"autoreload = true"*) echo "$has hold" >> {calls}; printf true > {watching} ;;
    *"autoreload = false"*) echo "$has watch" >> {calls}; printf false > {watching} ;;
    reload) echo "$has reload" >> {calls}; printf false > {watching} ;;
esac
exit 0
''')
    if not starts:
        (dev / "bin/kuwai-shell").write_text("#!/bin/sh\n[ ! -e \"$(dirname \"$0\")/../hypr/extra.lua\" ]\n")
        git(dev, "commit", "-qam", "C")
    r = subprocess.run(["bash", str(CTL), "promote"], env=env, capture_output=True, text=True, cwd=dev, timeout=60)
    seen = calls.read_text().split("\n")[:-1]
    if starts:
        assert r.returncode == 0, r.stderr
        assert seen == ["old hold", "new reload", "new watch"]
    else:
        assert r.returncode == 1 and git(stable, "rev-parse", "HEAD") == a
        assert seen == ["old hold", "new reload", "new hold", "old reload", "old watch"]


@pytest.mark.parametrize("step", ["ls-remote", "fetch"])
def test_self_update_redials_without_accepting_partial_output(tmp_path, step):
    env, dev, stable, a, b = make_world(tmp_path)
    with_origin(tmp_path, dev)
    count = tmp_path / "count"
    shim = tmp_path / "stubs/git"
    shim.write_text(f"""#!/bin/sh
case " $* " in
  *" {step} "*)
    echo x >> "{count}"
    if [ "$(wc -l < "{count}")" -lt 3 ]; then
      echo 'bad refs/tags/v99.0.0'
      exit 1
    fi ;;
esac
exec /usr/bin/git "$@"
""")
    shim.chmod(0o755)
    result = ctl(env, "update-self", *(["--ref", "origin/main"] if step == "fetch" else []))
    assert count.read_text().splitlines() == ["x"] * 3
    assert "v99.0.0" not in result.stderr
    assert git(stable, "rev-parse", "HEAD") == (b if step == "fetch" else a)


@pytest.mark.parametrize("connected", [True, False])
def test_git_stalls_end_at_the_connection_or_transfer_deadline(tmp_path, connected):
    import runpy
    import time
    verifier = runpy.run_path(str(ROOT / "bin/kuwai-verify"))
    fake = tmp_path / "git"
    fake.write_text("#!/bin/sh\n" + ('echo packet > "$GIT_TRACE_PACKET"\n' if connected else '') + "sleep 20\n")
    fake.chmod(0o755)
    started = time.monotonic()
    r = verifier["network_git"]([str(fake), "fetch"], {"PATH": "/usr/bin"}, connect=0.15, total=0.6, attempts=1)
    elapsed = time.monotonic() - started
    assert r.returncode and b"timed out" in r.stderr
    assert (0.55 <= elapsed < 2) if connected else (0.12 <= elapsed < 0.55)


def test_a_damaged_update_note_does_not_stash_local_changes(tmp_path):
    env, dev, stable, a, _ = make_world(tmp_path)
    with_origin(tmp_path, dev)
    path = stable / "hypr/init.lua"
    path.write_text("owner's edit")
    journal = Path(git(stable, "rev-parse", "--absolute-git-dir")) / "kuwai-update-pending"
    journal.write_text(f"{a} truncated\n")
    assert ctl(env, "update-self").returncode
    assert path.read_text() == "owner's edit"
    assert not git(stable, "stash", "list")


@pytest.mark.parametrize("failure", ["empty", "old-lock", "live-lock", "unrelated-lock"])
def test_cut_while_saving_rollback_point_can_finish(tmp_path, failure):
    env, dev, stable, prior, target = make_world(tmp_path)
    with_origin(tmp_path, dev)
    git(stable, "merge", "--ff-only", "-q", target)
    gd = Path(git(stable, "rev-parse", "--absolute-git-dir"))
    marker = gd / "kuwai-update-pending"
    marker.write_text(f"{prior} {target} -\n")
    ref = Path(git(stable, "rev-parse", "--path-format=absolute", "--git-path", "refs/heads/stable-prev"))
    if failure == "empty":
        ref.write_bytes(b"")
    else:
        lock = ref.with_suffix(".lock")
        lock.write_text((target if failure == "unrelated-lock" else prior) + "\n")
        if failure != "live-lock":
            awk = tmp_path / "stubs/awk"
            awk.write_text('#!/bin/sh\ncase "$*" in *"/proc/stat") echo 4102444800 ;; *) exec /usr/bin/awk "$@" ;; esac\n')
            awk.chmod(0o755)
    result = ctl(env, "update-self")
    if failure in ("live-lock", "unrelated-lock"):
        assert result.returncode and marker.exists() and lock.exists()
        return
    assert result.returncode == 0, result.stderr
    assert prev_of(stable) == prior and git(stable, "rev-parse", "HEAD") == target
    assert not marker.exists()
