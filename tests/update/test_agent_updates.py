import json
from pathlib import Path
import sys
from types import SimpleNamespace

import pytest

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "lib"))
import kuwai_agent_updates as updates

BY = {a["id"]: a for a in updates.AGENTS}


def test_registry_sources_and_fixed_requests(monkeypatch):
    urls = []
    def fetch(args, timeout):
        urls.append(args[-1])
        return '{"version":"1.2.3"}'
    monkeypatch.setattr(updates, "read", fetch)
    for agent in BY.values():
        updates.newest(agent["release"])
    assert len(urls) == len(BY)
    assert all(s.startswith("https://") and "?" not in s for s in urls)


def test_daily_failure_is_cached(tmp_path, monkeypatch):
    asked = []
    apps = [(BY["pi"], None, [])]
    path = tmp_path / "cache"
    monkeypatch.setattr(updates, "newest", lambda spec: asked.append(spec) or "")
    for t in (0, 1, 86399, 86400):
        assert updates.daily(path, apps, t) == {"pi": ""}
    assert len(asked) == 2


@pytest.mark.parametrize("busy,code,after,note", [(None, 0, "1.2.0", "Close"), ({"cursor"}, 0, "1.2.0", "Close"),
                                                  (set(), 0, "1.0.0", "The new"), (set(), 1, "1.0.0", "The updater"),
                                                  (set(), 0, "1.2.0", "Updated")])
def test_shared_binary_and_explicit_apply(tmp_path, monkeypatch, busy, code, after, note):
    exe = tmp_path / "grok"
    exe.touch()
    alias = tmp_path / "cursor-agent"
    alias.symlink_to(exe)
    monkeypatch.setattr(updates, "command_path", lambda names, home: {"grok": exe, "cursor-agent": alias}.get(names[0]))
    monkeypatch.setattr(updates, "running_agents", lambda: busy)
    monkeypatch.setattr(updates, "newest", lambda spec: "1.2.0")
    calls = []
    monkeypatch.setattr(updates.subprocess, "run", lambda args, **kw: calls.append(args) or SimpleNamespace(returncode=code))
    monkeypatch.setattr(updates, "installation", lambda *args: (after if calls else "1.0.0", "test", ["fixed"]))
    row, = updates.scan(tmp_path, tmp_path)
    assert row["ids"] == ["grok", "cursor"] and not calls
    row, = updates.scan(tmp_path, tmp_path, "grok")
    assert row["note"].startswith(note)
    assert calls == ([["fixed"]] if busy == set() else [])


def test_manager_wins_over_self_update(tmp_path, monkeypatch):
    root = tmp_path / ".bun/install/global/node_modules/@anthropic-ai/claude-code"
    root.mkdir(parents=True)
    (root / "package.json").write_text(json.dumps({"name": "@anthropic-ai/claude-code", "version": "1.0.0"}))
    monkeypatch.setattr(updates, "read", lambda args: "")
    assert updates.installation(BY["claude"], root / "claude", tmp_path, "2.0.0") == (
        "1.0.0", "bun", ["bun", "add", "-g", "@anthropic-ai/claude-code@2.0.0"])
