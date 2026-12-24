"""bin/kuwai-gate (promote's test tier) and bin/kuwai-shellcheck (the shellcheck ratchet), on throwaway repos."""
import json
import os
import shutil
import subprocess
import sys
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[1]
GATE = ROOT / "bin/kuwai-gate"
SHELLCHECK = ROOT / "bin/kuwai-shellcheck"


GIT_ENV = {**os.environ, "GIT_CONFIG_GLOBAL": "/dev/null", "GIT_CONFIG_NOSYSTEM": "1"}


def git(repo, *args):
    subprocess.run(["git", "-C", str(repo), *args], check=True, capture_output=True, env=GIT_ENV)


def commit_all(repo):
    git(repo, "add", "-A")
    git(repo, "-c", "user.name=t", "-c", "user.email=t@t", "commit", "-qm", "c")


def make_repo(tmp_path, files):
    repo = tmp_path / "repo"
    repo.mkdir()
    git(repo, "init", "-q")
    for rel, text in files.items():
        p = repo / rel
        p.parent.mkdir(parents=True, exist_ok=True)
        p.write_text(text)
    commit_all(repo)
    return repo


@pytest.mark.skipif(not shutil.which("shellcheck"), reason="needs shellcheck")
def test_a_new_shellcheck_finding_fails_and_a_baselined_one_does_not(tmp_path):
    repo = make_repo(tmp_path, {
        "bin/old": "#!/usr/bin/env bash\nx=1\n",
        "bin/clean": "#!/bin/sh\necho ok\n",
        "bin/tool.py": "#!/usr/bin/env python3\nprint(1)\n",
    })
    (repo / "bin/kuwai-shellcheck").write_bytes(SHELLCHECK.read_bytes())
    (repo / "docs").mkdir()
    (repo / "docs/shellcheck-baseline.json").write_text(json.dumps({"bin/old": {"SC2034": 1}}))
    tool = [sys.executable, str(repo / "bin/kuwai-shellcheck")]
    assert subprocess.run([*tool, "--check"], capture_output=True).returncode == 0

    (repo / "bin/new").write_text('#!/usr/bin/env bash\nset -u\necho "$bin/kuwai-term"\n')
    commit_all(repo)
    r = subprocess.run([*tool, "--check"], capture_output=True, text=True)
    assert r.returncode == 1
    assert "bin/new:3: SC2154" in r.stdout

    subprocess.run([*tool, "--update"], check=True, capture_output=True)
    assert json.loads((repo / "docs/shellcheck-baseline.json").read_text()) == {"bin/old": {"SC2034": 1}}


def gate_repo(tmp_path, test_body):
    return make_repo(tmp_path, {
        "shell/ok.test.mjs": 'import { test, expect } from "bun:test";\ntest("ok", () => expect(1).toBe(1));\n',
        "tests/test_fine.py": "def test_fine():\n    assert True\n",
        "tests/test_under.py": test_body,
        "tests/install/test_installer.py": "def test_installer():\n    assert False\n",
    })


def run_gate(repo, tmp_path, *extra):
    env = dict(os.environ, KG_MARK=str(tmp_path / "mark"), KUWAI_GATE_JOBS="2")
    return subprocess.run([sys.executable, str(GATE), "HEAD", "--repo", str(repo), *extra],
                          capture_output=True, text=True, env=env, timeout=300)


@pytest.mark.skipif(not shutil.which("bun"), reason="needs bun")
def test_a_test_that_fails_again_alone_fails_the_gate_and_is_named(tmp_path):
    repo = gate_repo(tmp_path, "def test_broken():\n    assert 1 == 2\n")
    r = run_gate(repo, tmp_path)
    assert r.returncode == 1, r.stdout
    assert "FAILED tests/test_under.py::test_broken (and failed again alone)" in r.stdout
    assert "kuwai-gate: failed: pytest" in r.stdout


@pytest.mark.skipif(not shutil.which("bun"), reason="needs bun")
def test_a_test_that_passes_alone_is_flaky_and_does_not_block(tmp_path):
    flaky = ("import os\n\ndef test_timing():\n    mark = os.environ['KG_MARK']\n"
             "    if not os.path.exists(mark):\n        open(mark, 'w').close()\n        assert False, 'slow under load'\n")
    repo = gate_repo(tmp_path, flaky)
    r = run_gate(repo, tmp_path)
    assert r.returncode == 0, r.stdout
    assert "! flaky: tests/test_under.py::test_timing (failed at load" in r.stdout
    assert "kuwai-gate: passed" in r.stdout and "1 flaky" in r.stdout


