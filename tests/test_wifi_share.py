"""All NetworkManager replies, radio identities and QR rendering are local fixtures."""
import base64
import copy
import fcntl
import importlib.machinery
import importlib.util
import json
import subprocess
import sys
from pathlib import Path
from types import SimpleNamespace

import pytest

HELPER = Path(__file__).resolve().parents[1] / "bin" / "kuwai-wifi-share"
loader = importlib.machinery.SourceFileLoader("wifi_share", str(HELPER))
share = importlib.util.module_from_spec(importlib.util.spec_from_loader(loader.name, loader))
sys.modules[loader.name] = share
loader.exec_module(share)

CLIENT, IDLE = "/devices/client", "/devices/idle"
UP, HOT = "/active/up", "/active/hot"
SAVED, TEMP = "/settings/saved", "/settings/temp"
AP = "/aps/home"
SSID = 'Café;5,"a:b"\\'
PASSWORD = 'fixture;pass,with:"\\'
PNG = b"\x89PNG\r\n\x1a\nfixture"
FIELDS = {"ok", "code", "ssid", "canShare", "hotspot", "band", "signal"}


def device(interface):
    return {
        share.DEVICE: dict(Interface=interface, Managed=True, State=30, ActiveConnection="/"),
        share.WIRELESS: dict(Mode=2, WirelessCapabilities=104, ActiveAccessPoint="/"),
    }


class Manager:
    def __init__(self):
        self.root = dict(Devices=[CLIENT], ActiveConnections=[UP], PrimaryConnection=UP, WirelessEnabled=True)
        self.objects = {
            share.ROOT: {share.NM: self.root},
            CLIENT: device("wlan0"),
            UP: {share.ACTIVE: dict(Uuid="home", Devices=[CLIENT], Connection=SAVED, Type=share.WIFI,
                                   State=2, Default=True)},
            SAVED: {share.PROFILE: {"Flags": 0}},
            AP: {share.AP: dict(Ssid=list(SSID.encode()), Frequency=5180, Strength=74)},
        }
        self.objects[CLIENT][share.DEVICE].update(State=100, ActiveConnection=UP)
        self.objects[CLIENT][share.WIRELESS]["ActiveAccessPoint"] = AP
        self.settings = {SAVED: {
            "connection": {"uuid": "home", "type": share.WIFI},
            share.WIFI: {"ssid": list(SSID.encode()), "mode": "infrastructure"},
            share.SECURITY: {"key-mgmt": "wpa-psk"},
        }}
        self.keys = {SAVED: PASSWORD}
        self.calls = []
        self.version = 1
        self.applied = None
        self.permissions = {share.NM + "." + k: "yes" for k in share.SHARE_PERMISSIONS}
        self.qrs = []
        self.before = lambda method: None
        self.after_add = lambda: None

    def spare(self):
        self.root["Devices"].append(IDLE)
        self.objects[IDLE] = device("wlan1")

    def encoder(self, args, **kwargs):
        self.qrs.append((args, kwargs))
        self.before("encode")
        return SimpleNamespace(stdout=PNG)

    def call_sync(self, owner, path, iface, method, params, result_type, flags, timeout, cancel):
        self.calls.append((path, method))
        self.before(method)
        assert 0 < timeout <= 15000
        args = params.unpack()
        if method == "GetNameOwner":
            assert owner == "org.freedesktop.DBus" and args == (share.NM,)
            return SimpleNamespace(unpack=lambda: (":1.61",))
        assert owner == ":1.61"
        if method == "GetManagedObjects":
            assert path == "/org/freedesktop" and iface == "org.freedesktop.DBus.ObjectManager"
            reply = (self.objects,)
        elif method == "GetPermissions":
            reply = (self.permissions,)
        elif method == "GetAll":
            assert iface == "org.freedesktop.DBus.Properties" and args == (share.DEVICE,) and path == IDLE
            reply = (self.objects[path][share.DEVICE],)
        elif method == "GetSettings":
            assert iface == share.PROFILE
            reply = (self.settings[path],)
        elif method == "GetAppliedConnection":
            assert iface == share.DEVICE and args == (0,)
            reply = (self.applied or self.settings[SAVED if path == CLIENT else TEMP], self.version)
        elif method == "GetSecrets":
            assert iface == share.PROFILE and args == (share.SECURITY,)
            reply = ({share.SECURITY: {"psk": self.keys[path]}},)
        elif method == "AddAndActivateConnection2":
            assert path == share.ROOT and iface == share.NM
            assert params.get_type_string() == "(a{sa{sv}}ooa{sv})"
            config, adapter, specific, options = args
            assert (adapter, specific, options) == (IDLE, "/", {"persist": "volatile"})
            self.keys[TEMP] = config[share.SECURITY].pop("psk")
            self.settings[TEMP] = config
            self.objects[TEMP] = {share.PROFILE: {"Flags": 5}}
            self.objects[HOT] = {share.ACTIVE: dict(Uuid=config["connection"]["uuid"], Devices=[IDLE],
                                                     Connection=TEMP, State=2, Type=share.WIFI, Default=False)}
            self.root["ActiveConnections"].append(HOT)
            self.objects[IDLE][share.DEVICE].update(State=100, ActiveConnection=HOT)
            self.objects[IDLE][share.WIRELESS]["Mode"] = 3
            self.after_add()
            reply = (TEMP, HOT, {})
        elif method == "DeactivateConnection":
            assert path == share.ROOT and iface == share.NM and args == (HOT,)
            self.root["ActiveConnections"].remove(HOT)
            self.objects[IDLE] = device("wlan1")
            del self.objects[HOT], self.objects[TEMP], self.settings[TEMP], self.keys[TEMP]
            reply = ()
        else:
            pytest.fail(f"unexpected D-Bus method {method}")
        return SimpleNamespace(unpack=lambda: copy.deepcopy(reply))

    def methods(self, name):
        return [p for p, m in self.calls if m == name]


