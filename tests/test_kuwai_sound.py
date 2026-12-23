"""bin/kuwai-sound against a fake pactl: EasyEffects 8.3's autoload files are named and filled the way
it reads them (<node>:<route description>.json), "none" is a real empty preset, nothing in a folder
EasyEffects watches is ever deleted or half-written (a file going away under its listing aborts
EasyEffects 8.3.3), and nothing outside EasyEffects' own folder is written."""
import ctypes
import ctypes.util
import json
import os
import struct
import subprocess
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[1]
HELPER = ROOT / "bin" / "kuwai-sound"

JA11 = "alsa_output.usb-FIIO_JadeAudio_JA11-00.analog-stereo"
D07 = "alsa_output.usb-TTGK_Technology_Co._Ltd_Audiocular_D07-00.analog-stereo"
SPK = "alsa_output.pci-0000_00_1f.3.analog-stereo"
HDMI = "alsa_output.pci-0000_01_00.1.hdmi-stereo"


def sink(name, nick, ports, active):
    return {"name": name, "description": nick, "active_port": active,
            "ports": [{"name": n, "description": d} for n, d in ports],
            "properties": {"node.nick": nick}}


SINKS = [
    sink(JA11, "JadeAudio JA11", [("analog-output", "Analog Output")], "analog-output"),
    sink(D07, "Audiocular D07", [("analog-output", "Analog Output")], "analog-output"),
    sink(SPK, "ALC257 Analog", [("analog-output-speaker", "Speakers"), ("analog-output-headphones", "Headphones")], "analog-output-headphones"),
    sink(HDMI, "XV272U X1", [("hdmi-output-0", "HDMI / DisplayPort")], "hdmi-output-0"),
    {"name": "easyeffects_sink", "description": "Easy Effects Sink", "ports": [], "properties": {}},
]


@pytest.fixture
def env(tmp_path):
    bin_ = tmp_path / "bin"
    bin_.mkdir()
    data = tmp_path / "share"
    (data / "easyeffects" / "output").mkdir(parents=True)
    (data / "easyeffects" / "autoload" / "output").mkdir(parents=True)
    (data / "easyeffects" / "output" / "cadenza.json").write_text(json.dumps({"output": {"plugins_order": ["equalizer#0"]}}))
    answer = tmp_path / "sinks.json"
    answer.write_text(json.dumps(SINKS))
    p = bin_ / "pactl"
    p.write_text(f'#!/bin/sh\necho "$*" >> "{tmp_path}/pactl.calls"\n'
                 f'[ "$*" = "-f json list sinks" ] || exit 3\ncat "{answer}"\n')
    p.chmod(0o755)
    ee = bin_ / "easyeffects"
    ee.write_text(f'#!/bin/sh\necho "$*" >> "{tmp_path}/easyeffects.calls"\n')
    ee.chmod(0o755)
    sc = bin_ / "systemctl"
    sc.write_text(f'#!/bin/sh\necho "$*" >> "{tmp_path}/systemctl.calls"\n'
                  f'case "$*" in *show*) [ -e "{tmp_path}/no-unit" ] && echo not-found || echo loaded ;; esac\n')
    sc.chmod(0o755)
    e = dict(os.environ, PATH=f"{bin_}:{os.environ['PATH']}", XDG_DATA_HOME=str(data), HOME=str(tmp_path))
    return {"env": e, "data": data, "auto": data / "easyeffects" / "autoload" / "output", "tmp": tmp_path, "answer": answer}


def run(env, *args):
    out = subprocess.run([str(HELPER), *args], env=env["env"], capture_output=True, text=True, timeout=20)
    return out.returncode, json.loads(out.stdout) if out.stdout.strip() else None


def legacy(env, node, desc, preset):
    (env["auto"] / (node + ".json")).write_text(json.dumps(
        {"device": node, "device-description": desc, "device-profile": "analog-stereo", "preset-name": preset}, indent=4))


def test_the_file_is_named_and_filled_as_easyeffects_8_reads_it(env):
    code, res = run(env, "eq", JA11, "cadenza")
    assert code == 0 and res["ok"]
    f = env["auto"] / (JA11 + ":Analog Output.json")
    doc = json.loads(f.read_text())
    assert doc == {"device": JA11, "device-description": "JadeAudio JA11", "device-profile": "Analog Output", "preset-name": "cadenza"}


