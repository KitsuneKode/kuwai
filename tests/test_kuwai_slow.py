"""Why is my computer slow: the likeliest cause from a few readings, never a program from one."""
import copy
import json
from pathlib import Path
import re
import subprocess
import sys
import time

import pytest

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "lib"))
import kuwai_slow as slow  # noqa: E402


def unit(name, cpu=1.0, mem=2e8, agents=0, protected=False):
    return {"key": "app-" + name, "id": name.lower(), "label": name, "main": name.lower(), "cpu": cpu, "mem": mem, "agents": agents, "protected": protected}


def seen(units=(), frames=3, **more):
    frame = {"busy": 0.05, "swapIn": 0, "throttled": 0.0, "builds": 0, "buildTime": 0.0, "units": list(units) or [unit("Files")]}
    out = {"frames": [copy.deepcopy(frame) for _ in range(frames)], "cpus": 8, "memory": {"total": 16e9, "free": 8e9}, "psi": {"cpu": {}, "memory": {}, "io": {}},
           "scorching": False, "power": {"mode": "balanced", "battery": False}, "disks": [{"free": 2e11, "total": 5e11}], "screen": None}
    for f in out["frames"]:
        f.update(more.pop("frame", None) or more.get("each", {}))
    more.pop("each", None)
    return {**out, **more}


STALL = {"cpu": {}, "io": {}, "memory": {"full60": 12, "full10": 9}}
FULL = {"total": 16e9, "free": 1e9}


def test_a_calm_computer_is_said_to_be_calm():
    r = slow.judge(seen())
    assert r == {"kind": "calm", "say": "Nothing is slowing this computer down right now."}


def test_memory_names_the_app_and_what_helps():
    r = slow.judge(seen([unit("Chrome", mem=6e9), unit("Files")], psi=STALL, memory={"total": 12e9, "free": 1e9}))
    assert r["say"] == "Chrome uses most of the memory (6 GB). Closing tabs helps most." and r["fix"] == {"id": "show", "label": "Show Chrome", "key": "app-Chrome"}
    assert "Closing it helps" in slow.judge(seen([unit("Blender", mem=9e9)], psi=STALL, memory=FULL))["say"]
    assert "Stopping an agent" in slow.judge(seen([unit("T3 Code", mem=9e9, agents=4)], psi=STALL, memory=FULL))["say"]
    assert "no single app" in slow.judge(seen([unit("A"), unit("B")], psi=STALL, memory=FULL))["say"]


@pytest.mark.parametrize("field,value", [("mem", 9e9), ("cpu", 790.0)])
def test_a_program_is_never_blamed_on_one_reading(field, value):
    s = seen([unit("Files"), unit("Blender")], psi=STALL if field == "mem" else {"cpu": {}, "memory": {}, "io": {}}, memory=FULL if field == "mem" else {"total": 16e9, "free": 8e9},
             each={"busy": 0.99})
    s["frames"][1]["units"][1][field] = value
    r = slow.judge(s)
    assert "app" not in r and "Blender" not in json.dumps(r.get("fix"))


def test_one_program_many_agents_builds_and_a_crowd_are_told_apart():
    each = {"busy": 0.95}
    r = slow.judge(seen([unit("Blender", cpu=600), unit("Files")], each=each))
    assert r["say"] == "Blender keeps the processor busy (75% of it)." and r["app"] == "Blender"
    assert slow.judge(seen([unit("T3 Code", cpu=600, agents=7)], each=each))["kind"] == "agents"
    assert slow.judge(seen([unit("Kitty", cpu=600)], each={**each, "builds": 6, "buildTime": 0.8}))["kind"] == "builds"
    r = slow.judge(seen([unit("Zen", cpu=240), unit("Slack", cpu=230), unit("Files", cpu=220)], each=each))
    assert r["say"] == "Several programs share the processor: Zen, Slack and Files."


