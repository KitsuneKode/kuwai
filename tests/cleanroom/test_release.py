import shutil
import subprocess
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[2]


@pytest.mark.parametrize("candidate", [False, True])
def test_cleanroom_uses_the_signed_tag_and_only_the_requested_uninstaller(tmp_path, release_keys, candidate):
    repo = tmp_path / "checkout"
    repo.mkdir()
    for name in ("bin/kuwai-cleanroom", "bin/kuwai-verify", "bin/kuwai-setup", "tests/cleanroom/release.sh"):
        path = repo / name
        path.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(ROOT / name, path)
    for name in ("install.sh", "bin/kuwai_install.py", "bin/kuwai-look", "bin/kuwai-migrations", "lib/platform.sh", "packages/core.txt"):
        path = repo / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text("fixture")
    k = release_keys
    k.signers(repo / "release-signers", k.mine)
    k.git(repo, "init", "-q")
    k.git(repo, "add", ".")
    k.git(repo, "commit", "-qm", "fixture")
    k.release(repo, "v1.0.0")
    (repo / "install.sh").write_text("uncommitted")
    docker = tmp_path / "docker"
    docker.write_text("""#!/bin/bash
set -eu
input=${4%:/in:ro}
test "$1" = run && test "$2" = --rm && test "$3" = -v
test "$8" = v1.0.0
test "$(git -C "$input/repo" rev-parse refs/tags/v1.0.0)" = "$TAG_OBJECT"
if [ "$CANDIDATE" = 1 ]; then
    test "$(cat "$input/candidate/install.sh")" = fixture
else
    test ! -e "$input/candidate"
fi
echo "$input"
exit 23
""")
    docker.chmod(0o755)
    env = {"HOME": str(tmp_path), "TMPDIR": str(tmp_path), "PATH": f"{tmp_path}:/usr/bin",
           "TAG_OBJECT": k.git(repo, "rev-parse", "refs/tags/v1.0.0"), "CANDIDATE": str(int(candidate))}
    command = [repo / "bin/kuwai-cleanroom", "--release", "v1.0.0"]
    result = subprocess.run(command + (["--candidate-uninstall"] if candidate else []),
                            capture_output=True, text=True, env=env, timeout=20)
    assert result.returncode == 23, result.stdout + result.stderr
    assert not Path(result.stdout.splitlines()[-1]).exists()
    invalid = subprocess.run([*command, "--unexpected"], capture_output=True, env=env, timeout=20)
    assert invalid.returncode == 2
