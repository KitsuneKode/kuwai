"""Every agent's old versions and caches: found per its own layout, never the one in use, never a referenced one."""
import importlib.machinery
import importlib.util
import json
import sys
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "lib"))
import kuwai_agent_registry as registry
import kuwai_agent_storage as storage

BY = {a["id"]: a for a in registry.AGENTS}
WITH_VERSIONS = [a["id"] for a in registry.AGENTS if "versions" in a]


def put(path, size=4096):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(b"x" * size)
    return path


def link(path, target):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.unlink(missing_ok=True)
    path.symlink_to(target)
    return path


NAMES = {
    "claude": ["2.1.8", "2.1.9", "2.1.10", "2.1.11"],
    "codex": ["0.98.0-x86_64-unknown-linux-musl", "0.99.0-x86_64-unknown-linux-musl", "0.100.0-x86_64-unknown-linux-musl", "0.101.0-x86_64-unknown-linux-musl"],
    "grok": ["grok-1.0.92-linux-x86_64", "agent-host-2.0.9-linux-x86_64", "agent-host-2.0.21-linux-x86_64", "agent-host-2.0.25-linux-x86_64"],
    "cursor": ["2026.09.08-8f6b2f8", "2026.10.01-aaaaaaa", "2026.11.02-bbbbbbb", "2026.12.03-ccccccc"],
    "devin": ["3000.9.1", "3000.17.20", "3000.17.27", "3000.18.2"],
    "antigravity": ["agy.1797000000000000001.old", "agy.1797000000000000002.old", "agy.1797000000000000003.old", "agy"],
    "muse": ["muse-bin-1.4.6-R6000.1", "muse-bin-1.4.7-R6101.1", "muse-bin-1.4.7-R6101.2", "muse-bin-1.4.10-R6200.1"],
}


def install(home, agent, monkeypatch, names=None):
    layout = BY[agent]["versions"]
    root = home / layout["root"]
    paths = []
    for name in names or NAMES[agent]:
        p = root / name
        put(p / "bin/run" if layout["kind"] == "dir" else p)
        paths.append(p)
    current, how = paths[-1], layout["current"]
    if "link" in how:
        link(home / how["link"], current)
    elif "pointer" in how:
        (home / how["pointer"]).write_text(current.name.removeprefix("muse-bin-") + "\n")
    elif how.get("beside"):
        monkeypatch.setattr(storage.shutil, "which", lambda name: str(current) if name == how["command"] else None)
    else:
        at = link(home / ".local/bin" / how["command"], current / "bin/run" if layout["kind"] == "dir" else current)
        monkeypatch.setattr(storage.shutil, "which", lambda name: str(at) if name == how["command"] else None)
    return paths


@pytest.fixture
def home(tmp_path, monkeypatch):
    monkeypatch.setattr(storage.shutil, "which", lambda name: None)
    (tmp_path / "home").mkdir()
    return tmp_path / "home"


def test_every_layout_has_a_case_here():
    assert sorted(NAMES) == sorted(WITH_VERSIONS)


@pytest.mark.parametrize("agent", WITH_VERSIONS)
def test_only_versions_older_than_the_rollback_one_are_offered(home, monkeypatch, agent):
    first, second, rollback, current = install(home, agent, monkeypatch)
    old, note = storage.old_versions(BY[agent], home)
    assert old == [first, second]
    assert rollback not in old and current not in old
    assert note.startswith("Keep ") and note.endswith(" for rollback")


@pytest.mark.parametrize("agent", WITH_VERSIONS)
def test_one_older_version_is_the_fallback_and_stays(home, monkeypatch, agent):
    install(home, agent, monkeypatch, NAMES[agent][-2:])
    assert storage.old_versions(BY[agent], home) is None


@pytest.mark.parametrize("agent", WITH_VERSIONS)
def test_nothing_is_offered_when_the_one_in_use_is_unknown(home, monkeypatch, agent):
    install(home, agent, monkeypatch)
    how = BY[agent]["versions"]["current"]
    monkeypatch.setattr(storage.shutil, "which", lambda name: None)
    for key in ("link", "pointer"):
        if key in how:
            (home / how[key]).unlink()
    assert storage.old_versions(BY[agent], home) is None