@pytest.fixture
def nm(monkeypatch, tmp_path):
    if not share.GLib:
        pytest.skip("requires PyGObject for offline D-Bus variant serialization")
    fake = Manager()
    lock = tmp_path / "helper"
    lock.touch()
    monkeypatch.setattr(share, "__file__", str(lock))
    monkeypatch.setattr(share, "Gio", SimpleNamespace(bus_get_sync=lambda *_: fake, BusType=share.Gio.BusType,
                                                      DBusCallFlags=share.Gio.DBusCallFlags))
    monkeypatch.setattr(share, "subprocess", SimpleNamespace(run=fake.encoder, PIPE=subprocess.PIPE,
                                                            DEVNULL=subprocess.DEVNULL,
                                                            SubprocessError=subprocess.SubprocessError))
    monkeypatch.setattr(share, "permission", lambda: ["user:fixture:"])
    monkeypatch.setattr(share, "radio", lambda interface: interface)
    return fake


@pytest.fixture
def invoke(nm, capsys):
    def call(*args, code="ok"):
        exit_code = share.main(list(args))
        out, err = capsys.readouterr()
        assert not err and out.count("\n") == 1
        response = json.loads(out)
        assert out == json.dumps(response, separators=(",", ":")) + "\n"
        assert response["code"] == code
        assert response["ok"] == (code == "ok") == (exit_code == 0)
        extra = {"qr": {"png"}, "join": {"remembered"}}.get(args[0], set()) if code == "ok" else set()
        assert set(response) == FIELDS | extra
        for key in nm.keys.values():
            if key:
                assert json.dumps(key)[1:-1] not in out
        return response
    return call


