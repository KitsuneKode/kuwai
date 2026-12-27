import json
from pathlib import Path
import subprocess

import pytest


def probe(tmp_path, backend):
    source = (Path(__file__).resolve().parents[2] / "shell/services/NetExtras.qml").read_text()
    args, script = source.split("id: probe", 1)[1].split("command: ", 1)[1].split("`", 2)[:2]
    command = json.loads(args.strip().removesuffix(",") + "]")
    for name, body in {
        "busctl": """
            case "$backend:$*" in
                nm:*NetworkManager|iwd:*net.connman.iwd|slow:*net.connman.iwd) exit 0 ;;
                *) exit 1 ;;
            esac""",
        "iwctl": """
            touch "$HOME/started"
            if [ "$backend" = slow ]; then exec sleep 6; fi
            case "$*" in
                "device list") echo "wlan0 00 station" ;;
                "device wlan0 show") echo "Powered on" ;;
                "station wlan0 show") echo "Connected network Home" ;;
            esac""",
    }.items():
        path = tmp_path / name
        path.write_text("#!/bin/sh\n" + body)
        path.chmod(0o700)
    return subprocess.run([*command, script.replace("\\\\", "\\")], capture_output=True, text=True, timeout=9,
                          env={"PATH": f"{tmp_path}:/usr/bin", "HOME": str(tmp_path), "backend": backend})


@pytest.mark.parametrize("backend", ["nm", "none"])
def test_no_waiting_for_an_absent_wifi_service(tmp_path, backend):
    assert probe(tmp_path, backend).stdout.strip() == backend
    assert not (tmp_path / "started").exists()


def test_slow_wifi_probe_ends_before_the_next_refresh(tmp_path):
    assert probe(tmp_path, "slow").returncode == 124
    assert probe(tmp_path, "iwd").stdout.splitlines() == ["iwd wlan0", "powered on", "Connected network Home"]
