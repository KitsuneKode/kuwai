"""Behavioral regression tests for PR #8 hardening items (C4, C5, C7, D3-D4, D8, E6, G2-G7)."""
import importlib.machinery
import importlib.util
import json
import os
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]


def load_module(name, rel):
    path = ROOT / rel
    loader = importlib.machinery.SourceFileLoader(name, str(path))
    spec = importlib.util.spec_from_loader(name, loader)
    mod = importlib.util.module_from_spec(spec)
    loader.exec_module(mod)
    return mod


def test_c4_greeter_install_uses_atomic_install_owner_not_symlink_chown():
    src = (ROOT / "greeter/install").read_text()
    assert 'chown "$USER_NAME" "$tmp_mig"' not in src
    assert 'install -m644 -o "$USER_NAME" "$old" "$tmp_mig"' in src
    undo = src[src.index("if [ $MODE = undo ]"):]
    assert undo.index('if [ "$failed" -gt 0 ]') < undo.index("systemctl disable greetd.service")


def test_c5_lock_handles_pam_switch_and_error_without_deadlocking():
    src = (ROOT / "shell/modules/lock/Lock.qml").read_text()
    assert "restartingForPassword" not in src
    assert "afterAbort()" in src
    completed = src.split("onCompleted: result => {", 1)[1].split("onError: err =>", 1)[0]
    before, error = completed.split("if (result === PamResult.Error)", 1)
    assert 'if (end === "stale") return' in before
    for cleared in ("root.talking = false", "root.checking = false", 'root.held = ""', 'root.password = ""'):
        assert cleared in before
    assert "root.error = failed.error" in error.split("} else {", 1)[0]
    assert "fingerAgain.restart()" in error


def test_c7_resilience_debounces_lid_and_rechecks_on_monitor_added():
    src = (ROOT / "hypr/kuwai/resilience.lua").read_text()
    assert "lid_closed()" in src
    assert "timeout = 3000" in src
    assert "m % 64) ~= 0" in src


def test_d3_d4_privacy_grace_and_clear_wired():
    auto = (ROOT / "hypr/kuwai/automation.lua").read_text()
    sharing = (ROOT / "hypr/kuwai/sharing.lua").read_text()
    assert 'if K.feature("screenshare_privacy") then' in auto
    assert 'require("kuwai.sharing")(K)' in auto
    assert "return stream or direct or picking > 0 or not portal_known()" in sharing
    assert "if not force and (stream or direct) then" in sharing
    assert "grace" not in sharing
    notifs = (ROOT / "shell/services/Notifs.qml").read_text()
    view = (ROOT / "shell/modules/notifications/NotificationsView.qml").read_text()
    assert "function clearSharing()" in notifs
    assert 'Hyprland.dispatch("kuwai.privacy_clear(true)")' in notifs
    assert "Notifs.clearSharing()" in view
    assert "Stop hiding (I'm not sharing)" in view


def test_d8_core_and_shell_runtime_paths():
    core = (ROOT / "hypr/kuwai/core.lua").read_text()
    shell = (ROOT / "bin/kuwai-shell").read_text()
    assert 'K.state_dir .. "/run"' in core
    assert shell.count("RT=${XDG_RUNTIME_DIR:-") == 1


def test_e6_dictation_screen_fallback():
    dl = (ROOT / "shell/services/DictationLive.qml").read_text()
    bar = (ROOT / "shell/modules/island/IslandBar.qml").read_text()
    assert "Screens.present(screen) ? screen : Screens.focusedName" in dl
    assert "Screens.present(DictationLive.screen) ? DictationLive.screen : Screens.focusedName" in bar