def test_executable_rejects_bad_args_and_handles_absent_bus(tmp_path):
    env = {"PATH": "/usr/bin", "HOME": str(tmp_path), "XDG_RUNTIME_DIR": str(tmp_path),
           "DBUS_SYSTEM_BUS_ADDRESS": "unix:path=" + str(tmp_path / "missing"),
           "DBUS_SESSION_BUS_ADDRESS": "unix:path=" + str(tmp_path / "missing"), "G_DBUS_DEBUG": "all"}
    for args, code in [([], "usage"), (["status"], "backend"), (["start", "extra"], "usage"),
                       (["qr", "a", "b"], "usage"), (["unknown"], "usage")]:
        result = subprocess.run([HELPER, *args], capture_output=True, env=env, timeout=5)
        assert not result.stderr and result.returncode == 1
        assert json.loads(result.stdout) == share.Status().result(code)


def test_profile_verifies_offline_with_libnm(nm):
    import gi

    try:
        gi.require_version("NM", "1.0")
    except ValueError:
        pytest.skip("libnm introspection data is optional")
    from gi.repository import NM

    uid = "c664e1e2-2430-49da-866c-e6b854a93f61"
    config = share.GLib.Variant("a{sa{sv}}", share.profile(uid, "wlan1"))
    connection = NM.SimpleConnection.new_from_dbus(config)
    assert connection.verify() and connection.verify_secrets()
    settings = connection.to_dbus(NM.ConnectionSerializationFlags.NO_SECRETS).unpack()
    assert "psk" not in settings[share.SECURITY]
    assert share.owned(settings, 5, uid, "wlan1", share.hotspot_ssid(uid))


def test_single_client_never_interrupted(nm, invoke):
    assert invoke("status") == dict(ok=True, code="ok", ssid=SSID, canShare=True,
                                    hotspot="busy", band="5 GHz", signal=74)
    invoke("start", code="busy")
    invoke("stop", code="inactive")
    assert {m for _, m in nm.calls} == {"GetNameOwner", "GetManagedObjects", "GetSettings"}


def test_qr_escaped_stdin_and_no_other_output(nm, invoke):
    nm.settings[SAVED][share.WIFI]["hidden"] = True
    response = invoke("qr", SSID)
    assert base64.b64decode(response["png"], validate=True) == PNG
    assert nm.methods("GetSecrets") == [SAVED]
    (args, opts), = nm.qrs
    assert args == ["/usr/bin/qrencode", "-t", "PNG", "-o", "-", "-s", "6"]
    assert opts["input"].decode() == r'WIFI:T:WPA;S:Café\;5\,\"a\:b\"\\;P:fixture\;pass\,with\:\"\\;H:true;;'
    assert opts["env"] == {} and opts["stderr"] == subprocess.DEVNULL
    assert opts["stdout"] == subprocess.PIPE and opts["check"] and opts["timeout"] > 0


def test_sae_and_six_ghz(nm, invoke):
    nm.settings[SAVED][share.SECURITY]["key-mgmt"] = "sae"
    nm.objects[AP][share.AP]["Frequency"] = 6105
    assert invoke("qr")["band"] == "6 GHz"
    data = nm.qrs[0][1]["input"]
    assert data.startswith(b"WIFI:T:SAE;") and data.endswith(b";;") and b"H:true" not in data


@pytest.mark.parametrize("key", ["wpa-eap", "none", "owe", "ieee8021x", None])
def test_no_secret_for_unshareable_security(nm, invoke, key):
    nm.settings[SAVED][share.SECURITY]["key-mgmt"] = key
    assert not invoke("status")["canShare"]
    invoke("qr", SSID, code="unsupported")
    assert not nm.methods("GetSecrets") and not nm.qrs


@pytest.mark.parametrize("invalid", [b"other", b"\xff", b"line\nbreak", b"", b"x" * 33])
def test_invalid_or_unmatched_profile(nm, invoke, invalid):
    nm.settings[SAVED][share.WIFI]["ssid"] = invalid
    if invalid != b"other":
        nm.objects[AP][share.AP]["Ssid"] = invalid
    invoke("qr", code="disconnected")
    assert not nm.methods("GetSecrets")


def test_expected_ssid_guard(nm, invoke):
    invoke("qr", "different", code="changed")
    assert not nm.methods("GetSecrets")


