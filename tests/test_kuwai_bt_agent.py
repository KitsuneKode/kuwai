"""Unit tests for the interactive org.bluez.Agent1 helper (bin/kuwai-bt-agent)."""
import importlib.machinery
import importlib.util
import json
import os
import select
import shutil
import subprocess
import sys
import time
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[1]
AGENT = ROOT / "bin/kuwai-bt-agent"
sys.path.insert(0, str(ROOT / "lib"))
from kuwai_dbus import CALL, ERROR, NO_REPLY, RETURN, Bus, Out  # noqa: E402

DEVICE = "/org/bluez/hci0/dev_AA_BB_CC_11_22_33"
AUDIO = "0000110b-0000-1000-8000-00805f9b34fb"
HID = "00001124-0000-1000-8000-00805F9B34FB"
POLICY = """<busconfig><type>system</type><listen>unix:path={path}</listen><auth>EXTERNAL</auth>
<policy context="default"><allow user="*"/><allow own="*"/><allow send_type="method_call"/><allow send_destination="*"/><allow receive_sender="*"/></policy></busconfig>"""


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


class Bluez:
    """A Bluetooth service with one device, driven one step at a time."""

    def __init__(self, address):
        self.bus, self.calls, self.replies = Bus(address), [], {}
        self.agent, self.paired, self.accepts, self.silent = "", False, True, False
        self.bus.answer(self.bus.ask("Hello"))
        self.own()

    def own(self):
        self.bus.answer(self.bus.ask("RequestName", "su", "org.bluez", 0))

    def step(self, seconds=0.02):
        if select.select([self.bus.sock], [], [], seconds)[0]:
            self.bus.more()
        while (msg := self.bus.ready()) is not None:
            if msg["kind"] == CALL:
                self.asked(msg)
            elif msg["kind"] in (RETURN, ERROR):
                self.replies[msg["reply_to"]] = (msg["kind"] == RETURN and "ok" or msg["error"], msg["body"].any(msg["signature"]))

    def asked(self, msg):
        name = msg["member"]
        args = msg["body"].any(msg["signature"])
        self.calls.append((name, *args))
        back = [(5, "u", msg["serial"]), (6, "s", msg["sender"])]
        if name == "GetAll" and self.silent:
            return
        if name == "GetAll":
            self.bus.send(RETURN, back, "a{sv}", self.device())
        elif name == "RegisterAgent" and not self.accepts:
            body = Out()
            body.s("not now")
            self.bus.send(ERROR, [(4, "s", "org.bluez.Error.Failed"), *back], "s", bytes(body.data))
        else:
            if name == "RegisterAgent":
                self.agent = msg["sender"]
            if not msg["flags"] & NO_REPLY:
                self.bus.send(RETURN, back)

    def device(self):
        body = Out()

        def entry(name, kind, write):
            body.s(name)
            body.g(kind)
            write()
        body.array(8, [
            lambda: entry("Address", "s", lambda: body.s("AA:BB:CC:11:22:33")),
            lambda: entry("Alias", "s", lambda: body.s("Naïve <b>Buds</b>")),
            lambda: entry("Class", "u", lambda: body.u(2360324)),
            lambda: entry("Paired", "b", lambda: body.u(self.paired)),
            lambda: entry("UUIDs", "as", lambda: body.strings([AUDIO.upper()])),
        ])
        return bytes(body.data)

    def ask(self, name, signature="", *args, bus=None):
        body = Out()
        for kind, value in zip(signature, args):
            if kind == "q":
                body.data += value.to_bytes(2, "little")
            else:
                body.s(value) if kind in "so" else body.u(value)
        return (bus or self.bus).call(self.agent, "/org/kuwai/BluetoothAgent", "org.bluez.Agent1", name, signature, bytes(body.data))


