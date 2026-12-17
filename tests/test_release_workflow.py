import hashlib
import subprocess
import tarfile
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[1]
WORKFLOW = ROOT / ".github/workflows/release.yml"


@pytest.fixture(scope="module")
def workflow():
    yaml = pytest.importorskip("yaml")
    return yaml.safe_load(WORKFLOW.read_text())


def test_release_permissions_and_triggers(workflow):
    assert workflow["on"] == {"push": {"tags": ["v*"]}, "workflow_dispatch": None}
    assert workflow["permissions"] == {"contents": "read"}
    verify, publish = (workflow["jobs"][name] for name in ("verify", "publish"))
    assert "permissions" not in verify
    assert publish["needs"] == "verify"
    assert publish["permissions"] == {"contents": "write", "id-token": "write", "attestations": "write"}
    assert not any("secrets." in str(step) for step in verify["steps"])
    checks = next(step["run"] for step in verify["steps"] if step.get("name") == "Run release checks")
    for cmd in ("bun test", "bunx -p typescript tsc -p tsconfig.check.json", "bin/kuwai-verify-states --self-test",
                "bin/kuwai-tokens --check", "bin/kuwai-comments --check", "bin/kuwai-a11y --check"):
        assert cmd in checks.splitlines()


def run_step(workflow, name, cwd, **env):
    step = next(s for job in workflow["jobs"].values() for s in job["steps"] if s.get("name") == name)
    return subprocess.run(["bash", "-eo", "pipefail", "-c", step["run"]], cwd=cwd,
                          env={"PATH": "/usr/bin:/bin", "HOME": str(cwd), **env}, capture_output=True, text=True)


def test_release_guard(workflow, tmp_path, release_keys):
    pkg = tmp_path / "packaging/aur/kuwai"
    pkg.mkdir(parents=True)
    (tmp_path / "bin").mkdir()
    (tmp_path / "bin/kuwai-verify").symlink_to(ROOT / "bin/kuwai-verify")
    (tmp_path / "VERSION").write_text("1.2.3\n")
    (pkg / "PKGBUILD").write_text("pkgver=1.2.3\n")
    (pkg / ".SRCINFO").write_text("\tpkgver = 1.2.3\n")
    release_keys.signers(tmp_path / "release-signers", release_keys.mine)
    release_keys.git(tmp_path, "init", "-q")
    release_keys.git(tmp_path, "add", ".")
    release_keys.git(tmp_path, "commit", "-qm", "test")
    tag = "refs/tags/v1.2.3"
    release_keys.git(tmp_path, "tag", "v1.2.3")
    for ref in ("refs/heads/v1.2.3", "refs/tags/v1.2.4", tag):
        assert run_step(workflow, "Verify release tag", tmp_path, GITHUB_REF=ref).returncode
    release_keys.git(tmp_path, "tag", "-d", "v1.2.3")
    release_keys.release(tmp_path, "v1.2.3")
    result = run_step(workflow, "Verify release tag", tmp_path, GITHUB_REF=tag)
    assert result.returncode == 0, result.stderr
    assert run_step(workflow, "Verify release tag", tmp_path, GITHUB_REF="refs/heads/v1.2.3").returncode
    (pkg / "PKGBUILD").write_text("pkgver=1.2.4\n")
    assert run_step(workflow, "Verify release tag", tmp_path, GITHUB_REF=tag).returncode


def test_archive_and_provenance(workflow, tmp_path, release_keys):
    env = dict(GITHUB_REF_NAME="v1.2.3", GITHUB_SHA="HEAD")
    (tmp_path / "VERSION").write_text("1.2.3")
    release_keys.git(tmp_path, "init", "-q")
    release_keys.git(tmp_path, "add", "VERSION")
    release_keys.git(tmp_path, "commit", "-qm", "test")
    (tmp_path / "VERSION").write_text("dirty")
    archive = tmp_path / "kuwai-1.2.3.tar.gz"
    assert run_step(workflow, "Archive signed commit", tmp_path, **env).returncode == 0
    first = archive.read_bytes()
    assert run_step(workflow, "Archive signed commit", tmp_path, **env).returncode == 0
    assert archive.read_bytes() == first
    with tarfile.open(archive) as tar:
        assert tar.extractfile("kuwai-1.2.3/VERSION").read() == b"1.2.3"
    assert run_step(workflow, "Checksum archive", tmp_path, **env).returncode == 0
    assert (tmp_path / "SHA256SUMS").read_text() == f"{hashlib.sha256(first).hexdigest()}  {archive.name}\n"
    assert run_step(workflow, "Sign checksums when configured", tmp_path, MINISIGN_SECRET_KEY="").returncode == 0
    steps = workflow["jobs"]["publish"]["steps"]
    sign, attest, release = steps[-3:]
    assert "secrets.MINISIGN_SECRET_KEY" in sign["env"]["MINISIGN_SECRET_KEY"]
    assert "minisign -S" in sign["run"] and "-m SHA256SUMS" in sign["run"]
    assert attest["uses"] == "actions/attest-build-provenance@v2"
    assert "if" not in attest and "if" not in release
    assert attest["with"]["subject-path"].splitlines() == ["kuwai-*.tar.gz", "SHA256SUMS"]
    assert all(s in release["run"] for s in ("gh release create", "--verify-tag", "--generate-notes",
                                             ".tar.gz", "SHA256SUMS*", "provenance.jsonl"))