def test_edited_profile_does_not_share_different_applied_network(nm, invoke):
    nm.applied = copy.deepcopy(nm.settings[SAVED])
    nm.applied[share.SECURITY]["key-mgmt"] = "wpa-eap"
    invoke("qr", code="changed")
    assert not nm.methods("GetSecrets")


def test_reapplied_network_during_encoding_discards_output(nm, invoke):
    def reapply(method):
        if method == "encode":
            nm.version += 1
    nm.before = reapply
    invoke("qr", code="changed")
    assert len(nm.qrs) == 1


@pytest.mark.parametrize("stage", ["GetSettings", "GetSecrets", "encode"])
def test_same_ssid_connection_swap_discards_qr(nm, invoke, stage):
    def swap(method):
        if method == stage:
            nm.objects[UP][share.ACTIVE]["Uuid"] = "replacement"
            nm.settings[SAVED]["connection"]["uuid"] = "replacement"
    nm.before = swap
    invoke("qr", SSID, code="disconnected" if stage == "GetSettings" else "changed")
    assert len(nm.qrs) == int(stage == "encode")
    assert len(nm.methods("GetSecrets")) == int(stage != "GetSettings")


@pytest.mark.parametrize("method,code", [("GetNameOwner", "backend"), ("GetSecrets", "secret"),
                                         ("encode", "encoder"), ("GetSettings", "backend")])
def test_errors_never_print_exception(nm, invoke, method, code):
    def deny(current):
        if method == current:
            raise OSError(PASSWORD)
    nm.before = deny
    invoke("qr", code=code)


def test_missing_secret_and_bad_encoder_output(nm, invoke, monkeypatch):
    nm.keys[SAVED] = ""
    invoke("qr", code="secret")
    assert not nm.qrs
    nm.keys[SAVED] = PASSWORD
    monkeypatch.setattr(share.subprocess, "run", lambda *a, **kw: SimpleNamespace(stdout=PASSWORD.encode()))
    invoke("qr", code="encoder")


@pytest.mark.parametrize("reason", ["unsupported", "unmanaged", "no_uplink", "no_default", "radio_off",
                                    "transition", "used", "active_ap", "same_radio", "unknown_radio"])
def test_refuses_unsafe_hotspot(nm, invoke, reason, monkeypatch):
    nm.spare()
    dev, wifi = nm.objects[IDLE][share.DEVICE], nm.objects[IDLE][share.WIRELESS]
    if reason == "unsupported":
        wifi["WirelessCapabilities"] = 64
    elif reason == "unmanaged":
        dev["Managed"] = False
    elif reason == "no_uplink":
        nm.root["PrimaryConnection"] = "/"
    elif reason == "no_default":
        nm.objects[UP][share.ACTIVE]["Default"] = False
    elif reason == "radio_off":
        nm.root["WirelessEnabled"] = False
    elif reason == "transition":
        dev["State"] = 40
    elif reason == "used":
        nm.objects[UP][share.ACTIVE]["Devices"].append(IDLE)
    elif reason == "active_ap":
        wifi["ActiveAccessPoint"] = AP
    else:
        monkeypatch.setattr(share, "radio", lambda _: "shared" if reason == "same_radio" else None)
    state = invoke("status")["hotspot"]
    assert state in ("busy", "unavailable")
    invoke("start", code=state)
    assert not nm.methods("AddAndActivateConnection2") and not nm.methods("DeactivateConnection")


@pytest.mark.parametrize("stage", ["GetManagedObjects", "GetAll"])
def test_spare_taken_before_activation(nm, invoke, stage):
    nm.spare()
    def take(method):
        if method == stage and len(nm.methods("GetManagedObjects")) == 2:
            nm.objects[IDLE][share.DEVICE]["State"] = 40
    nm.before = take
    invoke("start", code="changed")
    assert not nm.methods("AddAndActivateConnection2")


