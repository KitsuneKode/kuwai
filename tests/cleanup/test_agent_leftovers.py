"""kuwai-cleanup leftovers: coding-agent downloads that come back on their own, never the Claude in use."""
import importlib.machinery
import importlib.util
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[2]


@pytest.fixture
def world(tmp_path, monkeypatch):
    loader = importlib.machinery.SourceFileLoader("kuwai_cleanup", str(ROOT / "bin/kuwai-cleanup"))
    spec = importlib.util.spec_from_loader("kuwai_cleanup", loader)
    m = importlib.util.module_from_spec(spec)
    loader.exec_module(m)
    home = tmp_path / "home"
    home.mkdir()
    monkeypatch.setattr(m, "HOME", home)
    monkeypatch.setattr(m, "CACHE", tmp_path / "cache")
    monkeypatch.setattr(m, "CLAUDE_VERSIONS", home / ".local/share/claude/versions")
    monkeypatch.setattr(m, "NPX_CACHE", home / ".npm/_npx")
    monkeypatch.setattr(m, "PLAYWRIGHT", home / ".cache/ms-playwright")
    return m, home


def put(path, size=4096):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(b"x" * size)
    return path


def use_claude(m, monkeypatch, home, target):
    link = home / ".local/bin/claude"
    link.parent.mkdir(parents=True, exist_ok=True)
    link.symlink_to(target)
    monkeypatch.setattr(m.shutil, "which", lambda name: str(link) if name == "claude" else None)


def test_older_claude_versions_are_listed_but_never_the_one_in_use(world, monkeypatch):
    m, home = world
    versions = m.CLAUDE_VERSIONS
    old = [put(versions / "2.1.335"), put(versions / "2.1.336")]
    current = put(versions / "2.1.337")
    use_claude(m, monkeypatch, home, current)
    rows = {r["id"]: r for r in m.agent_leftovers()}
    row = rows["claude-versions"]
    assert row["paths"] == [str(p) for p in old]
    assert str(current) not in row["paths"]
    assert row["safe"] and row["tag"] == "Comes back on its own"
    assert row["detail"].startswith("Comes back on its own")
    assert "2.1.337" in row["detail"]


def test_without_a_claude_in_versions_nothing_is_offered(world, monkeypatch):
    m, home = world
    put(m.CLAUDE_VERSIONS / "2.1.335")
    monkeypatch.setattr(m.shutil, "which", lambda name: None)
    assert not [r for r in m.agent_leftovers() if r["id"] == "claude-versions"]
    elsewhere = put(home / "opt/claude")
    use_claude(m, monkeypatch, home, elsewhere)
    assert not [r for r in m.agent_leftovers() if r["id"] == "claude-versions"]


def test_only_the_current_version_means_nothing_to_offer(world, monkeypatch):
    m, home = world
    current = put(m.CLAUDE_VERSIONS / "2.1.337")
    use_claude(m, monkeypatch, home, current)
    assert not [r for r in m.agent_leftovers() if r["id"] == "claude-versions"]


def test_npx_and_playwright_caches_come_back_on_their_own(world, monkeypatch):
    m, home = world
    monkeypatch.setattr(m.shutil, "which", lambda name: None)
    put(m.NPX_CACHE / "abc/package.json")
    put(m.PLAYWRIGHT / "chromium-1200/chrome")
    rows = {r["id"]: r for r in m.agent_leftovers()}
    assert rows["npx-cache"]["paths"] == [str(m.NPX_CACHE)]
    assert rows["playwright-browsers"]["paths"] == [str(m.PLAYWRIGHT)]
    for r in rows.values():
        assert r["safe"] and r["tag"] == "Comes back on its own" and r["bytes"] > 0


def test_empty_or_missing_caches_are_not_listed(world, monkeypatch):
    m, home = world
    monkeypatch.setattr(m.shutil, "which", lambda name: None)
    assert m.agent_leftovers() == []


def test_agent_leftovers_can_be_trashed_through_the_listed_paths(world, monkeypatch, capsys):
    m, home = world
    monkeypatch.setattr(m, "STATE", home / "state")
    monkeypatch.setattr(m, "JOURNAL", home / "state/cleanup-undo.json")
    monkeypatch.setattr(m.shutil, "which", lambda name: None)
    put(m.NPX_CACHE / "abc/package.json")
    gone = []
    monkeypatch.setattr(m, "gio_trash", lambda p: gone.append(p) or True)
    assert m.trash_paths([str(m.NPX_CACHE), str(home / ".ssh")]) == 0
    assert gone == [str(m.NPX_CACHE)]