def test_every_output_route_of_a_device_gets_the_same_eq(env):
    run(env, "eq", SPK, "")
    names = sorted(p.name for p in env["auto"].iterdir())
    assert names == [SPK + ":Headphones.json", SPK + ":Speakers.json"]


def test_a_slash_in_the_route_is_written_as_easyeffects_writes_it(env):
    run(env, "eq", HDMI, "")
    assert (env["auto"] / (HDMI + ":HDMI _ DisplayPort.json")).exists()


def test_none_is_an_empty_chain_easyeffects_can_load(env):
    run(env, "eq", JA11, "")
    flat = json.loads((env["data"] / "easyeffects" / "output" / "No effects.json").read_text())
    assert flat == {"output": {"blocklist": [], "plugins_order": []}}
    assert json.loads((env["auto"] / (JA11 + ":Analog Output.json")).read_text())["preset-name"] == "No effects"


def test_an_owners_own_no_effects_preset_is_left_alone(env):
    own = env["data"] / "easyeffects" / "output" / "No effects.json"
    own.write_text('{"output": {"plugins_order": ["limiter#0"]}}')
    run(env, "eq", JA11, "")
    assert own.read_text() == '{"output": {"plugins_order": ["limiter#0"]}}'


def test_the_old_files_get_the_name_easyeffects_reads_and_stay(env):
    legacy(env, JA11, "JadeAudio JA11", "cadenza")
    legacy(env, D07, "Audiocular D07", "cadenza")
    code, before = run(env, "status")
    assert before["sinks"][JA11]["eq"] is None and before["sinks"][JA11]["legacy"] == "cadenza"
    code, res = run(env, "migrate")
    assert code == 0 and sorted(m["device"] for m in res["moved"]) == sorted([JA11, D07])
    assert sorted(p.name for p in env["auto"].iterdir()) == sorted([JA11 + ":Analog Output.json", D07 + ":Analog Output.json",
                                                                    JA11 + ".json", D07 + ".json"])
    code, after = run(env, "status")
    assert after["sinks"][JA11]["eq"] == "cadenza"
    assert run(env, "migrate")[1]["moved"] == []


def test_an_absent_devices_old_file_waits_for_it(env):
    bt = "bluez_output.41_42_FC_8B_C5_71.1"
    legacy(env, bt, "WF-C510", "cadenza")
    run(env, "migrate")
    assert (env["auto"] / (bt + ".json")).exists()


def test_a_file_for_a_card_profile_instead_of_a_route_is_reported_and_a_right_one_written(env):
    (env["auto"] / (JA11 + ":analog-stereo.json")).write_text(json.dumps(
        {"device": JA11, "device-description": "JadeAudio JA11", "device-profile": "analog-stereo", "preset-name": "cadenza"}))
    code, st = run(env, "status")
    assert [s["file"] for s in st["stale"]] == [JA11 + ":analog-stereo.json"]
    run(env, "migrate")
    assert sorted(p.name for p in env["auto"].iterdir()) == [JA11 + ":Analog Output.json", JA11 + ":analog-stereo.json"]


def test_nothing_easyeffects_lists_is_ever_deleted_or_half_written(env):
    other = env["auto"] / (JA11 + ":Line Out.json")
    other.write_text(json.dumps({"device": JA11, "device-profile": "Line Out", "preset-name": "cadenza"}))
    legacy(env, JA11, "JadeAudio JA11", "cadenza")
    before = {p.name for p in env["auto"].iterdir()}
    for preset in ("cadenza", "", "cadenza"):
        assert run(env, "eq", JA11, preset)[1]["ok"]
    run(env, "migrate")
    after = {p.name for p in env["auto"].iterdir()}
    assert before <= after
    assert all(p.suffix == ".json" for p in env["auto"].iterdir())
    assert all(p.suffix == ".json" for p in (env["data"] / "easyeffects" / "output").iterdir())
    assert list((env["data"] / "easyeffects" / ".kuwai-staging").iterdir()) == []


def test_an_unchanged_eq_writes_nothing(env):
    run(env, "eq", JA11, "cadenza")
    f = env["auto"] / (JA11 + ":Analog Output.json")
    stamp = f.stat().st_mtime_ns
    code, res = run(env, "eq", JA11, "cadenza")
    assert res["written"] == 0 and f.stat().st_mtime_ns == stamp


