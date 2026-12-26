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
    m.CLAUDE_VERSIONS = home / ".local/share/claude/versions"
    monkeypatch.setattr(m, "running_agents", lambda: set())
    monkeypatch.setattr(m, "NPX_CACHE", home / ".npm/_npx")
    monkeypatch.setattr(m, "PLAYWRIGHT", home / ".cache/ms-playwright")
    monkeypatch.setattr(m, "MIN_SHOWN", 1)
    monkeypatch.setattr(m, "busy_paths", lambda paths: set())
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
    assert row["paths"] == [str(old[0])]
    assert str(current) not in row["paths"]
    assert row["safe"] and "rollback" in row["detail"]
    assert "2.1.336" in row["detail"]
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
        assert r["safe"] and r["detail"] and r["bytes"] > 0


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
    monkeypatch.setattr(m, "trash_entries", lambda: {f"trash:///{i}": p for i, p in enumerate(gone)})
    monkeypatch.setattr(m, "gio", lambda op, p: gone.append(p) or True)
    assert m.trash_paths([str(m.NPX_CACHE), str(home / ".ssh")]) == 1
    assert gone == [str(m.NPX_CACHE)]


def test_busy_browsers_and_replaced_paths_are_never_moved(world, monkeypatch):
    m, home = world
    monkeypatch.setattr(m, "STATE", home / "state")
    put(m.PLAYWRIGHT / "browser")
    monkeypatch.setattr(m, "busy_paths", lambda paths: {str(m.PLAYWRIGHT)})
    monkeypatch.setattr(m, "gio", lambda *args: pytest.fail("unexpected move"))
    assert not m.agent_leftovers()[0]["safe"]
    assert m.trash_paths([str(m.PLAYWRIGHT)]) == 1
    monkeypatch.setattr(m, "busy_paths", lambda paths: set())
    assert m.trash_paths([str(m.PLAYWRIGHT)], {str(m.PLAYWRIGHT): "stale"}) == 1


def test_detects_busy_downloads_without_matching_neighbor_directories(world, tmp_path):
    from kuwai_in_use import busy_paths
    proc = tmp_path / "proc"
    pid = proc / "99999991"
    (pid / "fd").mkdir(parents=True)
    (pid / "exe").symlink_to("/demo/playwright/browser")
    (pid / "cwd").symlink_to("/demo/work/project")
    (pid / "cmdline").write_bytes(b"node\x00/demo/npx/xyz/index.js\x00")
    (pid / "maps").write_text("0100-0200 r--p 0 0 0 /demo/shared/code.so\n")
    (pid / "fd/1").symlink_to("/demo/bun/lock")
    expected = {"/demo/playwright", "/demo/work", "/demo/npx", "/demo/shared", "/demo/bun"}
    assert busy_paths([*expected, "/demo/play", "/demo/npx2"], proc) == expected


def test_pin_survives_rescan_and_keeps_the_helper_from_trashing(world, monkeypatch):
    m, home = world
    monkeypatch.setattr(m, "STATE", home / "state")
    put(m.NPX_CACHE / "download")
    monkeypatch.setattr(m, "gio", lambda *args: pytest.fail("pinned download moved"))
    assert m.main(["keep", "npx-cache"]) == 0
    assert m.trash_paths([str(m.NPX_CACHE)]) == 1
    assert m.main(["unkeep", "npx-cache"]) == 0
    assert "npx-cache" not in m.kept()


def test_linked_leftover_active_downloads_models_vms_and_alt_runtimes_are_protected(world, monkeypatch):
    m, home = world
    monkeypatch.setattr(m, "STATE", home / "state")
    monkeypatch.setattr(m, "gio", lambda *args: pytest.fail("protected leftover moved"))

    depot_npm = home / "Depot/.npm/_npx"
    put(depot_npm / "pkg/index.js")
    (home / ".npm").symlink_to(home / "Depot/.npm")
    rows = {r["id"]: r for r in m.agent_leftovers()}
    assert rows["npx-cache"]["safe"] is False
    assert m.trash_paths([str(m.NPX_CACHE)]) == 1

    put(m.PLAYWRIGHT / "chromium/chrome")
    (m.PLAYWRIGHT / "chromium/chrome.crdownload").write_bytes(b"partial")
    rows = {r["id"]: r for r in m.agent_leftovers()}
    assert rows["playwright-browsers"]["safe"] is False
    assert m.trash_paths([str(m.PLAYWRIGHT)]) == 1
    (m.PLAYWRIGHT / "chromium/chrome.crdownload").unlink()

    (m.PLAYWRIGHT / "disk.qcow2").write_bytes(b"vm")
    assert {r["id"]: r for r in m.agent_leftovers()}["playwright-browsers"]["safe"] is False
    (m.PLAYWRIGHT / "disk.qcow2").unlink()

    (m.PLAYWRIGHT / "model.gguf").write_bytes(b"weights")
    assert {r["id"]: r for r in m.agent_leftovers()}["playwright-browsers"]["safe"] is False
    (m.PLAYWRIGHT / "model.gguf").unlink()

    for v in ("2.1.334", "2.1.335", "2.1.336", "2.1.337"):
        put(m.CLAUDE_VERSIONS / v)
    (home / ".local/bin").mkdir(parents=True, exist_ok=True)
    main_link = home / ".local/bin/claude"
    main_link.symlink_to(m.CLAUDE_VERSIONS / "2.1.337")
    (home / ".local/bin/claude-work").symlink_to(m.CLAUDE_VERSIONS / "2.1.334")
    monkeypatch.setattr(m.shutil, "which", lambda name: str(main_link) if name == "claude" else None)
    cv = {r["id"]: r for r in m.agent_leftovers()}["claude-versions"]
    assert cv["paths"] == [str(m.CLAUDE_VERSIONS / "2.1.335")]


def test_busy_paths_catches_deleted_suffix_and_symlink_cmdline(world, tmp_path):
    from kuwai_in_use import busy_paths
    real = tmp_path / "depot/npx"
    real.mkdir(parents=True)
    link = tmp_path / "home_npx"
    link.symlink_to(real)
    proc = tmp_path / "proc"
    pid = proc / "99999992"
    (pid / "fd").mkdir(parents=True)
    (pid / "exe").symlink_to(str(tmp_path / "claude/2.1.335 (deleted)"))
    (pid / "cwd").symlink_to(str(tmp_path))
    (pid / "cmdline").write_bytes(b"node\x00" + str(link / "run.js").encode() + b"\x00")
    (pid / "maps").write_text("")
    found = busy_paths([str(tmp_path / "claude/2.1.335"), str(link)], proc)
    assert found == {str(tmp_path / "claude/2.1.335"), str(link)}