@pytest.mark.skipif(not shutil.which("bun"), reason="needs bun")
def test_a_bun_test_that_passes_alone_is_flaky_and_does_not_block(tmp_path):
    repo = gate_repo(tmp_path, "def test_ok():\n    assert True\n")
    (repo / "shell/timing.test.mjs").write_text(
        'import { test, expect } from "bun:test";\nimport { existsSync, writeFileSync } from "node:fs";\n'
        'test("renders > 3,000 copies (fast)", () => {\n  const m = process.env.KG_MARK + ".bun";\n'
        '  if (!existsSync(m)) { writeFileSync(m, ""); expect("slow").toBe("fast"); }\n});\n')
    commit_all(repo)
    r = run_gate(repo, tmp_path)
    assert r.returncode == 0, r.stdout
    assert "! flaky: shell/timing.test.mjs > renders > 3,000 copies (fast) (failed at load" in r.stdout


@pytest.mark.skipif(not shutil.which("bun"), reason="needs bun")
def test_the_installer_suites_run_only_when_their_files_changed(tmp_path):
    repo = gate_repo(tmp_path, "def test_ok():\n    assert True\n")
    assert run_gate(repo, tmp_path).returncode == 0
    base = subprocess.run(["git", "-C", str(repo), "rev-parse", "HEAD"], capture_output=True, text=True).stdout.strip()
    (repo / "tests/install/test_installer.py").write_text("def test_installer():\n    assert 'x' == 'y'\n")
    commit_all(repo)
    r = run_gate(repo, tmp_path, "--since", base)
    assert r.returncode == 1
    assert "tests/install/test_installer.py::test_installer" in r.stdout


@pytest.mark.skipif(not shutil.which("bun"), reason="needs bun")
@pytest.mark.parametrize("faults,code,says", [
    ([], 0, "✓ start: the shell starts clean in a test desktop"),
    (["Agents started twice"], 1, "✗ start: Agents started twice"),
])
def test_a_service_that_starts_twice_stops_the_promotion(tmp_path, faults, code, says):
    repo = gate_repo(tmp_path, "def test_ok():\n    assert True\n")
    (repo / "bin").mkdir(exist_ok=True)
    (repo / "bin/kuwai-sandbox-session").write_text(
        "import json, sys\nprint(json.dumps({'doctor': {'qualified': True}, 'stop': {'ok': True},\n"
        f"    'start': {{'ok': True, 'id': 'ab12', 'shell': {{'loaded': True, 'faults': {faults!r}}}}}}}[sys.argv[1]]))\n")
    commit_all(repo)
    r = run_gate(repo, tmp_path)
    assert (r.returncode, says in r.stdout) == (code, True), r.stdout


def test_promote_runs_the_gate_on_the_commit_it_fast_forwards_to():
    text = (ROOT / "bin/kuwai-ctl").read_text()
    promote = text[text.index("    promote)"):]
    promote = promote[:promote.index(";;")]
    gate = promote.index('"$dev/bin/kuwai-gate" "$head"')
    assert promote.index('head=$(git -C "$dev" rev-parse HEAD)') < gate < promote.index('merge --ff-only --quiet "$head"')
    assert promote.count('head=$(') == 1
    assert '--force ]; then\n            echo "kuwai: --force: tests not run"' in promote


@pytest.mark.skipif(not shutil.which("bun"), reason="needs bun")
def test_a_flaky_test_does_not_start_the_others_over(tmp_path):
    body = ("import os\n\ndef test_timing():\n    mark = os.environ['KG_MARK']\n"
            "    if not os.path.exists(mark):\n        open(mark, 'w').close()\n        assert False\n\n\n"
            "def test_counted():\n    with open(os.environ['KG_MARK'] + '.runs', 'a') as f:\n        f.write('x')\n")
    repo = gate_repo(tmp_path, body)
    r = run_gate(repo, tmp_path)
    assert r.returncode == 0, r.stdout
    assert (tmp_path / "mark.runs").read_text() == "x"


def test_a_busy_machine_is_given_more_time(monkeypatch):
    from importlib.machinery import SourceFileLoader
    from importlib.util import module_from_spec, spec_from_loader
    loader = SourceFileLoader("kuwai_gate", str(GATE))
    gate = module_from_spec(spec_from_loader("kuwai_gate", loader))
    loader.exec_module(gate)
    monkeypatch.setattr(gate.os, "cpu_count", lambda: 16)
    for load, secs in ((0.0, 900), (16.0, 900), (32.0, 1800), (500.0, 3600)):
        monkeypatch.setattr(gate, "load", lambda load=load: load)
        assert gate.patience() == secs