def test_now_loads_into_a_running_easyeffects_only(env):
    code, res = run(env, "eq", JA11, "cadenza", "--now")
    assert res["loaded"] is True
    assert (env["tmp"] / "easyeffects.calls").read_text().split("\n")[0] == "-l cadenza"
    env["answer"].write_text(json.dumps([s for s in SINKS if s["name"] != "easyeffects_sink"]))
    (env["tmp"] / "easyeffects.calls").unlink()
    code, res = run(env, "eq", JA11, "", "--now")
    assert res["ok"] and res["loaded"] is False
    assert not (env["tmp"] / "easyeffects.calls").exists()
    code, res = run(env, "eq", JA11, "cadenza")
    assert res["loaded"] is False and not (env["tmp"] / "easyeffects.calls").exists()


def test_status_says_whether_easyeffects_runs(env):
    assert run(env, "status")[1]["running"] is True
    env["answer"].write_text(json.dumps([s for s in SINKS if s["name"] != "easyeffects_sink"]))
    assert run(env, "status")[1]["running"] is False


def test_status_lists_presets_and_routes(env):
    code, st = run(env, "status")
    assert code == 0 and st["readable"]
    assert st["presets"] == ["cadenza"]
    assert st["sinks"][SPK]["route"] == "Headphones"
    assert st["sinks"][SPK]["routes"] == ["Speakers", "Headphones"]
    assert "easyeffects_sink" not in st["sinks"]


def test_unknown_presets_names_and_absent_devices_are_refused(env):
    assert run(env, "eq", JA11, "nope")[1]["reason"] == "preset"
    assert run(env, "eq", JA11, "../x")[1]["reason"] == "preset"
    assert run(env, "eq", "../../etc/passwd", "cadenza")[1]["reason"] == "name"
    assert run(env, "eq", "easyeffects_sink", "cadenza")[1]["reason"] == "name"
    assert run(env, "eq", "bluez_output.00.1", "cadenza")[1]["reason"] == "absent"
    assert list(env["auto"].iterdir()) == []


def test_no_pactl_answer_changes_nothing(env):
    env["answer"].write_text("not json")
    code, res = run(env, "eq", JA11, "cadenza")
    assert code == 1 and res["reason"] == "unreadable"
    assert run(env, "status")[1]["readable"] is False
    assert list(env["auto"].iterdir()) == []


def test_it_only_ever_asks_pactl_for_the_list(env):
    run(env, "status"); run(env, "eq", JA11, "cadenza"); run(env, "migrate")
    calls = set((env["tmp"] / "pactl.calls").read_text().split("\n")) - {""}
    assert calls == {"-f json list sinks"}


def test_a_bad_command_is_a_usage_error(env):
    out = subprocess.run([str(HELPER), "eq", JA11], env=env["env"], capture_output=True, text=True)
    assert out.returncode == 2 and "usage" in out.stderr
    out = subprocess.run([str(HELPER), "eq", JA11, "cadenza", "--later"], env=env["env"], capture_output=True, text=True)
    assert out.returncode == 2


IN_MODIFY, IN_CLOSE_WRITE, IN_MOVED_FROM, IN_MOVED_TO, IN_CREATE, IN_DELETE = 0x2, 0x8, 0x40, 0x80, 0x100, 0x200


class Inotify:
    def __init__(self, *dirs):
        self.libc = ctypes.CDLL(ctypes.util.find_library("c"), use_errno=True)
        self.fd = self.libc.inotify_init1(os.O_NONBLOCK)
        assert self.fd >= 0
        for d in dirs:
            assert self.libc.inotify_add_watch(self.fd, str(d).encode(), 0xFFF) >= 0

    def events(self):
        out = []
        while True:
            try:
                buf = os.read(self.fd, 65536)
            except BlockingIOError:
                break
            i = 0
            while i < len(buf):
                _, mask, _, size = struct.unpack_from("iIII", buf, i)
                name = buf[i + 16:i + 16 + size].rstrip(b"\0").decode()
                out.append((mask, name))
                i += 16 + size
        os.close(self.fd)
        return out