class Pairing:
    def __init__(self, bluez, address):
        self.bluez = bluez
        env = {"PATH": os.environ["PATH"], "DBUS_SYSTEM_BUS_ADDRESS": address}
        self.proc = subprocess.Popen([str(AGENT)], stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE, env=env)
        os.set_blocking(self.proc.stdout.fileno(), False)
        self.heard = b""

    def until(self, found, seconds=8):
        end = time.monotonic() + seconds
        while time.monotonic() < end:
            self.bluez.step()
            if (got := found()) is not None:
                return got
        raise AssertionError(f"nothing came; heard {self.heard!r}, calls {self.bluez.calls}")

    def event(self):
        def line():
            self.heard += self.proc.stdout.read() or b""
            if b"\n" not in self.heard:
                return None
            one, self.heard = self.heard.split(b"\n", 1)
            return json.loads(one)
        return self.until(line)

    def answer(self, serial):
        return self.until(lambda: self.bluez.replies.get(serial))

    def say(self, **said):
        self.proc.stdin.write(json.dumps(said).encode() + b"\n")
        self.proc.stdin.flush()

    def ended(self):
        return self.until(self.proc.poll)


@pytest.fixture
def address(tmp_path):
    if not shutil.which("dbus-daemon"):
        pytest.skip("needs dbus-daemon")
    path, conf = tmp_path / "bus", tmp_path / "bus.conf"
    conf.write_text(POLICY.format(path=path))
    daemon = subprocess.Popen(["dbus-daemon", f"--config-file={conf}", "--nofork"], stderr=subprocess.DEVNULL)
    for _ in range(300):
        if path.exists():
            break
        time.sleep(0.02)
    yield f"unix:path={path}"
    daemon.terminate()
    daemon.wait()


@pytest.fixture
def pairing(address):
    bluez = Bluez(address)
    p = Pairing(bluez, address)
    assert p.event() == {"event": "ready", "path": "/org/kuwai/BluetoothAgent", "capability": "KeyboardDisplay"}
    yield p
    p.proc.kill()
    p.proc.wait()


KNOWN = {"address": "AA:BB:CC:11:22:33", "name": "Naïve <b>Buds</b>", "uuids": [AUDIO], "paired": False}


def test_it_registers_as_the_default_agent_and_leaves_when_controls_closes(pairing):
    assert [c for c in pairing.bluez.calls if c[0] != "GetAll"] == [
        ("RegisterAgent", "/org/kuwai/BluetoothAgent", "KeyboardDisplay"), ("RequestDefaultAgent", "/org/kuwai/BluetoothAgent")]
    pairing.proc.stdin.close()
    assert pairing.ended() == 0
    pairing.until(lambda: ("UnregisterAgent", "/org/kuwai/BluetoothAgent") in pairing.bluez.calls or None)


@pytest.mark.parametrize("method, signature, args, kind, code, said, gets", [
    ("RequestConfirmation", "ou", (DEVICE, 42), "confirm", "000042", {"accept": True}, ("ok", [])),
    ("RequestConfirmation", "ou", (DEVICE, 42), "confirm", "000042", {"accept": False}, ("org.bluez.Error.Rejected", ["Pairing rejected by user"])),
    ("RequestAuthorization", "o", (DEVICE,), "authorize", "", {"accept": True}, ("ok", [])),
    ("RequestPinCode", "o", (DEVICE,), "pin", "", {"accept": True, "value": " 0000 "}, ("ok", ["0000"])),
    ("RequestPasskey", "o", (DEVICE,), "passkey", "", {"accept": True, "value": "12 34 56"}, ("ok", [123456])),
])
def test_a_prompt_shows_the_device_and_takes_one_answer(pairing, method, signature, args, kind, code, said, gets):
    serial = pairing.bluez.ask(method, signature, *args)
    assert pairing.event() == {"event": "cancel", "reason": "superseded"}
    assert pairing.event() == {"event": "prompt", "id": 1, "kind": kind, "code": code, "uuid": "", **KNOWN}
    pairing.say(id=7, accept=True)
    pairing.say(id=1, **said)
    assert pairing.answer(serial) == gets


@pytest.mark.parametrize("method, kind, value", [("RequestPinCode", "pin", "x" * 17), ("RequestPinCode", "pin", ""), ("RequestPasskey", "passkey", "1234567"), ("RequestPasskey", "passkey", "abc")])
def test_a_code_that_cannot_be_right_is_refused_and_said(pairing, method, kind, value):
    serial = pairing.bluez.ask(method, "o", DEVICE)
    pairing.event(), pairing.event()
    pairing.say(id=1, accept=True, value=value)
    assert pairing.answer(serial)[0] == "org.bluez.Error.Rejected"
    assert pairing.event() == {"event": "invalid", "id": 1, "kind": kind}


