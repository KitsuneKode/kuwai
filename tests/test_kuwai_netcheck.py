"""`kuwai doctor` says which step of a bad connection is broken, and only that one."""
import copy
import json
import socket
import subprocess
import sys
import threading
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "lib"))
import kuwai_netcheck as net  # noqa: E402

GOOD = {"link": {"kind": "wifi", "signal": 82}, "router": {"address": True, "answers": True, "ms": 2},
        "dns": {"addresses": ["192.0.2.1"], "ms": 15, "direct": True}, "internet": {"tried": 8, "opened": 8},
        "https": {"tried": 12, "opened": 12, "works": True}, "ssh": {"tried": 12, "opened": 12, "works": True},
        "redials": False}


def verdict(**changes):
    seen = copy.deepcopy(GOOD)
    for key, value in changes.items():
        seen[key] = {**seen[key], **value} if isinstance(value, dict) else value
    rows = list(net.judge(seen))
    assert [r[0] for r in rows] == ["wifi", "router", "dns", "internet", "github-https", "github-ssh"]
    for name, status, message, fix in rows:
        assert message and (status != "warn" or fix), name
    return {name: (status, message, fix) for name, status, message, fix in rows}


def broken(**changes):
    return [name for name, row in verdict(**changes).items() if row[0] == "warn"]


def test_a_good_connection_has_nothing_to_fix():
    assert broken() == []


def test_each_broken_step_is_the_one_named():
    assert broken(link={"signal": 20}) == ["wifi"]
    dead = {"tried": 12, "opened": 0, "works": False}
    nothing = {"internet": {"opened": 0}, "https": dead, "ssh": dead}
    assert broken(router={"answers": False}, **nothing) == ["router"]
    assert broken(link={"kind": "none", "signal": None}, router={"address": False, "answers": False}, **nothing) == ["wifi", "router"]
    assert broken(dns={"addresses": [], "ms": None}, https=dead, ssh=dead) == ["dns"]
    assert broken(dns={"ms": 2600}) == ["dns"]
    assert broken(internet={"opened": 0}, https=dead, ssh=dead) == ["internet"]
    assert broken(https=dead, ssh=dead) == ["github-https", "github-ssh"]
    assert broken(https={"works": False}) == ["github-https"]


def test_a_port_the_network_blocks_gets_githubs_other_door():
    status, message, fix = verdict(ssh={"tried": 12, "opened": 0, "works": False})["github-ssh"]
    assert status == "warn" and "blocks" in message and "ssh.github.com" in fix and "443" in fix


def test_new_connections_lost_on_the_way_are_not_called_an_outage():
    rows = verdict(https={"opened": 7}, ssh={"opened": 8})
    assert "5 of 12 new connections got no answer" in rows["github-https"][1]
    assert "provider" in rows["github-https"][2]
    assert rows["github-ssh"][0] == "warn" and "ConnectionAttempts" in rows["github-ssh"][2]
    assert rows["internet"][0] == rows["router"][0] == "ok"
    patient = verdict(https={"opened": 7}, ssh={"opened": 8}, redials=True)["github-ssh"]
    assert patient[0] == "ok" and "tries again" in patient[1]
    assert broken(https={"opened": 11}, ssh={"opened": 11}) == [], "one lost packet is not a fault"


def test_a_router_that_ignores_checks_but_passes_traffic_is_fine():
    assert broken(router={"answers": False}) == []


def test_ssh_is_patient_only_with_both_settings(monkeypatch):
    for settings, patient in (("connecttimeout none\nconnectionattempts 1\n", False),
                              ("connecttimeout 3\nconnectionattempts 1\n", False),
                              ("connecttimeout 3\nconnectionattempts 8\n", True), ("", False)):
        monkeypatch.setattr(net, "command", lambda argv, timeout=3, out=settings: out)
        assert net.redials() is patient


def test_a_listener_is_open_and_a_closed_port_refuses():
    with socket.create_server(("127.0.0.1", 0)) as server:
        port = server.getsockname()[1]

        def greet():
            for _ in range(2):
                client, _peer = server.accept()
                with client:
                    client.sendall(b"SSH-2.0-test\r\n")
        threading.Thread(target=greet, daemon=True).start()
        assert net.connect("127.0.0.1", port)[0] == "open"
        assert net.speaks("127.0.0.1", port)
    assert net.connect("127.0.0.1", port)[0] == "refused"


def test_doctor_runs_the_network_steps_alone(tmp_path):
    stub = "import sys; sys.argv = ['kuwai-doctor', '--network', '--json']\n" \
           f"import runpy; sys.path.insert(0, {str(ROOT / 'lib')!r}); import kuwai_netcheck as n\n" \
           f"n.measure = lambda: {GOOD!r}\n" \
           f"runpy.run_path({str(ROOT / 'bin/kuwai-doctor')!r}, run_name='__main__')\n"
    done = subprocess.run([sys.executable, "-c", stub], env={"HOME": str(tmp_path), "PATH": "/usr/bin:/bin"},
                          capture_output=True, text=True, timeout=20)
    assert done.returncode == 0, done.stderr
    assert [c["id"] for c in json.loads(done.stdout)["checks"]] == ["wifi", "router", "dns", "internet", "github-https", "github-ssh"]
    assert "--network" in (ROOT / "bin/kuwai").read_text()