@pytest.mark.parametrize("agent", WITH_VERSIONS)
def test_a_version_a_launcher_or_t3_code_names_is_kept(home, monkeypatch, agent):
    first, second, _, _ = install(home, agent, monkeypatch)
    inner = first / "bin/run" if first.is_dir() else first
    link(home / ".local/bin/pinned-agent", inner)
    assert storage.old_versions(BY[agent], home)[0] == [second]
    (home / ".local/bin/pinned-agent").unlink()
    settings = home / ".t3/userdata/settings.json"
    settings.parent.mkdir(parents=True)
    settings.write_text(json.dumps({"providers": {"x": {"binaryPath": str(second)}}}))
    assert storage.old_versions(BY[agent], home)[0] == [first]


def test_a_downgrade_never_offers_the_newer_versions(home, monkeypatch):
    paths = install(home, "claude", monkeypatch)
    at = link(home / ".local/bin/claude", paths[1])
    monkeypatch.setattr(storage.shutil, "which", lambda name: str(at))
    assert storage.old_versions(BY["claude"], home) is None


def test_grok_keeps_the_version_it_would_switch_back_to(home, monkeypatch):
    install(home, "grok", monkeypatch)
    (home / ".grok/channel-switch.json").write_text(json.dumps({"previous_target": "../downloads/grok-1.0.92-linux-x86_64"}))
    assert [p.name for p in storage.old_versions(BY["grok"], home)[0]] == ["agent-host-2.0.9-linux-x86_64"]


def test_an_unreadable_reference_keeps_everything(home, monkeypatch):
    install(home, "grok", monkeypatch)
    (home / ".grok/channel-switch.json").mkdir()
    assert storage.old_versions(BY["grok"], home) is None


def test_two_builds_of_one_day_are_not_guessed_between(home, monkeypatch):
    install(home, "cursor", monkeypatch, ["2026.09.08-8f6b2f8", "2026.09.08-9999999", "2026.12.03-ccccccc"])
    assert storage.old_versions(BY["cursor"], home) is None


def test_caches_never_name_sessions_sign_in_or_databases():
    for a in registry.AGENTS:
        for c in a.get("caches", []):
            assert not c.startswith("/") and ".." not in c.split("/")
            assert not any(word in c.lower() for word in ("session", "auth", "credential", "transcript", "projects", "history", ".db", "sqlite", "conversations"))
            assert c.count("/") >= 1


def proc(tmp_path, **processes):
    root = tmp_path / "proc"
    for n, (comm, argv) in enumerate(processes.values()):
        d = root / str(90000000 + n)
        d.mkdir(parents=True)
        (d / "comm").write_text(comm + "\n")
        (d / "cmdline").write_bytes(b"\0".join(a.encode() for a in argv) + b"\0")
    root.mkdir(exist_ok=True)
    return root


def test_running_agents_are_read_from_the_process_list(tmp_path):
    root = proc(tmp_path, a=("agent-host", ["/home/demo/.grok/bin/agent-host"]), b=("node", ["node", "/home/demo/.bun/bin/codex"]), c=("zsh", ["zsh"]))
    assert storage.running_agents(root) == {"grok", "codex"}
    assert storage.running_agents(tmp_path / "absent") is None