def test_easyeffects_folders_see_only_whole_files_renamed_in(env):
    legacy(env, JA11, "JadeAudio JA11", "cadenza")
    (env["auto"] / (D07 + ":analog-stereo.json")).write_text(json.dumps(
        {"device": D07, "device-description": "Audiocular D07", "device-profile": "analog-stereo", "preset-name": "cadenza"}))
    watch = Inotify(env["auto"], env["data"] / "easyeffects" / "output")
    run(env, "migrate")
    for preset in ("", "cadenza", "", "cadenza"):
        assert run(env, "eq", SPK, preset)[1]["ok"]
        assert run(env, "eq", JA11, preset, "--now")[1]["ok"]
    run(env, "status")
    seen = watch.events()
    bad = [(hex(m), n) for m, n in seen if m & (IN_CREATE | IN_DELETE | IN_MOVED_FROM | IN_MODIFY | IN_CLOSE_WRITE)]
    assert bad == []
    assert any(m & IN_MOVED_TO for m, n in seen)
    assert all(n.endswith(".json") for m, n in seen if m & IN_MOVED_TO)


def test_easyeffects_is_started_only_through_its_user_unit(env):
    code, res = run(env, "start")
    assert code == 0 and res["ok"]
    calls = (env["tmp"] / "systemctl.calls").read_text().split("\n")
    assert "--user start --no-block easyeffects.service" in calls
    assert not (env["tmp"] / "easyeffects.calls").exists()
    assert run(env, "status")[1]["unit"] is True
    (env["tmp"] / "no-unit").touch()
    code, res = run(env, "start")
    assert code == 1 and res["reason"] == "no-unit"
    assert run(env, "status")[1]["unit"] is False


@pytest.fixture
def doctor(monkeypatch):
    monkeypatch.syspath_prepend(str(ROOT / "lib"))
    import kuwai_usb_audio
    return kuwai_usb_audio


def saved_usb():
    digital = JA11.replace("analog-stereo", "iec958-stereo")
    return {"order": [JA11, D07, digital], "devices": {
        JA11: {"title": "FiiO JA11"}, D07: {"title": "D07"}, digital: {"title": "JA11 digital"}}}


def test_usb_diagnosis_correlates_last_known_ports_and_drops_stale_errors(doctor):
    text = """usb 1-9.4: Product: JadeAudio JA11
usb 1-9.2: Product: Audiocular D07
usb 1-9.4: device descriptor read/64, error -110
usb 1-9-port2: unable to enumerate USB device"""
    ports = doctor.history(text)
    rows = doctor.diagnose(saved_usb(), {}, [], {}, ports)
    assert [r["state"] for r in rows] == ["hub", "hub"]
    assert rows[0]["lastPort"] == "1-9.4"
    rows = doctor.diagnose(saved_usb(), {}, [], {}, doctor.history(text + "\nusb 1-9.2: Product: Mouse"))
    assert [r["state"] for r in rows] == ["port", "absent"]
    assert doctor.diagnose(saved_usb(), {}, [], {}, {})[0]["state"] == "absent"
    assert doctor.diagnose(saved_usb(), {}, [], {}, {}, False)[0]["state"] == "unknown"


def test_usb_diagnosis_reports_the_first_missing_layer(doctor):
    usb = {"2-7": {"product": "JadeAudio JA11", "authorized": True, "card": None}}
    def check(sinks=None, cards=None):
        return doctor.diagnose(saved_usb(), sinks, cards or [], usb, {})[0]["state"]
    assert check() == "driver"
    usb["2-7"]["card"] = "0"
    assert check() == "service"
    assert check({}, [{"properties":{"api.alsa.card":"0"}, "active_profile":"off"}]) == "profile"
    assert check({}, [{"properties":{"alsa.card":1}, "active_profile":"off"}]) == "output"
    assert check({JA11: {}}) == "ready"
    assert check({JA11.replace("analog-stereo", "iec958-stereo"): {}}) == "ready"
    usb["2-7"]["authorized"] = False
    assert check({}) == "unauthorized"
    usb["1-2"] = dict(usb["2-7"])
    assert check({}) == "ambiguous"
    assert not doctor.matches("JA1", JA11)


def test_usb_sysfs_mapping_keeps_device_identity_local(tmp_path, doctor):
    usb, sound = tmp_path / "devices", tmp_path / "sound"
    device = usb / "2-7.2"
    interface = device / "2-7.2:1.0"
    interface.mkdir(parents=True)
    (device / "product").write_text("JadeAudio JA11\n")
    (device / "serial").write_text("private-serial")
    (sound / "card3").mkdir(parents=True)
    (sound / "card3/device").symlink_to(interface)
    found = doctor.hardware(usb, sound)
    assert found["2-7.2"]["card"] == "3"
    assert "private-serial" not in json.dumps(found)


