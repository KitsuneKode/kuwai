"""Devices coming and going never build a row inside a dying device's teardown, and lists are updated
in place, not rebuilt (the 2026-11-30 crash: a PwNode's destructor reached QQuickRepeater::setModel,
which made a row for the node going away). Run in the bwrap sandbox, then a lint that keeps every list
fed by PipeWire, Bluetooth or the tray on SettledModel."""
import json
import re
import shutil
import subprocess
import tempfile
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[2]
NEEDS = ("qs", "bwrap", "dbus-run-session", "Xvfb")
LIVE = re.compile(r"Pipewire\.|Bluetooth\.|SystemTray\.|\bview\.(?:apps|sinks|sources)\b|\bbt\.(?:mine|nearby)\b|devList\.nodes|page\.rows")


@pytest.mark.skipif(any(shutil.which(b) is None for b in NEEDS), reason="needs qs, bwrap, dbus-run-session and Xvfb")
def test_a_hundred_devices_coming_and_going_never_build_a_row_for_one_that_is_going():
    with tempfile.TemporaryDirectory(prefix="kuwai-devices-") as out:
        run = subprocess.run([str(ROOT / "bin/kuwai-ui-test"), "--case", "devices", "--backend", "x11", "--output", out],
                             capture_output=True, text=True, timeout=120)
        if run.returncode == 2:
            pytest.skip("sandbox unqualified: " + run.stdout.strip())
        verdict = json.loads(run.stdout.strip().splitlines()[-1])
        log = (Path(out) / "runtime.log").read_text() if (Path(out) / "runtime.log").exists() else ""
        assert verdict["status"] == "PASS", log[-2000:]


def test_every_list_fed_by_pipewire_bluetooth_or_the_tray_settles_first():
    offenders = []
    for q in sorted((ROOT / "shell").rglob("*.qml")):
        for n, line in enumerate(q.read_text().splitlines(), 1):
            m = re.search(r"\bmodel:\s*(.*)", line)
            if m and LIVE.search(m.group(1)) and "SettledModel" not in m.group(1):
                offenders.append(f"{q.relative_to(ROOT)}:{n}: {line.strip()}")
    assert offenders == []


def test_settled_model_takes_its_values_a_turn_later():
    src = (ROOT / "shell/components/SettledModel.qml").read_text()
    assert "onSourceChanged:" in src and "Qt.callLater(model.settle)" in src
    assert "values: []" in src


def test_outputs_never_acts_inside_a_pipewire_signal():
    src = (ROOT / "shell/services/Outputs.qml").read_text()
    assert "onLiveChanged: if (!pinned) settle.restart()" in src
    assert "onLiveDefaultChanged: if (!pinned) settle.restart()" in src
    assert "present = live" not in src.replace("root.present = root.live", "")
