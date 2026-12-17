import json
import shutil
import subprocess
import sys
from pathlib import Path

import pytest


ROOT = Path(__file__).resolve().parents[1]


def report(tools, root=ROOT, code=0):
    env = {"HOME": str(tools), "PATH": str(tools), "API_TOKEN": "private_value"}
    result = subprocess.run([sys.executable, root / "bin/kuwai-suite", "status", "--json"],
                            capture_output=True, env=env, text=True, timeout=10)
    assert result.returncode == code, result.stderr
    assert "private_value" not in result.stdout + result.stderr
    return json.loads(result.stdout)


def test_discovers_the_five_tools_and_contracts(tmp_path):
    for name in ("kuwai", "reaper-overlay", "kirx-mcp", "kittymux", "shuush", "kura"):
        path = tmp_path / name
        path.write_text("""#!/bin/sh
echo "$API_TOKEN" >&2
case "$1" in
    --version) echo "v1.2.3 $API_TOKEN" ;;
    --help) echo "--ocr-select" ;;
    *) exit 1 ;;
esac
""")
        path.chmod(0o755)
    data = report(tmp_path)
    tools = data["tools"]
    assert set(tools) == {"kuwai", "reaper", "kirx", "shuush", "shiori", "kura"}
    for name, tool in tools.items():
        assert tool["available"] and tool["installed"] and tool["runnable"] and tool["compatible"]
        assert Path(tool["path"]).parent == tmp_path
        assert tool["version"] == "1.2.3"
    assert tools["shiori"] == tools["kura"]
    assert set(tools["kirx"]["binaries"]) == {"kirx-mcp", "kittymux"}
    assert tools["reaper"]["capabilities"]["ocr_select"]
    contracts = data["contracts"]
    assert contracts["ok"]
    assert set(contracts["files"]) == {p.name for p in (ROOT / "contracts").glob("*.v1*.json")}


def test_mcp_is_never_invoked_and_broken_tools_are_distinct(tmp_path):
    for name, body in (("kirx-mcp", 'echo bad > "$HOME/invoked"'), ("shuush", "exit 1"),
                       ("shiori", 'echo "go-shiori 1.1.0"')):
        path = tmp_path / name
        path.write_text("#!/bin/sh\n" + body)
        path.chmod(0o755)
    tools = report(tmp_path)["tools"]
    assert not (tmp_path / "invoked").exists()
    for name in ("kirx", "shuush"):
        assert tools[name]["installed"] and not tools[name]["runnable"] and not tools[name]["compatible"]
    finder = tools["shiori"]
    assert finder["runnable"] and not finder["compatible"]
    assert not finder["installed"] and not finder["available"] and not finder["path"]
    for name, banner in (("kirx", "kirx 2.0"), ("shiori", "shiori-finder v1.2.3")):
        path = tmp_path / name
        path.write_text(f'#!/bin/sh\n[ "$1" = --version ] && echo "{banner}"')
        path.chmod(0o755)
    tools = report(tmp_path)["tools"]
    assert not (tmp_path / "invoked").exists()
    assert tools["kirx"]["version"] == "2.0"
    assert tools["shiori"]["compatible"] and tools["shiori"]["version"] == "1.2.3"
    assert tools["shiori"]["binaries"] == {"shiori": str(tmp_path / "shiori")}


def test_missing_companions_and_empty_path(tmp_path):
    (tmp_path / "voxtype").symlink_to(sys.executable)
    tools = report(tmp_path)["tools"]
    assert tools["kuwai"]["version"] == (ROOT / "VERSION").read_text().strip()
    assert tools.pop("kuwai")["path"] == str(ROOT / "bin/kuwai")
    for tool in tools.values():
        assert not tool["installed"] and not tool["available"] and tool["path"] is None
    assert not tools["reaper"]["capabilities"]["ocr_select"]


def test_invalid_and_missing_contracts_fail_without_dumping_contents(tmp_path):
    (tmp_path / "bin").mkdir()
    shutil.copy(ROOT / "bin/kuwai-suite", tmp_path / "bin")
    (tmp_path / "lib").mkdir()
    shutil.copy(ROOT / "lib/kuwai_suite.py", tmp_path / "lib")
    directory = tmp_path / "contracts"
    directory.mkdir()
    assert not report(tmp_path, tmp_path, 1)["contracts"]["ok"]
    files = report(tmp_path, tmp_path, 1)["contracts"]["files"]
    assert len(files) == 7 and not any(files.values())


@pytest.mark.parametrize("damage", ["missing", "metaschema", "fixture", "unresolvable", "malformed"])
def test_every_required_contract_is_validated_offline(tmp_path, damage):
    for name in ("bin/kuwai-suite", "lib/kuwai_suite.py"):
        (tmp_path / name).parent.mkdir()
        shutil.copy(ROOT / name, tmp_path / name)
    folder = tmp_path / "contracts"
    shutil.copytree(ROOT / "contracts", folder)
    path = folder / "session.v1.schema.json"
    if damage == "missing":
        path.unlink()
    elif damage == "fixture":
        (folder / "fixtures/session.v1.json").write_text('["private_value"]')
    elif damage == "malformed":
        path.write_text('{"private_value"')
    else:
        schema = json.loads(path.read_text())
        schema.update({"type": "private_value"} if damage == "metaschema" else {"$ref": "missing.json"})
        path.write_text(json.dumps(schema))
    contracts = report(tmp_path, tmp_path, 1)["contracts"]
    assert not contracts["ok"] and not contracts["files"][path.name]
    assert len(contracts["files"]) == 7
