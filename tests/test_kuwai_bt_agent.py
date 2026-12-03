"""Unit tests for the interactive org.bluez.Agent1 helper (bin/kuwai-bt-agent)."""
import importlib.machinery
import importlib.util
import json
import subprocess
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
AGENT = ROOT / "bin/kuwai-bt-agent"


def load_mod():
    loader = importlib.machinery.SourceFileLoader("kuwai_bt_agent", str(AGENT))
    spec = importlib.util.spec_from_loader("kuwai_bt_agent", loader)
    mod = importlib.util.module_from_spec(spec)
    loader.exec_module(mod)
    return mod


def test_bt_agent_dbus_xml_is_valid():
    r = subprocess.run([str(AGENT), "--check"], capture_output=True, text=True, timeout=10)
    assert r.returncode == 0, r.stderr
    doc = json.loads(r.stdout)
    assert doc["ok"] is True
    assert doc["interface"] == "org.bluez.Agent1"
    for method in (
        "Release",
        "RequestPinCode",
        "DisplayPinCode",
        "RequestPasskey",
        "DisplayPasskey",
        "RequestConfirmation",
        "RequestAuthorization",
        "AuthorizeService",
        "Cancel",
    ):
        assert method in doc["methods"]


def test_bt_agent_helpers_format_and_validate():
    mod = load_mod()
    assert mod.address_from_path("/org/bluez/hci0/dev_AA_BB_CC_11_22_33") == "AA:BB:CC:11:22:33"
    assert mod.address_from_path("/org/bluez/hci0") == ""
    assert mod.format_passkey(42) == "000042"
    assert mod.format_passkey(123456) == "123456"
    assert mod.parse_reply('{"id": 1, "accept": true, "value": "1234"}') == {"id": 1, "accept": True, "value": "1234"}
    assert mod.parse_reply('{"id": 2, "accept": false}') == {"id": 2, "accept": False, "value": ""}
    assert mod.parse_reply('{"id": true, "accept": true}') is None
    assert mod.parse_reply('{"id": 0, "accept": true}') is None
    assert mod.parse_reply("not json") is None
    assert mod.is_hid_uuid("00001124-0000-1000-8000-00805f9b34fb") is True
    assert mod.is_hid_uuid("00001812-0000-1000-8000-00805f9b34fb") is True
    assert mod.is_hid_uuid("0000110b-0000-1000-8000-00805f9b34fb") is False
    assert mod.PROMPT_TIMEOUT_S < 60