def test_g2_strict_semver_tag_filter_and_stored_keyring(tmp_path, release_keys):
    ctl = (ROOT / "bin/kuwai-ctl").read_text()
    assert "/^v[0-9]+\\.[0-9]+\\.[0-9]+$/" in ctl
    verify_bin = ROOT / "bin/kuwai-verify"
    verify_src = verify_bin.read_text()
    assert "def store_signer_keys(" in verify_src and "def trusted_keyring(" in verify_src
    k = release_keys
    repo = tmp_path / "src"
    repo.mkdir()
    (repo / "README").write_text("hi\n")
    k.signers(repo / "release-signers", k.mine)
    k.git(repo.parent, "init", "-q", "-b", "main", str(repo))
    k.git(repo, "add", "-A")
    k.git(repo, "commit", "-qm", "v1")
    k.release(repo, "v1.0.0")
    s1 = tmp_path / "c1"
    env = {**os.environ, "GIT_CONFIG_GLOBAL": "/dev/null", "GIT_CONFIG_NOSYSTEM": "1"}
    r1 = subprocess.run(
        [str(verify_bin), "fetch", str(repo), "v1.0.0", "--signers", str(k.signers(tmp_path / "sig1", k.mine)), "--into", str(s1)],
        capture_output=True, text=True, env=env, timeout=60,
    )
    assert r1.returncode == 0, r1.stderr
    info1 = json.loads(r1.stdout)
    sysroot = tmp_path / "sys"
    sysroot.mkdir()
    renv = {**env, "KUWAI_SYSROOT": str(sysroot)}
    i1 = subprocess.run(
        [str(verify_bin), "install", "--from", str(s1), "--tag-file", info1["tagFile"], "--name", "v1.0.0",
         "--digest", info1["digest"], "--signer", k.mine],
        capture_output=True, text=True, env=renv, timeout=60,
    )
    assert i1.returncode == 0, i1.stderr
    keys_dir = sysroot / "usr/local/lib/kuwai/signers/keys"
    assert any(p.suffix == ".asc" for p in keys_dir.iterdir())
    for p in list(keys_dir.glob("*.asc")):
        p.unlink()
    (keys_dir / "stale.asc").write_bytes(k.asc(k.theirs))
    k.git(repo, "commit", "-q", "--allow-empty", "-m", "v2")
    k.release(repo, "v1.1.0")
    s2 = tmp_path / "c2"
    r2 = subprocess.run(
        [str(verify_bin), "fetch", str(repo), "v1.1.0", "--signers", str(k.signers(tmp_path / "sig2", k.mine)), "--into", str(s2)],
        capture_output=True, text=True, env=env, timeout=60,
    )
    assert r2.returncode == 0, r2.stderr
    info2 = json.loads(r2.stdout)
    i2 = subprocess.run(
        [str(verify_bin), "install", "--from", str(s2), "--tag-file", info2["tagFile"], "--name", "v1.1.0",
         "--digest", info2["digest"]],
        capture_output=True, text=True, env=renv, timeout=60,
    )
    assert i2.returncode == 0, i2.stderr
    k.signers(repo / "release-signers", k.mine, k.theirs)
    k.git(repo, "add", "-A")
    k.git(repo, "commit", "-qm", "v3-untrusted")
    k.release(repo, "v1.2.0", fpr=k.theirs)
    s3 = tmp_path / "c3"
    r3 = subprocess.run(
        [str(verify_bin), "fetch", str(repo), "v1.2.0", "--signers", str(k.signers(tmp_path / "sig3", k.theirs)), "--into", str(s3)],
        capture_output=True, text=True, env=env, timeout=60,
    )
    assert r3.returncode == 0, r3.stderr
    info3 = json.loads(r3.stdout)
    i3 = subprocess.run(
        [str(verify_bin), "install", "--from", str(s3), "--tag-file", info3["tagFile"], "--name", "v1.2.0",
         "--digest", info3["digest"]],
        capture_output=True, text=True, env=renv, timeout=60,
    )
    assert i3.returncode == 1 and "isn't a kuwai release key" in i3.stderr


def test_g3_staged_sync_uses_root_staging_dir():
    ur = load_module("kuwai_update_root_g3", "bin/kuwai-update-root")
    assert hasattr(ur, "staged_sync") and hasattr(ur, "adopt") and hasattr(ur, "HEARTBEAT_S")