def test_a_code_to_type_on_the_device_is_shown_at_once(pairing):
    serial = pairing.bluez.ask("DisplayPasskey", "ouq", DEVICE, 7, 3)
    assert pairing.event() == {"event": "display", "kind": "passkey", "code": "000007", "entered": 3, **KNOWN}
    assert pairing.answer(serial) == ("ok", [])
    pairing.bluez.ask("DisplayPinCode", "os", DEVICE, "0042")
    assert pairing.event() == {"event": "display", "kind": "pin", "code": "0042", **KNOWN}


def test_a_newer_request_and_a_cancel_end_the_open_prompt(pairing):
    first = pairing.bluez.ask("RequestPinCode", "o", DEVICE)
    second = pairing.bluez.ask("RequestConfirmation", "ou", DEVICE, 5)
    assert pairing.answer(first) == ("org.bluez.Error.Canceled", ["Superseded by newer pairing request"])
    assert [pairing.event()["event"] for _ in range(4)] == ["cancel", "prompt", "cancel", "prompt"]
    pairing.bluez.ask("Cancel")
    assert pairing.answer(second) == ("org.bluez.Error.Canceled", ["Pairing cancelled"])
    assert pairing.event() == {"event": "cancel", "reason": "cancelled"}


def test_a_cancel_that_overtakes_the_device_lookup_shows_no_prompt(pairing):
    pairing.bluez.silent = True
    serial = pairing.bluez.ask("RequestPinCode", "o", DEVICE)
    pairing.bluez.ask("Cancel")
    assert pairing.event() == {"event": "cancel", "reason": "cancelled"}
    assert pairing.answer(serial)[0] == "org.bluez.Error.Canceled"
    pairing.bluez.silent = False
    pairing.bluez.ask("DisplayPinCode", "os", DEVICE, "1")
    assert pairing.event()["event"] == "display"


def test_a_device_that_says_nothing_about_itself_is_asked_for_by_address(pairing):
    pairing.bluez.silent = True
    pairing.bluez.ask("RequestAuthorization", "o", DEVICE)
    pairing.event()
    assert pairing.event() == {"event": "prompt", "id": 1, "kind": "authorize", "code": "", "uuid": "", "address": "AA:BB:CC:11:22:33", "name": "AA:BB:CC:11:22:33", "uuids": [], "paired": False}


def test_an_unpaired_keyboard_service_is_never_offered(pairing):
    serial = pairing.bluez.ask("AuthorizeService", "os", DEVICE, HID)
    assert pairing.answer(serial) == ("org.bluez.Error.Rejected", ["Unpaired HID service rejected"])
    pairing.bluez.paired = True
    pairing.bluez.ask("AuthorizeService", "os", DEVICE, HID)
    pairing.event()
    asked = pairing.event()
    assert (asked["event"], asked["kind"], asked["uuid"], asked["paired"]) == ("prompt", "authorize", HID, True)


def test_only_the_bluetooth_service_may_ask(pairing, address):
    other = Bus(address)
    other.answer(other.ask("Hello"))
    serial = pairing.bluez.ask("RequestPinCode", "o", DEVICE, bus=other)
    with pytest.raises(ConnectionError):
        other.answer(serial)
    pairing.bluez.ask("DisplayPinCode", "os", DEVICE, "1")
    assert pairing.event()["event"] == "display"


def test_it_registers_again_after_the_bluetooth_service_restarts(pairing):
    pairing.bluez.ask("RequestPinCode", "o", DEVICE)
    pairing.event(), pairing.event()
    pairing.bluez.bus.answer(pairing.bluez.bus.ask("ReleaseName", "s", "org.bluez"))
    assert pairing.event() == {"event": "cancel", "reason": "cancelled"}
    pairing.bluez.own()
    assert pairing.event()["event"] == "ready"


def test_a_refused_registration_ends_it_with_a_failure(address):
    bluez = Bluez(address)
    bluez.accepts = False
    p = Pairing(bluez, address)
    assert p.event()["event"] == "error"
    assert p.ended() == 1


def test_waiting_for_a_pairing_loads_no_gobject(pairing):
    maps = Path(f"/proc/{pairing.proc.pid}/maps").read_text()
    assert "libgobject" not in maps and "libgio" not in maps