def test_usb_doctor_is_read_only_and_understands_reverse_journal(doctor, monkeypatch):
    calls = []
    def capture(args):
        calls.append(args[0])
        if args[0] == "journalctl":
            assert "--reverse" in args
            return "usb 1-9-port4: unable to enumerate USB device\nusb 1-9.4: Product: JadeAudio JA11"
        assert args == ["pactl", "-f", "json", "list", "cards"]
        return "[]"
    monkeypatch.setattr(doctor, "capture", capture)
    monkeypatch.setattr(doctor, "hardware", lambda: {})
    out = doctor.report(saved_usb(), {})
    assert out["devices"][0]["state"] == "port"
    assert calls == ["journalctl", "pactl"]
    assert JA11 not in json.dumps(out)


def test_dac_retries_only_when_a_transient_layer_needs_to_settle(doctor, monkeypatch):
    sleeps, probes = [], []
    monkeypatch.setattr(doctor.time, "sleep", sleeps.append)
    monkeypatch.setattr(doctor, "capture", lambda *a: "[]")
    monkeypatch.setattr(doctor, "hardware", lambda: {"1-9.4": {"product": "JadeAudio JA11", "card": "3", "authorized": True}})
    def refresh(timeout):
        probes.append(timeout)
        return {JA11: {}} if len(probes) == 2 else {}
    result = doctor.report(saved_usb(), {}, refresh)
    assert result["attempts"] == 3 and result["devices"][0]["state"] == "ready"
    assert sleeps == [0.25, 0.75]
    assert all(0 < t <= 1.5 for t in probes)
    assert doctor.report(saved_usb(), {JA11: {}}, refresh)["attempts"] == 1
    sleeps.clear()
    assert doctor.report(saved_usb(), None, lambda t: None)["attempts"] == 4
    assert sleeps == [0.25, 0.75, 1.5]


def test_upstream_failures_shared_input_and_last_seen_port(doctor):
    events = """usb 1-4: Product: JadeAudio JA11
usb 1-9.4: Product: JadeAudio JA11
usb 1-9: USB disconnect, device number 11
usb 1-9: USB disconnect, device number 12
usb 1-9-port2: cannot reset (err = -71)
usb usb1-port9: Cannot enable. Maybe the USB cable is bad?"""
    ports = doctor.history(events)
    assert ports["1-9.2"]["failed"] is True
    rows = doctor.diagnose(saved_usb(), {}, [], {"1-9.3": {"product": "Wireless Receiver", "hid": True}}, ports)
    assert rows[0]["state"] == "hub" and rows[0]["lastPort"] == "1-9.4"
    assert rows[0]["hubDisconnects"] == 2 and rows[0]["sharesHid"]
    reordered = saved_usb()
    reordered["order"].reverse()
    assert doctor.diagnose(reordered, {}, [], {}, ports)[0]["deviceKey"] == rows[0]["deviceKey"]


def test_probe_deadline_stops_further_retries(doctor, monkeypatch):
    clock = iter([0, 9])
    monkeypatch.setattr(doctor.time, "monotonic", lambda: next(clock))
    monkeypatch.setattr(doctor, "capture", lambda *a: "[]")
    monkeypatch.setattr(doctor, "hardware", lambda: {"1-3": {"product": "JadeAudio JA11", "card": None, "authorized": True}})
    out = doctor.report(saved_usb(), {}, lambda t: pytest.fail("over budget"))
    assert out["attempts"] == 1


def test_diagnosis_child_process_has_parent_death_signal_and_timeout(doctor, monkeypatch):
    def spawn(argv, **options):
        assert argv == ["setpriv", "--pdeathsig", "KILL", "--", "fixture"]
        assert options["timeout"] == 1
        raise subprocess.TimeoutExpired(argv, 1)
    monkeypatch.setattr(doctor.subprocess, "run", spawn)
    assert doctor.capture(["fixture"], 1) is None


def test_starter_eq_preset_is_created_atomically_and_never_overwrites_user_preset(env):
    code, res = run(env, "eq", JA11, "Warm")
    assert code == 0 and res["ok"] and res["preset"] == "Warm"
    warm_path = env["data"] / "easyeffects" / "output" / "Warm.json"
    assert warm_path.exists()
    doc = json.loads(warm_path.read_text())
    assert doc["output"]["plugins_order"] == ["equalizer#0"]

    custom = '{"output": {"plugins_order": ["equalizer#0"], "custom": true}}'
    warm_path.write_text(custom)
    code, res = run(env, "eq", D07, "Warm")
    assert code == 0 and res["ok"]
    assert warm_path.read_text() == custom