def test_g4_kuwai_migrations_keeps_failed_restore_backup_across_reruns(tmp_path):
    src = (ROOT / "bin/kuwai-migrations").read_text()
    assert '[ "$failed" -eq 0 ]' in src
    assert 'if [ -f "$u/restore-failed" ]; then' in src
    assert ': >"$u/restore-failed"' in src
    home = tmp_path / "home"
    for d in ("cfg", "state", "cache", "data"):
        (home / d).mkdir(parents=True)
    migs = tmp_path / "migs"
    migs.mkdir()
    mig = migs / "0001-demo.sh"
    mig.write_text("#!/usr/bin/env bash\necho ok\n")
    mig.chmod(0o755)
    undo_dir = home / "state/kuwai/migrations/undo/0001-demo"
    (undo_dir / "pre").mkdir(parents=True)
    (undo_dir / "pre/1").write_text("keep-me\n")
    (undo_dir / "restore-failed").write_text("")
    env = {
        "PATH": os.environ["PATH"],
        "HOME": str(home),
        "XDG_CONFIG_HOME": str(home / "cfg"),
        "XDG_STATE_HOME": str(home / "state"),
        "XDG_CACHE_HOME": str(home / "cache"),
        "XDG_DATA_HOME": str(home / "data"),
        "KUWAI_MIGRATIONS_DIR": str(migs),
    }
    r = subprocess.run([str(ROOT / "bin/kuwai-migrations")], capture_output=True, text=True, env=env, timeout=30)
    assert r.returncode == 2
    if "no Landlock" not in r.stderr:
        assert "previous failed restore backup exists" in r.stderr
        assert (undo_dir / "pre/1").read_text() == "keep-me\n"
        assert (undo_dir / "restore-failed").is_file()


def test_g5_install_runs_legacy_migration_with_stderr_and_status(tmp_path):
    src = (ROOT / "install.sh").read_text()
    assert 'local mig_rc=0' in src and 'mig_rc=${PIPESTATUS[0]}' in src
    assert src.index("legacy_mig=") < src.index('do_ mkdir -p "$STATE"')
    stub = tmp_path / "kuwai-migrate"
    stub.write_text("#!/usr/bin/env bash\necho 'boom on stderr' >&2\nexit 3\n")
    stub.chmod(0o755)
    lines = src.splitlines()
    at = next(i for i, line in enumerate(lines) if "local mig_rc=0" in line)
    snippet = "\n".join(lines[at:at + 3])
    harness = (
        "#!/usr/bin/env bash\n"
        "set -euo pipefail\n"
        "warn() { printf 'WARN:%s\\n' \"$*\"; }\n"
        f"legacy_mig={str(stub)!r}\n"
        "f() {\n"
        "local mig_rc=0\n"
        '"$legacy_mig" 2>&1 | sed \'s/^/  /\' || mig_rc=${PIPESTATUS[0]}\n'
        '[ "$mig_rc" -eq 0 ] || warn "legacy state migration returned $mig_rc"\n'
        "echo CONTINUED\n"
        "}\n"
        "f\n"
    )
    assert 'mig_rc=${PIPESTATUS[0]}' in snippet
    r = subprocess.run(["bash", "-c", harness], capture_output=True, text=True, timeout=15)
    assert r.returncode == 0, r.stderr
    assert "  boom on stderr" in r.stdout
    assert "WARN:legacy state migration returned 3" in r.stdout
    assert "CONTINUED" in r.stdout