@pytest.mark.parametrize("missing", share.SHARE_PERMISSIONS)
def test_refuses_activation_that_might_wait_for_a_prompt(nm, invoke, missing):
    nm.spare()
    nm.permissions[share.NM + "." + missing] = "auth"
    invoke("start", code="unavailable")
    assert not nm.methods("AddAndActivateConnection2")


def test_wired_uplink_and_delayed_activation(nm, invoke):
    nm.spare()
    del nm.objects[CLIENT][share.WIRELESS]
    nm.objects[UP][share.ACTIVE]["Type"] = "802-3-ethernet"
    assert invoke("status")["ssid"] == ""
    invoke("start", code="busy")
    assert not nm.methods("AddAndActivateConnection2")
    nm.root["Devices"].append("/other")
    nm.objects["/other"] = device("wlan2")
    def pending():
        nm.objects[HOT][share.ACTIVE]["State"] = 1
    def activate(method):
        if method == "GetManagedObjects" and HOT in nm.objects and len(nm.methods(method)) >= 5:
            nm.objects[HOT][share.ACTIVE]["State"] = 2
    nm.after_add = pending
    nm.before = activate
    assert invoke("start")["hotspot"] == "active"
    assert invoke("stop")["hotspot"] == "ready"


def test_cleanup_ignores_replacement_connection(nm, invoke):
    nm.spare()
    def replace():
        nm.objects[HOT][share.ACTIVE]["Uuid"] = "replacement"
    nm.after_add = replace
    invoke("start", code="start_failed")
    assert not nm.methods("DeactivateConnection")


def test_start_qr_stop_and_rotate(nm, invoke):
    nm.spare()
    original = copy.deepcopy(nm.settings[SAVED])
    assert invoke("status")["hotspot"] == "ready"
    started = invoke("start")
    assert started["hotspot"] == "active" and started["ssid"].startswith("Kuwai-")
    assert not nm.methods("GetSecrets")
    cfg = nm.settings[TEMP]
    assert cfg["connection"]["autoconnect"] is False
    assert cfg["connection"]["permissions"] == ["user:fixture:"]
    assert cfg["connection"]["interface-name"] == "wlan1"
    assert cfg[share.WIFI]["mode"] == "ap"
    assert cfg[share.SECURITY] == {"key-mgmt": "wpa-psk", "proto": ["rsn"],
                                    "pairwise": ["ccmp"], "group": ["ccmp"]}
    assert cfg["ipv4"] == {"method": "shared", "never-default": True}
    assert cfg["ipv6"] == {"method": "disabled"}
    key = nm.keys[TEMP]
    assert 24 <= len(key) <= 63
    invoke("start", code="busy")
    invoke("qr", SSID, code="changed")
    invoke("qr", started["ssid"])
    assert nm.methods("GetSecrets") == [TEMP]
    assert key.encode() in nm.qrs[0][1]["input"]
    assert invoke("stop")["ssid"] == SSID
    assert nm.methods("DeactivateConnection") == [share.ROOT]
    assert nm.settings == {SAVED: original}
    invoke("start")
    assert key != nm.keys[TEMP]


@pytest.mark.parametrize("change", ["marker", "permissions", "persisted", "mode", "autoconnect", "security"])
def test_lookalike_ap_is_never_stopped_or_shared(nm, invoke, change):
    nm.spare()
    name = invoke("start")["ssid"]
    cfg = nm.settings[TEMP]
    if change == "marker":
        del cfg["user"]
    elif change == "permissions":
        cfg["connection"]["permissions"] = ["user:someone-else:"]
    elif change == "persisted":
        nm.objects[TEMP][share.PROFILE]["Flags"] = 0
    elif change == "mode":
        nm.objects[IDLE][share.WIRELESS]["Mode"] = 2
    elif change == "autoconnect":
        cfg["connection"]["autoconnect"] = True
    else:
        cfg[share.SECURITY]["proto"] = ["wpa"]
    invoke("stop", code="inactive")
    invoke("qr", name, code="changed")
    assert not nm.methods("DeactivateConnection") and not nm.methods("GetSecrets")


