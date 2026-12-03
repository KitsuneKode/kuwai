"""Security invariants for Assistant / Ollama Quickshell IPC boundaries."""
import re
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]


def _ipc_block(path: Path, target: str) -> str:
    src = path.read_text()
    m = re.search(rf'IpcHandler\s*\{{[^{{}}]*target:\s*"{re.escape(target)}"(.*?)\n    \}}', src, re.S)
    assert m, f"IpcHandler target={target!r} not found in {path}"
    return m.group(1)


def test_ollama_ipc_exposes_no_prompt_injection_or_mode_mutation():
    body = _ipc_block(ROOT / "shell/services/OllamaService.qml", "ollama")
    funcs = set(re.findall(r"function\s+([A-Za-z0-9_]+)\s*\(", body))
    forbidden = {
        "send",
        "setMode",
        "attach",
        "setPendingImage",
        "setModel",
        "steer",
        "enqueue",
        "fork",
        "newChat",
        "switchSession",
        "deleteSession",
        "resolveRequest",
        "answer",
    }
    assert not (funcs & forbidden), f"ollama IPC must not expose mutating functions: {sorted(funcs & forbidden)}"
    assert {"model", "mode", "count", "isStreaming", "cancel", "decline"} <= funcs


def test_assistant_ipc_keeps_window_control_only():
    body = _ipc_block(ROOT / "shell/services/Assistant.qml", "assistant")
    funcs = set(re.findall(r"function\s+([A-Za-z0-9_]+)\s*\(", body))
    assert funcs == {"toggle", "open", "close", "state", "here"}
    assert "snapshotActiveWindow(false)" in body
