import hashlib
import json
from pathlib import Path
import shutil
import subprocess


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
    subprocess.run(["/usr/bin/python3", "-I", ROOT / "greeter/stage.py", "publish", stage, result.stdout.strip()],
                   env=env, capture_output=True, timeout=10, check=True)
    manifest = json.loads((dest / "code-manifest.json").read_text())
    for name in ("brightness.py", "brightness-client.py"):
        path = f"lib/brightness/{name}"
        assert manifest[path] == hashlib.sha256((modules / name).read_bytes()).hexdigest()
        assert (dest / path).stat().st_mode & 0o777 == 0o644
    assert not (dest / "lib/brightness/untracked.py").exists()
    assert (dest / "keys").stat().st_mode & 0o777 == 0o755
    assert not (dest / "home").exists()