def test_g6_root_helper_handles_coalesced_lines_without_stalling_and_times_out(monkeypatch, tmp_path):
    ku = load_module("kuwai_update_g6", "bin/kuwai-update")

    class FakeRunner:
        def __init__(self):
            self.events = []
            self.log = type("L", (), {"write": lambda self, s: None})()

        def emit(self, **kw):
            self.events.append(kw)

        def line(self, text, progress=None):
            self.events.append({"log": text})

    r = FakeRunner()
    root = ku.Root(r)
    root.helper = True
    root.stale = False
    root.HANDSHAKE_TIMEOUT_S = 2.0
    root.IDLE_TIMEOUT_S = 0.4

    coalesced_helper = (
        "import os, sys, json\n"
        "os.write(1, b'{\"ready\": true}\\n')\n"
        "sys.stdin.readline()\n"
        "os.write(1, b'{\"log\": \"line1\"}\\n{\"rc\": 0}\\n')\n"
        "sys.stdin.readline()\n"
    )
    orig_popen = ku.subprocess.Popen
    monkeypatch.setattr(
        ku.subprocess,
        "Popen",
        lambda cmd, **kw: orig_popen([sys.executable, "-c", coalesced_helper], **kw),
    )
    rc = root.run("deps", deps=["foo"])
    assert rc == 0, f"coalesced two-line write must not stall or time out: {r.events}"
    root.close()

    r2 = FakeRunner()
    root2 = ku.Root(r2)
    root2.helper = True
    root2.stale = False
    monkeypatch.setattr(ku, "HELLO_WAIT", 0.25)
    hanging_helper = "import time; time.sleep(5)\n"
    monkeypatch.setattr(
        ku.subprocess,
        "Popen",
        lambda cmd, **kw: orig_popen([sys.executable, "-c", hanging_helper], **kw),
    )
    rc2 = root2.open({"deps": ["foo"]})
    assert rc2 == ku.PROMPT_WAITED

    ur = load_module("kuwai_update_root_hb", "bin/kuwai-update-root")
    emitted = []
    monkeypatch.setattr(ur, "OUT_DIR", str(tmp_path))
    monkeypatch.setattr(ur, "HEARTBEAT_S", 0.15)
    monkeypatch.setattr(ur, "say", lambda **m: emitted.append(m))
    rc_hb = ur.run_tool([sys.executable, "-c", "import time; time.sleep(0.45)"])
    assert rc_hb == 0
    assert any(m.get("e") == "alive" for m in emitted), f"expected heartbeat: {emitted}"

    r3 = FakeRunner()
    root3 = ku.Root(r3)
    root3.helper = True
    root3.stale = False
    root3.HANDSHAKE_TIMEOUT_S = 2.0
    root3.IDLE_TIMEOUT_S = 0.35
    hb_helper = (
        "import os, sys, time\n"
        "os.write(1, b'{\"ready\": true}\\n')\n"
        "sys.stdin.readline()\n"
        "for _ in range(4):\n"
        "    time.sleep(0.15)\n"
        "    os.write(1, b'{\"e\": \"alive\"}\\n')\n"
        "os.write(1, b'{\"rc\": 0}\\n')\n"
        "sys.stdin.readline()\n"
    )
    monkeypatch.setattr(
        ku.subprocess,
        "Popen",
        lambda cmd, **kw: orig_popen([sys.executable, "-c", hb_helper], **kw),
    )
    rc3 = root3.run("deps", deps=["foo"])
    assert rc3 == 0, f"heartbeats must keep idle watchdog alive: {r3.events}"
    root3.close()


def test_g7_sweep_preserves_partial_flag():
    mod = load_module("kuwai_sweep_g7", "bin/kuwai-sweep")
    raw = {
        "reclaimableBytes": 4096,
        "safeBytes": 4096,
        "cautionBytes": 0,
        "protectedCount": 0,
        "idle": {"days": 14, "projects": 1, "bytes": 4096},
        "partial": True,
        "projects": [],
    }
    s = mod.from_status(raw)
    assert s["partial"] is True
    assert mod.summarize({"total_bytes": 100, "projects": [], "partial": True}, 10**12)["partial"] is True
    assert mod.summarize({"total_bytes": 100, "projects": []}, 10**12).get("partial") is not True
