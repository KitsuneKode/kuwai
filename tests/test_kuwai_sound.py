"""bin/kuwai-sound against a fake pactl: EasyEffects 8.3's autoload files are named and filled the way
it reads them (<node>:<route description>.json), "none" is a real empty preset, the old files are
moved, and nothing outside EasyEffects' own folder is written."""
import json
import os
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


def test_the_old_files_are_moved_to_the_name_easyeffects_reads(env):
    legacy(env, JA11, "JadeAudio JA11", "cadenza")
    legacy(env, D07, "Audiocular D07", "cadenza")
    code, before = run(env, "status")
    assert before["sinks"][JA11]["eq"] is None and before["sinks"][JA11]["legacy"] == "cadenza"
    code, res = run(env, "migrate")
    assert code == 0 and sorted(m["device"] for m in res["moved"]) == sorted([JA11, D07])
    assert sorted(p.name for p in env["auto"].iterdir()) == sorted([JA11 + ":Analog Output.json", D07 + ":Analog Output.json"])
    code, after = run(env, "status")
    assert after["sinks"][JA11]["eq"] == "cadenza" and after["sinks"][JA11]["legacy"] is None
    assert after["stale"] == []


def test_an_absent_devices_old_file_waits_for_it(env):
    bt = "bluez_output.41_42_FC_8B_C5_71.1"
    legacy(env, bt, "WF-C510", "cadenza")
    run(env, "migrate")
    assert (env["auto"] / (bt + ".json")).exists()


def test_a_file_for_a_card_profile_instead_of_a_route_is_reported_and_fixed(env):
    (env["auto"] / (JA11 + ":analog-stereo.json")).write_text(json.dumps(
        {"device": JA11, "device-description": "JadeAudio JA11", "device-profile": "analog-stereo", "preset-name": "cadenza"}))
    code, st = run(env, "status")
    assert [s["file"] for s in st["stale"]] == [JA11 + ":analog-stereo.json"]
    run(env, "migrate")
    assert sorted(p.name for p in env["auto"].iterdir()) == [JA11 + ":Analog Output.json"]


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
