"""Install a coding agent: only from kuwai's own list, shown first, and only after a yes."""
import json
import os
import re
import subprocess
import sys
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "lib"))
from kuwai_agent_registry import AGENTS  # noqa: E402

TOOL = ROOT / "bin/kuwai-agent-install"


@pytest.fixture
def machine(tmp_path):
    home, tools = tmp_path / "home", tmp_path / "tools"
    (home / ".local/bin").mkdir(parents=True)
    tools.mkdir()
    for name in ("bash", "sh", "cat"):
        os.symlink(f"/usr/bin/{name}", tools / name)

    def fake(name, body):
        (tools / name).write_text(f"#!/bin/bash\necho {name} \"$@\" >> {tmp_path}/ran\n{body}\n")
        (tools / name).chmod(0o755)

    def run(*args, said=""):
        got = subprocess.run([sys.executable, str(TOOL), *args], input=said, capture_output=True, text=True, timeout=30,
                             env={"HOME": str(home), "PATH": str(tools)})
        log = tmp_path / "ran"
        ran = log.read_text().splitlines() if log.exists() else []
        log.unlink(missing_ok=True)
        return got.returncode, got.stdout, ran

    fake("curl", f"echo 'printf \"#!/bin/sh\" > {home}/.local/bin/claude; /usr/bin/chmod 755 {home}/.local/bin/claude'")
    return type("M", (), {"run": staticmethod(run), "fake": staticmethod(fake), "home": home, "tools": tools})


def test_every_known_agent_has_one_plain_official_source():
    for a in AGENTS:
        how = a["install"]
        if "script" in how:
            assert set(how) == {"script", "shell"} and how["shell"] in ("bash", "sh"), a["id"]
            assert re.fullmatch(r"https://[a-z0-9.-]+/[A-Za-z0-9._/-]+", how["script"]), a["id"]
        else:
            assert set(how) == {"npm"} and how["npm"] == a["release"].get("npm", "@charmland/crush"), a["id"]


def test_the_list_holds_what_is_missing_and_what_it_needs(machine):
    code, out, _ = machine.run("--json")
    rows = {r["id"]: r for r in json.loads(out)["agents"]}
    assert code == 0 and len(rows) == len(AGENTS)
    assert rows["claude"] == {"id": "claude", "name": "Claude Code", "command": "curl -fsSL https://claude.ai/install.sh | bash", "needs": ""}
    assert rows["gemini"]["needs"] == "Node.js"
    machine.fake("claude", "")
    assert "claude" not in machine.run("--json")[1]


def test_nothing_runs_without_a_yes(machine):
    for said in ("", "n\n", "\n", "sure\n"):
        code, out, ran = machine.run("claude", said=said)
        assert code == 1 and ran == [] and "Nothing was changed" in out
        assert "curl -fsSL https://claude.ai/install.sh | bash" in out


def test_a_yes_runs_that_command_once_and_says_it_is_there(machine):
    code, out, ran = machine.run("claude-code", said="y\n")
    assert code == 0 and ran == ["curl -fsSL https://claude.ai/install.sh"]
    assert "Claude Code is installed. Start it with: claude" in out
    code, out, ran = machine.run("claude", "--yes")
    assert code == 0 and ran == [] and "already here" in out


def test_a_download_that_fails_is_a_failure(machine):
    machine.fake("curl", "exit 22")
    code, out, _ = machine.run("claude", "--yes")
    assert code == 1 and "wasn't installed" in out


def test_npm_goes_to_the_home_folder_when_its_own_is_not_writable(machine):
    machine.fake("npm", '[ "$1" = config ] && echo /usr')
    code, out, ran = machine.run("gemini", "--yes")
    assert ran[-1] == f"npm install -g --prefix {machine.home}/.local @google/gemini-cli"
    assert "npm install -g --prefix ~/.local @google/gemini-cli" in out
    machine.fake("npm", f'[ "$1" = config ] && echo {machine.home}')
    assert machine.run("gemini", "--yes")[2][-1] == "npm install -g @google/gemini-cli"


@pytest.mark.parametrize("args", [("nobody",), ("--root",), ("claude", "codex"), ("https://evil.example/x",)])
def test_anything_that_is_not_in_the_list_is_refused(machine, args):
    code, _, ran = machine.run(*args, said="y\n")
    assert code == 2 and ran == []