def test_volume_cli_uses_perceptual_steps_respects_device_limit_and_unmutes(tmp_path):
    bin_ = tmp_path / "bin"
    bin_.mkdir()
    cfg = tmp_path / "cfg"
    (cfg / "kuwai").mkdir(parents=True)
    (cfg / "kuwai" / "outputs.json").write_text(json.dumps({
        "version": 1, "order": [JA11],
        "devices": {JA11: {"title": "FiiO JA11", "kind": "usb", "limit": 0.50}}
    }))
    state = tmp_path / "vol.state"
    state.write_text("Volume: 0.00 [MUTED]\n")
    wpctl = bin_ / "wpctl"
    wpctl.write_text(
        f'#!/bin/sh\n'
        f'echo "$*" >> "{tmp_path}/wpctl.calls"\n'
        f'case "$1" in\n'
        f'  get-volume) cat "{state}" ;;\n'
        f'  inspect) echo \'node.name = "{JA11}"\' ;;\n'
        f'  set-mute) sed -i "s/ \\[MUTED\\]//" "{state}" ;;\n'
        f'  set-volume) echo "Volume: $5" > "{state}" ;;\n'
        f'esac\n'
    )
    wpctl.chmod(0o755)
    e = dict(os.environ, PATH=f"{bin_}:{os.environ['PATH']}", XDG_CONFIG_HOME=str(cfg), HOME=str(tmp_path))

    def call(*args):
        out = subprocess.run([str(HELPER), *args], env=e, capture_output=True, text=True, timeout=10)
        return out.returncode, json.loads(out.stdout)

    code, res = call("volume", "up")
    assert code == 0 and res["ok"] and res["volume"] == 0.02 and res["unmuted"] is True
    code, res = call("volume", "up")
    assert code == 0 and res["volume"] == 0.04
    code, res = call("volume", "set", "0.90")
    assert code == 0 and res["volume"] == 0.50 and res["limit"] == 0.50
    code, res = call("volume", "up")
    assert code == 0 and res["volume"] == 0.50
    code, res = call("volume", "down")
    assert code == 0 and res["volume"] == 0.46


def test_restore_stereo_enable_profile_bt_autoswitch_and_rate_mode(tmp_path):
    bin_ = tmp_path / "bin"
    bin_.mkdir()
    cfg = tmp_path / "cfg"
    cards = [
        {
            "name": "bluez_card.41_42_FC_8B_C5_71",
            "active_profile": "headset-head-unit-msbc",
            "properties": {"api.bluez5.address": "41:42:FC:8B:C5:71"},
            "profiles": {
                "a2dp-sink-aac": {"available": True, "priority": 200, "sinks": 1},
                "a2dp-sink-sbc": {"available": True, "priority": 100, "sinks": 1},
                "headset-head-unit-msbc": {"available": True, "priority": 50, "sinks": 1},
            },
        },
        {
            "name": "alsa_card.usb-FIIO_JA11-00",
            "active_profile": "off",
            "properties": {"api.alsa.card": "3"},
            "profiles": {
                "off": {"available": True, "priority": 0, "sinks": 0},
                "output:analog-stereo": {"available": True, "priority": 500, "sinks": 1},
            },
        },
    ]
    cards_file = tmp_path / "cards.json"
    cards_file.write_text(json.dumps(cards))
    pactl = bin_ / "pactl"
    pactl.write_text(
        f'#!/bin/sh\n'
        f'echo "$*" >> "{tmp_path}/pactl.calls"\n'
        f'if [ "$*" = "-f json list cards" ]; then cat "{cards_file}"; fi\n'
    )
    pactl.chmod(0o755)
    wpctl = bin_ / "wpctl"
    wpctl.write_text(f'#!/bin/sh\necho "$*" >> "{tmp_path}/wpctl.calls"\n')
    wpctl.chmod(0o755)
    pw_meta = bin_ / "pw-metadata"
    pw_meta.write_text(f'#!/bin/sh\necho "$*" >> "{tmp_path}/pw-metadata.calls"\n')
    pw_meta.chmod(0o755)
    e = dict(os.environ, PATH=f"{bin_}:{os.environ['PATH']}", XDG_CONFIG_HOME=str(cfg), HOME=str(tmp_path))

    def call(*args):
        out = subprocess.run([str(HELPER), *args], env=e, capture_output=True, text=True, timeout=10)
        return out.returncode, json.loads(out.stdout)

    code, res = call("restore-stereo", "bluez_output.41_42_FC_8B_C5_71.1", "alsa_input.usb-BOYA-00.mono")
    assert code == 0 and res["ok"] and res["profile"] == "a2dp-sink-aac"
    pcalls = (tmp_path / "pactl.calls").read_text().splitlines()
    assert "set-default-source alsa_input.usb-BOYA-00.mono" in pcalls
    assert "set-card-profile bluez_card.41_42_FC_8B_C5_71 a2dp-sink-aac" in pcalls

    code, res = call("enable-profile", "alsa_card.usb-FIIO_JA11-00")
    assert code == 0 and res["ok"] and res["profile"] == "output:analog-stereo"

    code, res = call("bt-autoswitch", "off")
    assert code == 0 and res["ok"] and res["btAutoswitch"] is False
    assert "settings --save bluetooth.autoswitch-to-headset-profile false" in (tmp_path / "wpctl.calls").read_text()

    for mode, expected_force, expected_snippet in [
        ("smooth", "48000", "[ 48000 ]"),
        ("hires", "96000", "[ 96000 ]"),
        ("follow", "0", "44100 48000 88200 96000 176400 192000"),
    ]:
        code, res = call("rate", mode)
        assert code == 0 and res["ok"] and res["applied"] is True
        conf_text = (cfg / "pipewire" / "pipewire.conf.d" / "60-kuwai-clock.conf").read_text()
        assert expected_snippet in conf_text
        assert f"-n settings 0 clock.force-rate {expected_force}" in (tmp_path / "pw-metadata.calls").read_text()


