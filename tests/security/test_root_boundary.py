import json
import os
from pathlib import Path
import runpy
import shutil
import stat
import subprocess

import pytest


ROOT = Path(__file__).resolve().parents[2]
SYSTEM = ROOT / "bin/kuwai-system"
FIXTURES = runpy.run_path(str(ROOT / "tests/test_kuwai_system.py"))


@pytest.fixture
def system(tmp_path):
    repo, before, current = FIXTURES["make_stable_repo"](tmp_path)
    top = tmp_path / "sysroot"
    FIXTURES["populate_drifted_sysroot"](top, before)
    env = {
        "PATH": "/usr/bin:/bin", "HOME": str(tmp_path / "home"),
        "KUWAI_STABLE_DIR": str(repo), "KUWAI_SYSROOT": str(top), "KUWAI_SYSTEM_DIRECT": "1",
    }

    def call(command="sync"):
        return subprocess.run([SYSTEM, command, "--stable", "--json"], env=env,
                              capture_output=True, text=True, timeout=15)

    return top, call, before, current


@pytest.mark.parametrize("rel", [
    "var/lib/kuwai-greeter/current", "var/lib/kuwai-greeter/generations",
    "var", "var/lib/kuwai-greeter", "var/lib/kuwai-greeter/shell",
    "var/lib/kuwai-greeter/lib", "var/lib/kuwai-greeter/home", "var/lib/kuwai-greeter/keys",
    "var/lib/kuwai-greeter/code-manifest.json", "etc/systemd", "etc/systemd/user/kuwai-auth.service",
    "usr/local/libexec", "usr/local/lib/kuwai/kuwai-update-root", "usr/local/share/kuwai/shell-auth",
])
def test_no_destination_link_is_followed(system, rel):
    top, call, before, _ = system
    path = top / rel
    outside = top.parent / "outside"
    if path.exists():
        path.rename(outside)
    path.symlink_to(outside)
    result = call()
    assert result.returncode != 0, result.stdout
    assert path.is_symlink()
    assert (top / "var/lib/kuwai-greeter/code-revision").read_text().strip() == before
    assert "wake-v1" in (top / "usr/local/libexec/kuwai-wake-root").read_text()


@pytest.mark.parametrize("rel", ["var/lib", "var/lib/kuwai-greeter", "var/lib/kuwai-greeter/code-revision",
                                  "etc/systemd/system", "usr/local/lib/kuwai/kuwai-update-root"])
def test_no_writable_installation_ancestor_or_file(system, rel):
    top, call, before, _ = system
    (top / rel).chmod(0o777)
    result = call()
    assert result.returncode != 0 and "isn't root's alone" in result.stderr
    assert (top / "var/lib/kuwai-greeter/code-revision").read_text().strip() == before


def test_manifest_parity_and_repair_preserve_data(system):
    top, call, before, current = system
    dest = top / "var/lib/kuwai-greeter"
    home = dest / "home"
    home.mkdir()
    (home / "data").write_text("untouched")

    def status():
        return json.loads(call("status").stdout)["pieces"]["greeter"]

    old = status()
    assert old["installed"] == before and old["stable"] == current
    assert old["manifest"] == "missing" and not old["brightness_parity"]
    assert call().returncode == 0
    new = status()
    assert new["installed"] == current and new["manifest_valid"] and new["brightness_parity"]
    for name in ("brightness-client.py", "brightness.py"):
        module = dest / "lib/brightness" / name
        assert stat.S_IMODE(module.stat().st_mode) == 0o644
        assert module.read_bytes() == (ROOT / "lib/brightness" / name).read_bytes()
    assert stat.S_IMODE(module.parent.stat().st_mode) == 0o755
    module.write_text("corrupt")
    changed = status()
    assert changed["manifest"] == "invalid" and not changed["brightness_parity"]
    assert changed["changed"] == ["lib/brightness/brightness.py"]
    assert call().returncode == 0
    assert status()["state"] == "current"
    (dest / "code-manifest.json").write_text("{")
    assert status()["state"] == "drifted" and not status()["manifest_valid"]
    assert call().returncode == 0
    assert (home / "data").read_text() == "untouched"


