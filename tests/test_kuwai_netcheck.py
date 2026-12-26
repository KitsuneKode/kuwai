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
    assert status == "warn" and "port 22" in message and "ssh.github.com" in fix and "443" in fix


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


def test_diagnosis_offers_only_a_working_alternative():
    ok, failed = (10, "ok"), (5, "tcp")
    near = GOOD["router"]
    assert net.diagnosis(near, False, ok, ok, failed, ok)[2]
    assert not net.diagnosis(near, False, ok, ok, failed, failed)[2]
    assert not net.diagnosis(near, False, ok, ok, ok, ok)[2]
    assert "API" in net.diagnosis(near, False, ok, failed, failed, ok)[0]
    assert "sign-in" in net.diagnosis(near, True, ok, ok, failed, ok)[0]
    title, detail, offer = net.diagnosis(near, False, (900, "ok"), ok, failed, ok)
    assert "900 ms" in title and "2 ms" in detail and not offer


def test_preset_previews_declines_and_roundtrips(tmp_path, monkeypatch, capsys):
    import kuwai_github_ssh as preset
    monkeypatch.setenv("HOME", str(tmp_path))
    config = tmp_path / ".ssh/config"
    monkeypatch.setattr("builtins.input", lambda _: "y")
    assert preset.change() == 0 and not config.parent.exists()
    assert preset.BLOCK.decode() in capsys.readouterr().out
    config.parent.mkdir()
    original = b"ConnectTimeout 10\nHost example.org\n    Port 2222\n"
    config.write_bytes(original)
    monkeypatch.setattr("builtins.input", lambda _: "yes")
    assert preset.change() == 0 and config.read_bytes() == preset.BLOCK + original
    assert config.stat().st_mode & 0o777 == 0o600
    assert preset.change() == 1
    for host, port, wait in (("example.org", 2222, 10), ("github.com", 443, 4)):
        out = subprocess.check_output(["ssh", "-F", config, "-G", host], env={"HOME": str(tmp_path)}, text=True)
        assert f"port {port}\n" in out and f"connecttimeout {wait}\n" in out
    assert preset.change(True) == 0 and config.read_bytes() == original
    config.write_bytes(preset.BLOCKS[1] + original)
    assert preset.change(True) == 0 and config.read_bytes() == original


def test_preset_refuses_links_and_intervening_edits(tmp_path, monkeypatch):
    import kuwai_github_ssh as preset
    monkeypatch.setenv("HOME", str(tmp_path))
    config = tmp_path / ".ssh/config"
    config.parent.mkdir()
    other = tmp_path / "other"
    other.write_text("private")
    config.symlink_to(other)
    monkeypatch.setattr("builtins.input", lambda _: "yes")
    assert preset.change() == 1 and other.read_text() == "private"
    config.unlink()
    config.write_bytes(preset.BLOCK.replace(b"443", b"444"))
    assert preset.change(True) == 1
    config.write_text("before")

    def edit(_):
        config.write_text("after")
        return "yes"

    monkeypatch.setattr("builtins.input", edit)
    assert preset.change() == 1 and config.read_text() == "after"

def test_handshake_reports_the_last_stage_reached(monkeypatch):
    monkeypatch.setattr(net, "look_up", lambda _: {"addresses": [], "ms": None})
    assert net.handshake("example.org") == (None, "dns")
    monkeypatch.setattr(net, "look_up", lambda _: {"addresses": ["127.0.0.1"], "ms": 8})
    calls = []

    def timeout(*args):
        calls.append(args)
        raise TimeoutError

    monkeypatch.setattr(net.socket, "create_connection", timeout)
    assert net.handshake("example.org") == (8, "tcp")
    assert len(calls) == 2
    monkeypatch.setattr(net.socket, "create_connection", lambda *args: socket.socket())
    monkeypatch.setattr(net.ssl, "create_default_context", timeout)
    assert net.handshake("example.org") == (8, "tls")
    for state, words in (("dns", "DNS"), ("tcp", "accept"), ("tls", "secure")):
        rows = list(net.judge(dict(GOOD, api=(8, state))))
        assert any(name == "github-api" and status == "warn" and words in text for name, status, text, _ in rows)
