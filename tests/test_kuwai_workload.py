import importlib.util
from pathlib import Path


def module():
    path = Path(__file__).resolve().parents[1] / "lib/kuwai_workload.py"
    spec = importlib.util.spec_from_file_location("workload", path)
    m = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(m)
    return m


def test_automatic_scope_only_for_provider_children():
    m = module()
    assert m.agent_group("0::/user.slice/app.slice/app-t3code-agents.slice/t3code-codex-abcd.scope\n")
    assert m.agent_group("0::/app.slice/t3code-acp-abcd.scope")
    assert not m.agent_group("0::/app.slice/app-kuwai-work.slice/run-abcd.scope")
    assert not m.agent_group("0::/app.slice/terminal.scope")


def test_budget_preserves_argv_without_interpretation(monkeypatch):
    m = module()
    cmd = ["builder", "file name", "$(false)", "--user"]
    args = m.scope_args("systemd-run", cmd)
    assert args[args.index("--") + 1:] == cmd
    assert "--scope" in args and "--user" in args
    assert "--property=MemoryHigh=10%" in args and "--property=MemoryMax=20%" in args
    monkeypatch.setenv("DBUS_SESSION_BUS_ADDRESS", "unix:path=/nonexistent")
    assert m.launch(cmd) == 1
