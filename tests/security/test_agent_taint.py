import importlib.util
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
if str(ROOT / "bin") not in sys.path:
    sys.path.insert(0, str(ROOT / "bin"))
SPEC = importlib.util.spec_from_file_location("kuwai_agent", ROOT / "bin" / "kuwai_agent.py")
MOD = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(MOD)


def test_private_taint_persists_across_turns_and_kept_context(tmp_path, monkeypatch):
    monkeypatch.setenv("XDG_STATE_HOME", str(tmp_path))
    MOD.TAINTED_CHATS.clear()
    chat = "chat-taint-test-1"
    assert not MOD._has_private_context({"chat": chat, "messages": [{"role": "user", "content": "hi"}]})
    assert MOD._has_private_context({"chat": chat, "messages": [{"role": "user", "content": "hi", "context": {"clipboard": "secret"}}]})
    assert MOD._has_private_context({"chat": chat, "messages": [{"role": "user", "content": "hi", "context": {"files": [{"path": "/tmp/a"}]}}]})
    assert MOD._has_private_context({"chat": chat, "messages": [{"role": "user", "content": "hi", "image": "/tmp/x.png"}]})
    MOD._mark_tainted(chat)
    MOD.TAINTED_CHATS.clear()
    assert MOD._has_private_context({"chat": chat, "messages": [{"role": "user", "content": "summarise https://example.com"}]})
