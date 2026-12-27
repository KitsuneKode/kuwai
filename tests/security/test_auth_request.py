import importlib.util
import os
from pathlib import Path
from types import SimpleNamespace
import sys

import pytest

BASE = Path(__file__).resolve().parents[2] / "shell-auth"


def load(name):
    spec = importlib.util.spec_from_file_location(name, BASE / (name + ".py"))
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


r = load("request")


@pytest.mark.parametrize(("role", "args", "op"), [
    ("upgrade", ["install=a,b,c,d"], "install"),
    ("upgrade", ["add=mesa"], "add"),
    ("upgrade", ["remove=mesa"], "remove"),
    ("upgrade", ["deps=mesa"], "deps"),
    ("upgrade", ["upgrade=4:" + "a" * 64, "hold=x", "clean-cache=2"], "multiple"),
    ("upgrade", ["upgrade=4:" + "a" * 64], "upgrade"),
    ("repo", ["repo=test", "server=https://example.org/$repo", "key=" + "F" * 40], "repo"),
    ("pacnew", ["pacnew"], "pacnew"),
    ("cache", ["clean-cache=0"], "clean-cache"),
    ("undo", ["undo=2:" + "a" * 64, "fetch=2"], "undo"),
])
def test_named_only_with_scoped_protected_program(monkeypatch, role, args, op):
    monkeypatch.setattr(r, "protected", lambda _: True)
    assert r.update(r.UPDATE + role, r.OPS + role, args)["operation"] == op
    assert r.update(r.EXEC, r.HELPER, args)["operation"] == op
    assert not r.update(r.UPDATE + role, "/tmp/" + role, args)
    assert not r.update(r.UPDATE + role, r.OPS + role, args + ["--other"])
    monkeypatch.setattr(r, "protected", lambda _: False)
    assert not r.update(r.UPDATE + role, r.OPS + role, args)


def test_rejects_ambiguous_or_unrelated_args(monkeypatch):
    monkeypatch.setattr(r, "protected", lambda _: True)
    for args in [[], ["upgrade"], ["install=bad name"], ["repo=bad"], ["hold=x"], ["install=x", "install=y"],
                 ["undo=mesa"], ["pacnew", "fetch=1"], ["upgrade=1:" + "a" * 64, "security=x"], ["add=x\n"]]:
        assert not r.update(r.EXEC, r.HELPER, args)
    assert not r.update(r.UPDATE + "cache", r.OPS + "cache", ["install=evil"])


def process(path, parent, start, exe):
    path.mkdir()
    (path / "stat").write_text(f"1 (weird ) name) S {parent} " + "0 " * 17 + str(start))
    (path / "exe").symlink_to(exe)


def test_snapshot_rejects_reuse_missing_requester_and_unprivileged_caller(tmp_path, monkeypatch):
    facts = {"polkit.subject-pid": "4", "polkit.caller-pid": "5"}
    d = SimpleNamespace(lookup=facts.get)
    process(tmp_path / "3", 1, 100, "/usr/bin/kitty")
    process(tmp_path / "4", 3, 101, "/usr/bin/zsh")
    process(tmp_path / "5", 4, 102, "/usr/bin/pkexec")
    raw = ["pkexec", r.HELPER, "install=a,b,c,d"]
    (tmp_path / "5/cmdline").write_bytes(("\0".join(raw) + "\0").encode())
    status = tmp_path / "5/status"
    status.write_text("Uid: 1000 1000 1000 1000\n")
    monkeypatch.setattr(r, "protected", lambda _: True)
    assert "argv" not in r.inspect_request(r.EXEC, d, tmp_path)
    status.write_text("Uid: 1000 0 0 0\n")
    info = r.inspect_request(r.EXEC, d, tmp_path)
    assert info["parent"] == "/usr/bin/kitty" and info["count"] == 4 and info["argv"] == raw
    (tmp_path / "5/cmdline").write_bytes(b'pkexec\0-u\0guest\0/tmp/a b\0\n"\0\0')
    info = r.inspect_request(r.EXEC, d, tmp_path)
    assert info["user"] == "guest" and info["argv"][-2:] == ['\n"', ''] and "operation" not in info
    before = r.identity
    reads = iter([(3, 101), (3, 300)])
    monkeypatch.setattr(r, "identity", lambda p: next(reads) if p.name == "4" else before(p))
    assert r.inspect_request(r.EXEC, d, tmp_path)["gone"]
    facts["polkit.subject-pid"] = "8"
    assert r.inspect_request(r.EXEC, d, tmp_path)["gone"]