@pytest.mark.parametrize("failure", ["lost_reply", "failed", "timeout", "uplink_lost"])
def test_failed_activation_only_cleans_up_new_ap(nm, invoke, failure, monkeypatch):
    nm.spare()
    def fail():
        if failure == "lost_reply":
            raise OSError(PASSWORD)
        if failure == "uplink_lost":
            nm.root["PrimaryConnection"] = "/"
        nm.objects[HOT][share.ACTIVE]["State"] = 4 if failure == "failed" else 1
    nm.after_add = fail
    ticks = iter([0, 1, 13, 14, 15])
    monkeypatch.setattr(share, "time", SimpleNamespace(monotonic=lambda: next(ticks), sleep=lambda _: None))
    invoke("start", code="start_failed")
    assert nm.methods("DeactivateConnection") == [share.ROOT]
    assert nm.root["ActiveConnections"] == [UP] and list(nm.settings) == [SAVED]


def test_stop_denied_and_concurrent_actions(nm, invoke):
    nm.spare()
    with Path(share.__file__).open("rb") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        invoke("start", code="busy")
        invoke("stop", code="busy")
        assert not nm.calls
    invoke("start")
    def deny(method):
        if method == "DeactivateConnection":
            raise PermissionError(PASSWORD)
    nm.before = deny
    invoke("stop", code="stop_failed")
    assert invoke("status")["hotspot"] == "active"


def test_stop_rechecks_active_identity(nm, invoke):
    nm.spare()
    invoke("start")
    nm.calls.clear()
    def replaced(method):
        if method == "GetManagedObjects" and len(nm.methods(method)) == 2:
            nm.objects[HOT][share.ACTIVE]["Uuid"] = "replacement"
    nm.before = replaced
    invoke("stop", code="changed")
    assert not nm.methods("DeactivateConnection")


def credentials(**changes):
    return dict(dict(ssid="Campus", method="peap", hidden=False, identity="student", domain="login.example.edu",
                     password=PASSWORD, interface="wlan0"), **changes)


@pytest.mark.parametrize("method,inner", [("peap", "mschapv2"), ("ttls", "pap"), ("sae", ""), ("wpa-psk", ""), ("open", "")])
def test_join_profiles_verify_with_libnm(nm, method, inner):
    import gi
    gi.require_version("NM", "1.0")
    from gi.repository import NM

    profile = share.join_profile(credentials(method=method, hidden=not inner))
    connection = NM.SimpleConnection.new_from_dbus(share.GLib.Variant("a{sa{sv}}", profile))
    assert connection.verify() and connection.verify_secrets()
    settings = connection.to_dbus(NM.ConnectionSerializationFlags.NO_SECRETS).unpack()
    assert PASSWORD not in str(settings)
    assert settings["connection"]["permissions"] == ["user:fixture:"]
    assert not settings["connection"]["autoconnect"]
    if inner:
        assert settings[share.SECURITY]["key-mgmt"] == "wpa-eap"
        auth = settings["802-1x"]
        assert auth["system-ca-certs"] and auth["domain-match"] == "login.example.edu"
        assert auth["phase2-auth"] == inner and auth["eap"] == [method]
    else:
        assert settings[share.WIFI]["hidden"]
        if method == "open":
            assert share.SECURITY not in settings
        else:
            assert settings[share.SECURITY]["key-mgmt"] == method


@pytest.mark.parametrize("changes", [dict(domain=""), dict(domain="edu"), dict(domain="bad;other.edu"),
    dict(domain="*.edu"), dict(identity=""), dict(password=""), dict(method="tls"), dict(method="open"),
    dict(ssid=""), dict(ssid="表" * 11), dict(hidden=True, method="wpa-psk", password="tiny")])
def test_join_rejects_bad_input_before_activation(nm, changes):
    assert share.join(share.NetworkManager(), credentials(**changes))["code"] == "invalid"
    assert not nm.methods("AddAndActivateConnection2")


