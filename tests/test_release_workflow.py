import hashlib
import re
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
    assert workflow["on"]["push"] == {"tags": ["v*"]}
    inputs = workflow["on"]["workflow_dispatch"]["inputs"]
    assert inputs["tag"]["required"] is False
    assert inputs["require_minisign"]["type"] == "boolean"
    assert workflow["env"]["RELEASE_TAG"] == "${{ inputs.tag || github.ref_name }}"
    assert workflow["env"]["RELEASE_SIGNER"] == "7C78CB855D504BDF3E9B74AFF150E88B50720270"
    assert workflow["permissions"] == {"contents": "read"}
    verify, publish = (workflow["jobs"][name] for name in ("verify", "publish"))
    assert "permissions" not in verify
    assert set(publish["needs"]) == {"verify", "checks"}
    assert "if" not in publish
    gate = workflow["jobs"]["checks"]
    assert gate["needs"] == "verify"
    assert gate["uses"] == "./.github/workflows/shell-check.yml"
    assert gate["with"]["commit"] == "${{ needs.verify.outputs.commit }}"
    assert publish["permissions"] == {"contents": "write", "id-token": "write", "attestations": "write"}
    assert not any("secrets." in str(step) for step in verify["steps"])
    checks = next(step["run"] for step in verify["steps"] if step.get("name") == "Run release checks")
    for cmd in ("bun test", "bunx -p typescript@5.8.3 tsc -p tsconfig.check.json", "bin/kuwai-verify-states --self-test",
                "bin/kuwai-tokens --check", "bin/kuwai-comments --check", "bin/kuwai-a11y --check"):
        assert cmd in checks.splitlines()


def run_step(workflow, name, cwd, **env):
    step = next(s for job in workflow["jobs"].values() for s in job.get("steps", []) if s.get("name") == name)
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
    sha = release_keys.git(tmp_path, "rev-parse", "HEAD")
    output = tmp_path / "outputs"

    def guard(ref=tag, event="push", name="v1.2.3", signer=release_keys.mine):
        return run_step(workflow, "Verify release tag", tmp_path, GITHUB_REF=ref, GITHUB_EVENT_NAME=event,
                        GITHUB_SHA=sha, RELEASE_TAG=name, RELEASE_SIGNER=signer, GITHUB_OUTPUT=str(output))

    assert guard().returncode
    release_keys.git(tmp_path, "tag", "-d", "v1.2.3")
    release_keys.release(tmp_path, "v1.2.3")
    assert guard(signer=release_keys.theirs).returncode
    assert guard("refs/heads/v1.2.3").returncode
    assert guard(event="workflow_dispatch", name="v1.2.4").returncode
    assert guard(event="workflow_dispatch", name="HEAD").returncode
    result = guard()
    assert result.returncode == 0, result.stderr
    assert f"commit={sha}" in output.read_text()
    release_keys.git(tmp_path, "commit", "--allow-empty", "-qm", "different HEAD")
    assert guard("refs/heads/main", "workflow_dispatch").returncode == 0
    assert release_keys.git(tmp_path, "rev-parse", "HEAD") == sha
    (pkg / "PKGBUILD").write_text("pkgver=1.2.4\n")
    assert guard().returncode


def test_workflow_pins_and_full_matrix(workflow):
    yaml = pytest.importorskip("yaml")
    checks = yaml.safe_load((WORKFLOW.parent / "shell-check.yml").read_text())
    assert checks["on"]["workflow_call"]["inputs"]["commit"]["required"]
    for config in (workflow, checks):
        steps = [step for job in config["jobs"].values() for step in job.get("steps", [])]
        for step in steps:
            if "uses" in step:
                assert re.fullmatch(r"[^@]+@[a-f0-9]{40}", step["uses"])
                if step["uses"].startswith("oven-sh/setup-bun@"):
                    assert step["with"]["bun-version"] == "1.4.5"
                if config is checks and step["uses"].startswith("actions/checkout@"):
                    assert step["with"]["ref"] == "${{ inputs.commit || github.sha }}"
        assert any("bunx -p typescript@5.8.3 tsc" in step.get("run", "") for step in steps)
    jobs = checks["jobs"]
    lint = str(jobs["lint"]["steps"])
    assert "qmllint" in lint and "tests/hypr/test_*.lua" in lint
    static = jobs["static"]
    assert "python -m pytest" in str(static["steps"])
    shards = [row["pytest_args"].split() for row in static["strategy"]["matrix"]["include"]]
    for suite in ("tests/security", "tests/release", "tests/act", "tests/test_release_workflow.py"):
        assert any(suite in args or ("tests" in args and f"--ignore={suite}" not in args) for args in shards)


def test_archive_and_provenance(workflow, tmp_path, release_keys):
    (tmp_path / "VERSION").write_text("1.2.3")
    release_keys.git(tmp_path, "init", "-q")
    release_keys.git(tmp_path, "add", "VERSION")
    release_keys.git(tmp_path, "commit", "-qm", "test")
    env = dict(RELEASE_TAG="v1.2.3", VERIFIED_COMMIT=release_keys.git(tmp_path, "rev-parse", "HEAD"))
    (tmp_path / "VERSION").write_text("dirty")
    release_keys.git(tmp_path, "commit", "-qam", "different HEAD")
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
    assert run_step(workflow, "Sign checksums when configured", tmp_path, MINISIGN_SECRET_KEY="",
                    REQUIRE_MINISIGN="true").returncode != 0
    assert not (tmp_path / "SHA256SUMS.minisig").exists()
    steps = workflow["jobs"]["publish"]["steps"]
    sign, attest, release = steps[-3:]
    assert "secrets.MINISIGN_SECRET_KEY" in sign["env"]["MINISIGN_SECRET_KEY"]
    assert "minisign -S" in sign["run"] and "-m SHA256SUMS" in sign["run"]
    assert attest["uses"].startswith("actions/attest-build-provenance@")
    assert "if" not in attest and "if" not in release
    assert attest["with"]["subject-path"].splitlines() == ["kuwai-*.tar.gz", "SHA256SUMS"]
    assert all(s in release["run"] for s in ("gh release create", "--verify-tag", "--generate-notes",
                                             ".tar.gz", "SHA256SUMS*", "provenance.jsonl"))