def test_listener_queue_cancellation_and_challenge_binding(monkeypatch):
    pytest.importorskip("gi")
    monkeypatch.setitem(sys.modules, "request", r)
    module = load("listener")
    events = []
    replies = []
    results = []

    class Session:
        def connect(self, *_):
            pass

        def initiate(self):
            pass

        def response(self, value):
            replies.append(len(value))

        def cancel(self):
            pass

    monkeypatch.setattr(module, "PolkitAgent", SimpleNamespace(Session=SimpleNamespace(new=lambda *_: Session())))
    monkeypatch.setattr(module, "emit", lambda kind, **kwargs: events.append(kind))
    listener = module.Listener()
    context = module.GLib.MainContext.default()

    def drain():
        while context.pending():
            context.iteration(False)

    def complete(obj, result, *_):
        try:
            results.append(obj.initiate_authentication_finish(result))
        except module.GLib.Error as exc:
            results.append(exc.matches(module.Polkit.error_quark(), module.Polkit.Error.CANCELLED) and "cancelled")

    def ask():
        token = module.Gio.Cancellable.new()
        listener.initiate_authentication(r.EXEC, "", "", module.Polkit.Details.new(), "synthetic",
            [module.Polkit.UnixUser.new(os.getuid())], token,
            complete, None)
        drain()
        return token

    ask()
    second = ask()
    assert events == ["begin", "queue"]
    listener.prompt(listener.session, "Password", False)
    first = listener.serial
    listener.answer(dict(serial=first, reply="x"))
    listener.answer(dict(serial=first, reply="x"))
    listener.completed(listener.session, False)
    listener.prompt(listener.session, "Password", False)
    listener.answer(dict(serial=first, reply="x"))
    assert replies == [1]
    listener.completed(listener.session, True)
    drain()
    assert results == [True] and events[-2:] == ["success", "begin"]
    second.cancel()
    drain()
    assert results == [True, "cancelled"]
    assert not listener.queue and listener.session is None and events[-1] == "cancel"
    ask()
    ticket = listener.current
    listener.prompt(listener.session, "Password", False)
    listener.answer({"cancel": ticket})
    ask()
    listener.answer({"cancel": ticket})
    assert len(listener.queue) == 1
    listener.answer({"cancel": listener.current})
    drain()
    assert not listener.queue
    import subprocess
    with subprocess.Popen(["/usr/bin/sleep", "10"], env={}) as child:
        try:
            monkeypatch.setattr(module, "inspect_request", lambda *_: {"pid": child.pid, "start": r.identity(Path("/proc") / str(child.pid))[1]})
            ask()
            assert listener.queue[0]["watch"]
        finally:
            child.terminate()
            child.wait()
    drain()
    assert not listener.queue and events[-1] == "cancel"


def test_firewall_only_exact_local_rules(monkeypatch):
    monkeypatch.setattr(r, "protected", lambda _: True)
    ufw = "allow in on wlan0 from 192.168.1.0/24 to any port 53317 comment kuwai".split()
    assert r.firewall("/usr/bin/ufw", ufw) == "allow"
    assert r.firewall("/usr/bin/ufw", ["delete", *ufw]) == "remove"
    assert not r.firewall("/usr/bin/ufw", [*ufw, "--help"])
    assert not r.firewall("/usr/bin/ufw", [*ufw[:5], "0.0.0.0/0", *ufw[6:]])
    cmd = "/usr/bin/firewall-cmd"
    rule = '--add-rich-rule=rule priority="27511" family="ipv4" source address="10.0.0.0/24" port port="53317" protocol="tcp" accept'
    assert r.firewall(cmd, ["--zone=home", rule]) == "allow"
    assert not r.firewall(cmd, ["--zone=home", rule, "--permanent"])
    assert not r.firewall(cmd, ["--zone=home", rule.replace("53317", "22")])


def test_service_names_come_from_polkit_not_the_command_line(tmp_path, monkeypatch):
    process(tmp_path / "6", 1, 2, "/usr/bin/systemctl")
    (tmp_path / "6/cmdline").write_bytes(b"systemctl\x00restart\x00bluetooth.service\x00")
    d = SimpleNamespace(lookup={"polkit.subject-pid": "6"}.get)
    monkeypatch.setattr(r, "known", lambda *_: False)
    assert not r.inspect_request(r.SERVICES, d, tmp_path)["unit"]
    monkeypatch.setattr(r, "known", lambda *_: True)
    info = r.inspect_request(r.SERVICES, d, tmp_path)
    assert not info["unit"] and not info["verb"]
    assert info["argv"] == ["systemctl", "restart", "bluetooth.service"]
    d.lookup = {"polkit.subject-pid": "6", "unit": "cups.service", "verb": "stop"}.get
    assert r.inspect_request(r.SERVICES, d, tmp_path)["unit"] == "cups.service"