@pytest.fixture
def cleanup(home, tmp_path, monkeypatch):
    loader = importlib.machinery.SourceFileLoader("kuwai_cleanup_agents", str(ROOT / "bin/kuwai-cleanup"))
    m = importlib.util.module_from_spec(importlib.util.spec_from_loader("kuwai_cleanup_agents", loader))
    loader.exec_module(m)
    monkeypatch.setattr(m, "HOME", home)
    monkeypatch.setattr(m, "CACHE", tmp_path / "cache")
    monkeypatch.setattr(m, "STATE", tmp_path / "state")
    monkeypatch.setattr(m, "JOURNAL", tmp_path / "state/undo.json")
    monkeypatch.setattr(m, "NPX_CACHE", home / ".npm/_npx")
    monkeypatch.setattr(m, "PLAYWRIGHT", home / ".cache/ms-playwright")
    monkeypatch.setattr(m, "MIN_SHOWN", 1)
    monkeypatch.setattr(m, "busy_paths", lambda paths: set())
    monkeypatch.setattr(m, "running_agents", lambda: set())
    monkeypatch.setenv("KUWAI_REFS_DIR", str(tmp_path / "none"))
    return m


@pytest.mark.parametrize("agent", WITH_VERSIONS)
def test_each_agents_row_is_safe_and_moves_only_its_old_versions(cleanup, home, monkeypatch, agent, capsys):
    paths = install(home, agent, monkeypatch)
    row = {r["id"]: r for r in cleanup.agent_leftovers()}[agent + "-versions"]
    assert row["safe"] and row["label"] == BY[agent]["versions"]["label"]
    assert row["paths"] == [str(p) for p in paths[:2]]
    gone = []
    monkeypatch.setattr(cleanup, "trash_entries", lambda: {f"trash:///{i}": p for i, p in enumerate(gone)})
    monkeypatch.setattr(cleanup, "gio", lambda op, p: gone.append(p) or True)
    assert cleanup.trash_paths([str(p) for p in paths]) == 1
    assert gone == row["paths"]
    monkeypatch.setattr(cleanup, "busy_paths", lambda ps: {str(paths[0])})
    assert not {r["id"]: r for r in cleanup.agent_leftovers()}[agent + "-versions"]["safe"]


def test_caches_wait_for_the_agent_to_close(cleanup, home, monkeypatch):
    put(home / ".cache/claude-cli-nodejs/project/mcp.jsonl")
    put(home / ".claude/projects/p/session.jsonl")
    row = {r["id"]: r for r in cleanup.agent_leftovers()}["claude-caches"]
    assert row["safe"] and row["label"] == "Claude Code caches and logs"
    assert row["paths"] == [str(home / ".cache/claude-cli-nodejs")]
    for active in ({"claude"}, None):
        monkeypatch.setattr(cleanup, "running_agents", lambda: active)
        row = {r["id"]: r for r in cleanup.agent_leftovers()}["claude-caches"]
        assert not row["safe"] and row["detail"].startswith("In use")
    monkeypatch.setattr(cleanup, "gio", lambda *args: pytest.fail("moved a running agent's cache"))
    assert cleanup.trash_paths(row["paths"]) == 1


def test_caches_in_a_linked_folder_are_named_apart_and_protected(cleanup, home):
    put(home / ".cache/opencode/models.json")
    put(home / "Depot/opencode/log/today.log")
    link(home / ".local/share/opencode", home / "Depot/opencode")
    rows = {r["id"]: r for r in cleanup.agent_leftovers()}
    assert rows["opencode-caches"]["safe"] and rows["opencode-caches"]["paths"] == [str(home / ".cache/opencode")]
    assert not rows["opencode-caches-linked"]["safe"]
    assert "Linked" in rows["opencode-caches-linked"]["detail"]


def test_only_codex_backups_go_from_its_working_folder(cleanup, home):
    put(home / ".codex/.tmp/marketplaces/marketplace-backup-abc/x")
    put(home / ".codex/.tmp/marketplaces/live/x")
    put(home / ".codex/.tmp/plugins/x")
    row = {r["id"]: r for r in cleanup.agent_leftovers()}["codex-caches"]
    assert row["paths"] == [str(home / ".codex/.tmp/marketplaces/marketplace-backup-abc")]


def test_an_agent_with_nothing_to_offer_has_no_row(cleanup, home):
    put(home / ".local/bin/fx")
    put(home / ".local/bin/kiro-cli")
    assert cleanup.agent_leftovers() == []