@pytest.mark.parametrize("method", ["peap", "ttls", "wpa-psk", "sae", "open"])
def test_join_only_the_chosen_adapter_and_enterprise_ap_via_stdin(nm, method, monkeypatch, invoke):
    from io import StringIO

    hidden = method not in ("peap", "ttls")
    nm.objects[CLIENT][share.WIRELESS]["AccessPoints"] = [AP]
    nm.objects[AP][share.AP].update(Ssid=b"Campus", RsnFlags=0x200)
    original = nm.call_sync
    calls = []
    def connect(owner, path, iface, name, params, *rest):
        if name != "AddAndActivateConnection2":
            return original(owner, path, iface, name, params, *rest)
        config, dev, specific, options = params.unpack()
        calls.append(dev)
        assert (dev, specific, options) == (CLIENT, "/" if hidden else AP, {"persist": "volatile"})
        assert config["connection"]["interface-name"] == "wlan0"
        if method == "open":
            assert PASSWORD not in str(config)
        else:
            assert config[share.SECURITY]["psk"] == PASSWORD if hidden else config["802-1x"]["password"] == PASSWORD
        nm.objects[HOT] = {share.ACTIVE: dict(State=2, Devices=[CLIENT], Uuid=config["connection"]["uuid"])}
        return SimpleNamespace(unpack=lambda: (TEMP, HOT, {}))
    monkeypatch.setattr(nm, "call_sync", connect)
    monkeypatch.setattr(sys, "stdin", StringIO(json.dumps(credentials(hidden=hidden, method=method))))
    invoke("join")
    assert calls == [CLIENT] and not nm.methods("DeactivateConnection") and not nm.qrs


@pytest.mark.parametrize("wish,refused,state,saved", [
    (True, False, 2, True), (True, True, 2, False), (False, False, 2, False), (None, False, 2, False), (True, False, 4, None)])
def test_a_network_is_saved_only_after_it_worked_and_only_when_asked(nm, monkeypatch, wish, refused, state, saved):
    original = nm.call_sync
    updates = []
    def connect(owner, path, iface, name, params, *rest):
        if name == "AddAndActivateConnection2":
            config = params.unpack()[0]
            nm.objects[HOT] = {share.ACTIVE: dict(State=state, Devices=[CLIENT], Uuid=config["connection"]["uuid"])}
            return SimpleNamespace(unpack=lambda: (TEMP, HOT, {}))
        if name == "Update2":
            assert path == TEMP and iface == share.PROFILE
            updates.append(params.unpack())
            if refused:
                raise PermissionError(PASSWORD)
            return SimpleNamespace(unpack=lambda: ({},))
        return original(owner, path, iface, name, params, *rest)
    monkeypatch.setattr(nm, "call_sync", connect)
    result = share.join(share.NetworkManager(), credentials(hidden=True, remember=wish))
    assert result.get("remembered") is saved and PASSWORD not in str(result)
    assert len(updates) == (1 if wish and state == 2 else 0)
    for config, flags, extra in updates:
        assert flags == share.TO_DISK and extra == {}
        assert config["connection"]["autoconnect"] and "interface-name" not in config["connection"]
        assert config["connection"]["permissions"] == ["user:fixture:"]
        assert config["802-1x"]["password"] == PASSWORD and config["802-1x"]["domain-match"] == "login.example.edu"


def test_enterprise_refuses_changed_security_adapter_and_hotspot(nm):
    nm.objects[CLIENT][share.WIRELESS]["AccessPoints"] = [AP]
    nm.objects[AP][share.AP].update(Ssid=b"Campus", RsnFlags=0x100)
    manager = share.NetworkManager()
    assert share.join(manager, credentials())["code"] == "changed"
    assert share.join(manager, credentials(interface="other"))["code"] == "changed"
    nm.objects[CLIENT][share.WIRELESS]["Mode"] = share.AP_MODE
    assert share.join(manager, credentials(hidden=True))["code"] == "busy"
    assert not nm.methods("AddAndActivateConnection2")