def test_heat_power_disk_and_screens():
    hot = seen(each={"throttled": 0.4, "busy": 0.9}, power={"mode": "performance", "battery": False})
    assert slow.judge(hot)["kind"] == "heat" and slow.judge(hot)["fix"]["id"] == "balanced"
    hot["frames"][1]["throttled"] = 0
    assert slow.judge(hot)["kind"] != "heat"
    r = slow.judge(seen(power={"mode": "low-power", "battery": True}))
    assert r["say"].startswith("On battery, the power mode saves energy") and r["fix"]["id"] == "balanced"
    assert "The disk is full: 900 MB left" in slow.judge(seen(disks=[{"free": 9e8, "total": 5e11}]))["say"]
    assert "nearly full" in slow.judge(seen(disks=[{"free": 2e10, "total": 5e11}]))["say"]
    assert slow.judge(seen(psi={"cpu": {}, "memory": {}, "io": {"full60": 20, "full10": 18}}))["kind"] == "disk"
    assert "NVIDIA graphics while the desktop draws on Intel" in slow.judge(seen(screen={"card": "NVIDIA", "draws": "Intel"}))["say"]


def test_upkeep_in_the_background_isnt_blamed_on_an_app():
    r = slow.judge(seen([{**unit("Update", cpu=500), "id": "kuwai-update"}], each={"busy": 0.9}))
    assert r["kind"] == "background" and "An update is running" in r["say"] and r["fix"]["id"] == "updates"
    r = slow.judge(seen([{**unit("Index", cpu=90), "main": "baloo_file_extractor"}], psi={"cpu": {}, "memory": {}, "io": {"full60": 20, "full10": 18}}))
    assert "indexing files" in r["say"]


def test_every_button_says_what_it_does_and_nothing_names_a_helper():
    worst = [seen([unit("Chrome", mem=9e9)], psi=STALL, memory=FULL), seen(each={"throttled": 1.0}), seen([unit("X", cpu=700)], each={"busy": 1.0}), seen(disks=[{"free": 0, "total": 5e11}])]
    for s in worst:
        r = slow.judge(s)
        assert r["fix"]["label"].split()[0] in ("Show", "Open", "Use") and "kuwai-" not in r["say"] and "/" not in r["say"]


def fake_machine(tmp_path):
    proc, sysfs = tmp_path / "proc", tmp_path / "sys"
    for path, text in {proc / "stat": "cpu  100 0 100 800 0 0 0 0 0 0\n", proc / "meminfo": "MemTotal: 16000000 kB\nMemAvailable: 8000000 kB\n", proc / "vmstat": "pswpin 7\n",
                       proc / "pressure/memory": "some avg10=1.00 avg60=2.00 avg300=0 total=1\nfull avg10=3.50 avg60=4.25 avg300=0 total=1\n",
                       proc / "41/stat": "41 (rustc) R 1 " + "0 " * 9 + "30 12 0 0 20 0 1 0 555 0\n", proc / "42/stat": "42 (a) b) S 1\n",
                       sysfs / "firmware/acpi/platform_profile": "low-power\n", sysfs / "class/power_supply/AC/type": "Mains\n", sysfs / "class/power_supply/AC/online": "0\n",
                       sysfs / "class/power_supply/BAT0/type": "Battery\n", sysfs / "devices/system/cpu/cpu0/thermal_throttle/package_throttle_total_time_ms": "90\n",
                       sysfs / "class/drm/card0/device/vendor": "0x8086\n", sysfs / "class/drm/card1/device/vendor": "0x10de\n",
                       sysfs / "class/drm/card0-eDP-1/status": "connected\n", sysfs / "class/drm/card0-eDP-1/enabled": "enabled\n",
                       sysfs / "class/drm/card1-DP-3/status": "connected\n", sysfs / "class/drm/card1-DP-3/enabled": "enabled\n",
                       tmp_path / "run/kuwai-gpu": "primary=intel\nprofile=balanced\n"}.items():
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(text)
    return slow.Machine(proc, sysfs, tmp_path / "run", str(tmp_path))