def test_private_pipewire_null_sink_and_rate_metadata(tmp_path):
    """Run a private PipeWire daemon in an isolated runtime dir (never touching the live session)
    to verify real pw-metadata rate switching and null-sink node creation."""
    import shutil
    import time

    if not all(shutil.which(cmd) for cmd in ("pipewire", "pw-cli", "pw-metadata")):
        pytest.skip("pipewire tools not installed")
    runtime = tmp_path / "pw-rt"
    runtime.mkdir(mode=0o700)
    cfg = tmp_path / "cfg"
    cfg.mkdir()
    pw_env = {
        "PATH": os.environ["PATH"],
        "HOME": str(tmp_path),
        "XDG_RUNTIME_DIR": str(runtime),
        "XDG_CONFIG_HOME": str(cfg),
        "XDG_DATA_HOME": str(tmp_path / "share"),
        "PIPEWIRE_RUNTIME_DIR": str(runtime),
        "DBUS_SESSION_BUS_ADDRESS": "unix:path=/dev/null/kuwai-test-no-bus",
    }
    proc = subprocess.Popen(["pipewire"], env=pw_env, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    try:
        sock = runtime / "pipewire-0"
        deadline = time.monotonic() + 5.0
        while time.monotonic() < deadline and not sock.exists():
            if proc.poll() is not None:
                pytest.skip("private pipewire exited early in sandbox")
            time.sleep(0.05)
        if not sock.exists():
            pytest.skip("private pipewire socket did not appear in time")

        null_sink = subprocess.run(
            ["pw-cli", "create-node", "adapter",
             "{ factory.name=support.null-audio-sink node.name=kuwai_test_null_sink media.class=Audio/Sink object.linger=true }"],
            env=pw_env, capture_output=True, text=True, timeout=5,
        )
        assert null_sink.returncode == 0

        for mode, expected_force in (("hires", "96000"), ("smooth", "48000"), ("follow", "0")):
            res = subprocess.run([str(HELPER), "rate", mode], env=pw_env, capture_output=True, text=True, timeout=8)
            assert res.returncode == 0
            data = json.loads(res.stdout)
            assert data["ok"] is True and data["applied"] is True
            meta = subprocess.run(["pw-metadata", "-n", "settings"], env=pw_env, capture_output=True, text=True, timeout=5)
            assert meta.returncode == 0
            assert f"key:'clock.force-rate' value:'{expected_force}'" in meta.stdout
    finally:
        proc.terminate()
        try:
            proc.wait(timeout=3)
        except subprocess.TimeoutExpired:
            proc.kill()