@pytest.mark.parametrize("damage", ["change", "link", "swap-failure"])
def test_reject_tampered_stage_and_roll_back_failed_publication(system, tmp_path, monkeypatch, damage):
    top, _, before, current = system
    module = runpy.run_path(str(SYSTEM))
    stage = tmp_path / "stage"
    stage.mkdir()
    target = {"channel": "stable", "rev": current, "git_repo": str(tmp_path / "stable")}
    digest = module["stage_pieces"](target, ["greeter"], stage)["greeter"]
    staged = stage / "_greeter"
    keys = staged / "keys"
    lib = module["staging"]
    dest = top / "var/lib/kuwai-greeter"
    if damage == "change":
        keys.write_text("changed after approval")
    elif damage == "link":
        keys.unlink()
        keys.symlink_to(stage / "greeter/keys")
    else:
        def fail(src, dst):
            if dst == dest / "code-revision":
                raise OSError("interrupted")
            lib.swap(src, dst)

        monkeypatch.setitem(lib.publish.__globals__, "swap", fail)
    with pytest.raises((OSError, RuntimeError)):
        lib.publish(staged, dest, top, digest)
    assert (dest / "code-revision").read_text().strip() == before
    assert list((dest / "shell").iterdir()) == []
    assert not (dest / "keys").exists() and not (dest / lib.STAMP).exists()


@pytest.mark.parametrize("rel", ["home", "home/.config", "home/.kuwai-user"])
def test_data_sync_rejects_links(tmp_path, rel):
    dest = tmp_path / "greeter"
    path = dest / rel
    path.parent.mkdir(parents=True)
    outside = tmp_path / "outside"
    outside.mkdir()
    path.symlink_to(outside)
    dest.chmod(0o555)
    try:
        result = subprocess.run([ROOT / "greeter/sync"], env={
            "PATH": "/usr/bin:/bin", "HOME": str(tmp_path), "KUWAI_GREETER_DIR": str(dest),
        }, capture_output=True, timeout=5)
        assert result.returncode != 0 and not list(outside.iterdir())
    finally:
        dest.chmod(0o755)


@pytest.mark.parametrize(("output", "action", "value"), [("DP-3", "down", 5), ("eDP-1", "up", 7)])
def test_keys_use_shared_steps_and_controller_reply(tmp_path, output, action, value):
    dest = tmp_path / "greeter"
    lib = dest / "lib/brightness"
    lib.mkdir(parents=True)
    shutil.copyfile(ROOT / "lib/brightness/brightness.py", lib / "brightness.py")
    (lib / "brightness-client.py").write_text("""
import runpy
from pathlib import Path
def runtime_dir():
    return Path(__file__).parent
def request(runtime, msg):
    api = runpy.run_path(str(runtime / 'brightness.py'))
    (runtime / 'request').write_text(str(msg))
    level = api['next_value'](6, msg['action'] == 'up', api['internal'](msg['output']))
    return dict(output=msg['output'], value=level)
""")
    keys = dest / "keys"
    shutil.copy2(ROOT / "greeter/keys", keys)
    FIXTURES["make_stub"](tmp_path / "hyprctl", 'printf "Monitor DP-1\\n focused: no\\nMonitor %s\\n focused: yes\\n" "$FOCUS"')
    run = tmp_path / "run"
    env = {"PATH": f"{tmp_path}:/usr/bin:/bin", "HOME": str(tmp_path), "FOCUS": output,
           "KUWAI_GREETER_RUN": str(run)}

    def press():
        return subprocess.run([keys, "brightness", action], env=env, capture_output=True, text=True, timeout=5)

    assert press().returncode != 0
    assert not (lib / "request").exists()
    keys.write_text(keys.read_text().replace("*reversed(lib.parents)", "lib.parent.parent, lib.parent")
                    .replace("st.st_uid != 0", f"st.st_uid != {os.getuid()}"))
    result = press()
    assert result.returncode == 0, result.stderr
    assert (lib / "request").read_text() == str({"action": action, "output": output})
    assert (run / "brightness").read_text() == f"{output} {value}\n"


@pytest.mark.parametrize("rel", ["current", "shell", "keys", "current/lib/brightness/brightness.py"])
def test_generation_rejects_redirected_code(system, rel):
    top, call, _, _ = system
    assert call().returncode == 0
    dest = top / "var/lib/kuwai-greeter"
    path = dest / rel
    path.unlink()
    outside = top.parent / "untrusted"
    outside.write_text("unchanged")
    path.symlink_to(outside)
    result = call()
    assert result.returncode != 0
    assert path.is_symlink()
    assert outside.read_text() == "unchanged"