def test_the_readings_come_from_the_kernel(tmp_path):
    m = fake_machine(tmp_path)
    assert m.clock() == (200, 1000) and m.memory() == {"total": 16000000 * 1024, "free": 8000000 * 1024} and m.swapped_in() == 7
    assert m.pressure("memory") == {"some10": 1.0, "some60": 2.0, "full10": 3.5, "full60": 4.25} and m.pressure("io") == {}
    assert m.builds() == {"41:555": 42} and m.throttled_ms() == 90 and m.power() == {"mode": "low-power", "battery": True}
    assert m.far_screen() == {"card": "NVIDIA", "draws": "Intel"}
    (tmp_path / "run/kuwai-gpu").write_text("primary=nvidia\n")
    assert m.far_screen() is None


def test_a_machine_that_answers_nothing_is_calm(tmp_path):
    class Nobody:
        cpus = 4

        def sample(self):
            return {"units": []}
    got = slow.look(slow.Machine(tmp_path / "no", tmp_path / "no", tmp_path / "no", str(tmp_path)), Nobody(), sleep=lambda s: None)
    got["disks"] = []
    assert slow.judge(got)["kind"] == "calm" and len(got["frames"]) == slow.LOOKS - 1


@pytest.fixture
def home(tmp_path, monkeypatch):
    monkeypatch.setenv("XDG_STATE_HOME", str(tmp_path / "state"))
    return tmp_path / "state/kuwai"


def test_slow_moments_are_kept_once_and_read_back_in_words(home):
    now = int(time.time())
    assert slow.note("memory", "Chrome", now - 7200) and slow.note("heat", "", now - 100)
    assert not slow.note("heat", "", now) and not slow.note("calm") and not slow.note("mode")
    (home / "hot/20261205-061106").mkdir(parents=True)
    (home / "freezes/20261113-180330").mkdir(parents=True)
    (home / "freezes/nonsense-x").mkdir()
    assert [m["say"] for m in slow.moments()] == ["The processor was too hot", "Memory ran short · Chrome held the most", "kuwai itself was busy", "You noted a frozen window"]
    for i in range(40):
        slow.note("program", "App", now + 4000 * (i + 1))
    assert len(json.loads((home / "slow.json").read_text())) == slow.KEEP


@pytest.mark.parametrize("text", ["", "{", "null", '{"a": 1}', '[1, {"at": "x", "kind": "heat"}, {"at": 5, "kind": "rm -rf"}, {"at": 1e300, "kind": "heat"}]'])
def test_a_broken_history_is_an_empty_one(home, text):
    home.mkdir(parents=True)
    (home / "slow.json").write_text(text)
    assert slow.noted() == [] and slow.moments() == []


def test_the_command_only_takes_what_it_knows(home):
    run = lambda *a: subprocess.run([str(ROOT / "bin/kuwai-slow"), *a], env={"PATH": "/usr/bin:/bin", "HOME": str(home), "XDG_STATE_HOME": str(home)}, capture_output=True, text=True, timeout=30)
    assert run("--note", "rm").returncode == 2 and run("--what").returncode == 2
    assert run("--note", "memory", "Chrome\n\x1b[2J").returncode == 0
    assert json.loads((home / "kuwai/slow.json").read_text())[0] | {"at": 0} == {"at": 0, "kind": "memory", "app": "Chrome [2J"}


def test_a_part_of_the_system_is_never_told_to_close():
    r = slow.judge(seen([unit("kuwai", mem=9e9, protected=True)], psi=STALL, memory=FULL))
    assert "Closing other apps helps most." in r["say"] and "Closing it" not in r["say"]
    assert slow.judge(seen([unit("kuwai", cpu=98, protected=True)]))["kind"] == "calm"


def test_the_look_reads_only_what_the_light_reading_gives():
    from tasks.rows import Sampler
    light = Sampler(mem_every=1, detail=False)
    light.sample()
    rows = light.sample()["units"]
    source = Path(slow.__file__).read_text()
    wanted = re.search(r'for k in \(("key"[^)]*)\)', source)[1].replace('"', "").split(", ")
    assert "protected" in wanted
    assert all(k in row for row in rows for k in wanted)
