"""The skills of the agents on a machine: names and descriptions, from a throwaway home."""
import json
import os
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]


def skill(at, folder, body="", /, **meta):
    d = at / folder
    d.mkdir(parents=True)
    head = "\n".join(f"{k.replace('_', '-')}: {v}" for k, v in meta.items())
    (d / "SKILL.md").write_text(f"---\n{head}\n---\n{body}" if meta else body, encoding="utf-8")
    return d


def run(home, *agents):
    bins = home / ".local/bin"
    bins.mkdir(parents=True, exist_ok=True)
    for name in agents:
        (bins / name).write_text("#!/bin/sh\nexit 9\n")
        (bins / name).chmod(0o755)
    got = subprocess.run([sys.executable, str(ROOT / "bin/kuwai-skills")], env={"HOME": str(home), "PATH": str(home / "none")},
                         capture_output=True, text=True, timeout=30, check=True)
    return {s["name"]: s for s in json.loads(got.stdout)["skills"]}


def test_the_same_skill_in_two_agents_is_one_row_with_both(tmp_path):
    store = skill(tmp_path / ".agents/skills", "pdf", name="pdf", description="Fill PDF forms")
    (tmp_path / ".claude/skills").mkdir(parents=True)
    os.symlink(store, tmp_path / ".claude/skills/pdf")
    skill(tmp_path / ".claude_work/skills", "pdf", name="pdf", description="Another text")
    skill(tmp_path / ".codex/skills", "pdf", name="pdf", description="Fill PDF forms")
    got = run(tmp_path, "claude", "codex")
    assert set(got) == {"pdf"} and got["pdf"]["shared"] is True
    assert sorted(got["pdf"]["agents"]) == ["claude", "codex"]


def test_an_agent_that_is_not_here_brings_nothing(tmp_path):
    skill(tmp_path / ".codex/skills", "old", description="left behind")
    assert run(tmp_path, "claude") == {}


def test_folded_text_quotes_no_name_and_no_header(tmp_path):
    at = tmp_path / ".claude/skills"
    d = skill(at, "folded")
    (d / "SKILL.md").write_text("---\nname: folded\ndescription: >-\n  One line\n  and another\n---\n")
    skill(at, "quoted", description='"Says: hello"')
    skill(at, "bare", "no header at all")
    got = run(tmp_path, "claude")
    assert got["folded"]["about"] == "One line and another"
    assert got["quoted"]["about"] == "Says: hello"
    assert got["bare"]["about"] == ""


def test_names_that_cannot_be_typed_and_skills_that_cannot_be_called_stay_out(tmp_path):
    at = tmp_path / ".claude/skills"
    skill(at, "hidden", name="hidden", user_invocable="false")
    skill(at, "odd", name="rm -rf; x")
    skill(at, "fine", name="fine", description="x" * 900)
    got = run(tmp_path, "claude")
    assert list(got) == ["fine"] and len(got["fine"]["about"]) == 240


def test_a_plugins_skills_carry_the_plugins_name(tmp_path):
    plug = tmp_path / "plug"
    skill(plug / "skills", "deploy", description="Ship it")
    (tmp_path / ".claude/plugins").mkdir(parents=True)
    listed = tmp_path / ".claude/plugins/installed_plugins.json"
    listed.write_text(json.dumps({"plugins": {"vercel@market": [{"installPath": str(plug)}], "odd@x": None, "rel@x": [{"installPath": "../x"}]}}))
    assert list(run(tmp_path, "claude")) == ["vercel:deploy"]
    listed.write_text("[]")
    assert run(tmp_path, "claude") == {}
