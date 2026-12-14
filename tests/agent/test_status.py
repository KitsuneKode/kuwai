import io
import json
import runpy
import urllib.request

from conftest import HELPER


def status(monkeypatch, capsys, models, reports, running=()):
    def respond(req, timeout):
        if req.selector == "/api/tags":
            result = {"models": models}
        elif req.selector == "/api/ps":
            result = {"models": running}
        else:
            result = reports[json.loads(req.data)["model"]]
            if result is None:
                raise TimeoutError
        return io.BytesIO(json.dumps(result).encode())

    monkeypatch.setenv("OLLAMA_HOST", "http://localhost:11434")
    monkeypatch.setattr(urllib.request, "urlopen", respond)
    runpy.run_path(str(HELPER))["cmd_status"]()
    return json.loads(capsys.readouterr().out)


def test_status_includes_capabilities_and_size(monkeypatch, capsys):
    caps = {"hermes3:8b": ["completion", "tools"], "minicpm-v:latest": ["completion", "vision"]}
    data = status(monkeypatch, capsys,
                  [{"name": name, "size": 4_700_000_000, "details": {"parameter_size": "8.0B"}} for name in caps],
                  {name: {"capabilities": values} for name, values in caps.items()})
    assert data["status"] == "ready"
    assert data["models"] == ["hermes3:8b", "minicpm-v:latest"]
    info = data["info"]
    assert info["hermes3:8b"] == {"capabilities": ["completion", "tools"], "sizeGb": 4.7, "params": "8.0B"}
    assert info["minicpm-v:latest"]["capabilities"] == ["completion", "vision"]


def test_local_context_and_unknown_metadata(monkeypatch, capsys):
    reports = {"local": {"model_info": {"general.architecture": "text", "vision.context_length": 512,
                                        "text.context_length": 32768}},
               "unknown": None, "alias": {"remote_host": "example.org"}, "embed": {"capabilities": ["embedding"]},
               "remote:cloud": {}}
    data = status(monkeypatch, capsys, [{"name": name} for name in reports], reports,
                  [{"name": "local", "context_length": 4096}, {"name": "alias"}])
    assert data["models"] == ["local", "unknown"]
    assert data["info"]["local"]["contextLength"] == 32768
    assert data["info"]["unknown"]["capabilities"] == []
    assert [r["contextLength"] for r in data["running"]] == [4096]


def test_status_reports_xdg_sandbox_dir_without_depot(monkeypatch, capsys, tmp_path):
    monkeypatch.setenv("HOME", str(tmp_path))
    monkeypatch.setenv("XDG_DATA_HOME", str(tmp_path / "xdg"))
    monkeypatch.delenv("KUWAI_SANDBOX_DIR", raising=False)
    data = status(monkeypatch, capsys, [], {})
    assert data["sandboxDir"] == str(tmp_path / "xdg" / "kuwai-data" / "sandbox")
