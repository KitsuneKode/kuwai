import asyncio
import ipaddress
from pathlib import Path

import pytest

pytest.importorskip("h11")
pytest.importorskip("aiohttp")
pytest.importorskip("OpenSSL")

import kuwai_firewall as fw
import kuwai_phone as phone
import kuwai_receive as receive

AUTHORIZE, TRUSTED = fw.authorize, fw.trusted
LOCAL = ipaddress.ip_interface("192.168.11.8/24")
LINK = ("wlan0", LOCAL)
EXPECTED = (*LINK, "a" * 36, "Home; $(echo unsafe) <b>\u202e")
ANY = "0.0.0.0/0"
SUBNET = "192.168.11.0/24"
OWN = f"allow any 53317 {ANY} any {SUBNET} in_wlan0 comment=6b75776169"
BOTH = f"allow any 53317 {ANY} any {ANY} in"
PREFIX = ["/usr/bin/pkexec", "--disable-internal-agent"]
RULE = ["allow", "in", "on", "wlan0", "from", SUBNET, "to", "any", "port", "53317", "comment", "kuwai"]


def rules(*rows, version=4):
    body = "".join(f"### tuple ### {row}\n" for row in rows)
    path = fw.ETC / "ufw" / ("user.rules" if version == 4 else "user6.rules")
    path.write_text(f"*filter\n### RULES ###\n{body}### END RULES ###\nCOMMIT\n")


@pytest.fixture(autouse=True)
def system(tmp_path, monkeypatch):
    monkeypatch.setenv("XDG_STATE_HOME", str(tmp_path))
    monkeypatch.setattr(fw, "ETC", tmp_path)
    (tmp_path / "ufw").mkdir()
    (tmp_path / "default").mkdir()
    (tmp_path / "ufw/ufw.conf").write_text("ENABLED=yes\nLOGLEVEL=off\n")
    (tmp_path / "default/ufw").write_text('DEFAULT_INPUT_POLICY="DROP"\n')
    rules()
    rules(version=6)

    def query(*args):
        assert args == ("/usr/bin/systemctl", "is-active", "ufw.service")
        return "active"

    exists = Path.exists
    monkeypatch.setattr(Path, "exists", lambda path: str(path) != fw.FIREWALL and exists(path))
    monkeypatch.setattr(fw, "query", query)
    monkeypatch.setattr(fw, "authorize", lambda *_: pytest.fail("unexpected password request"))
    monkeypatch.setattr(fw, "trusted", lambda _: True)
    monkeypatch.setattr(fw, "links", lambda: [LINK])
    monkeypatch.setattr(fw, "network", lambda link: EXPECTED)
    monkeypatch.setattr(fw, "wifi", lambda expected: True)


@pytest.mark.parametrize("rows, blocked, append", [
    ([], True, True),
    ([BOTH], False, False),
    ([BOTH.replace("any 53317", "tcp 53317")], True, True),
    ([BOTH.replace("53317", "53000:53317")], False, False),
    ([BOTH.replace("53317", "80,443,53317,55000:56000")], False, False),
    ([BOTH.replace(" in", " Local%20Send - in")], False, False),
    ([BOTH.replace("allow", "limit")], False, False),
    ([BOTH.replace("allow", "reject"), BOTH], True, False),
    ([BOTH, BOTH.replace("allow", "deny")], False, False),
    ([BOTH.replace("any " + ANY, "any 192.168.12.0/24")], True, True),
    ([BOTH.replace(ANY, "192.168.11.9", 1)], True, True),
    ([BOTH.replace(ANY, str(LOCAL.ip), 1)], False, False),
    ([BOTH + "_wlan0"], False, False),
    ([BOTH + "_eth0"], True, True),
    ([BOTH.replace(" in", " out")], True, True),
    ([f"limit tcp 22 {ANY} any {ANY} in", f"allow udp 1714:1764 {ANY} any {ANY} in"], True, True),
])
def test_input(rows, blocked, append):
    rules(*rows)
    result = fw.inspect(*LINK)
    assert (result.blocked, result.append) == (blocked, append)


def test_ipv6_and_default(tmp_path):
    rules(BOTH.replace(ANY, "::/0"), version=6)
    assert fw.inspect(*LINK).blocked
    (tmp_path / "default/ufw").write_text("DEFAULT_INPUT_POLICY=ACCEPT")
    assert not fw.inspect(*LINK).blocked
    rules(BOTH.replace("allow", "deny"))
    assert fw.inspect(*LINK).blocked


@pytest.mark.parametrize("row", [
    "allow tcp", BOTH + "_wlan+", BOTH + " comment=oops", BOTH.replace("53317", "1:bad"),
    BOTH.replace("53317", "53318:1"), BOTH.replace("53317", "65536"), BOTH.replace("allow", "unknown"),
    BOTH.replace("any " + ANY, "1234 " + ANY), BOTH.replace("any " + ANY, "any 192.168.11.64/26"),
    BOTH.replace(ANY, "not-an-ip"), BOTH.replace(" in", " in_;evil"), BOTH.replace(" in", " in_"),
])
def test_uncertain(row):
    rules(row)
    assert fw.inspect(*LINK) is None


@pytest.mark.parametrize("bad", ["ufw/ufw.conf", "default/ufw", "ufw/user.rules", "ufw/user6.rules"])
def test_missing_or_truncated(tmp_path, bad):
    path = tmp_path / bad
    path.write_text("truncated")
    assert fw.inspect(*LINK) is None
    path.unlink()
    assert fw.inspect(*LINK) is None


def test_inactive(tmp_path, monkeypatch):
    monkeypatch.setattr(fw, "query", lambda *args: "inactive")
    assert fw.inspect(*LINK) is None
    monkeypatch.setattr(fw, "query", lambda *args: "active")
    (tmp_path / "ufw/ufw.conf").write_text("ENABLED=no")
    assert fw.inspect(*LINK) is None


@pytest.mark.parametrize("address", ["10.1.2.0/24", "10.1.2.255/24", "10.1.2.3/15", "10.1.2.3/31", "192.168.1.1/32", "8.8.8.8/24",
                                    "127.0.0.1/24", "100.64.1.3/24", "172.32.1.3/16", "fd00::2/24"])
def test_no_unsafe_scope(address, monkeypatch):
    link = ("wlan0", ipaddress.ip_interface(address), *EXPECTED[2:])
    monkeypatch.setattr(fw, "network", lambda _: link)
    assert not fw.offer(link, fw.inspect(*LINK))


def test_no_prompt_on_open_changed_or_untrusted_wifi(monkeypatch):
    policy = fw.inspect(*LINK)
    assert fw.offer(EXPECTED, policy) == SUBNET
    monkeypatch.setattr(fw, "wifi", lambda _: False)
    assert not fw.offer(EXPECTED, policy)
    assert asyncio.run(fw.change(EXPECTED, policy))[0] == "failed"
    monkeypatch.setattr(fw, "wifi", lambda _: True)
    monkeypatch.setattr(fw, "trusted", lambda path: path != fw.PKEXEC)
    assert not fw.offer(EXPECTED, policy)
    monkeypatch.setattr(fw, "trusted", lambda path: path != fw.ETC / "default/ufw")
    assert not fw.offer(EXPECTED, policy)
    monkeypatch.setattr(fw, "trusted", lambda _: True)
    monkeypatch.setattr(fw, "network", lambda _: (*LINK, "b" * 36, "different"))
    assert asyncio.run(fw.change(EXPECTED, policy))[0] == "failed"


def test_ufw_add_recheck_remove(monkeypatch):
    calls = []

    async def authorize(args):
        calls.append(args)
        rules(*([OWN] if "delete" not in args else []))
        return 0

    monkeypatch.setattr(fw, "authorize", authorize)
    assert not fw.removals()
    before = fw.inspect(*LINK)
    assert asyncio.run(fw.change(EXPECTED, before))[0] == "allowed"
    assert calls == [PREFIX + [fw.UFW] + RULE]
    target, = fw.removals()
    assert asyncio.run(fw.revoke(dict(target, subnet="10.0.0.0/16;echo"))) == "failed"
    assert asyncio.run(fw.revoke(target)) == "removed"
    assert calls[1:] == [PREFIX + [fw.UFW, "delete"] + RULE]
    assert not fw.removals()
    for row in [OWN.replace("6b75776169", "6162"), OWN.split(" comment")[0], OWN.replace("allow", "deny")]:
        rules(row)
        assert not fw.removals()
        assert asyncio.run(fw.change(EXPECTED, before))[0] == "failed"
    assert len(calls) == 2


@pytest.mark.parametrize("code, outcome", [(126, "cancelled"), (127, "failed"), (0, "failed")])
def test_no_false_success(monkeypatch, code, outcome):
    async def authorize(args):
        return code

    monkeypatch.setattr(fw, "authorize", authorize)
    result, current = asyncio.run(fw.change(EXPECTED, fw.inspect(*LINK)))
    assert result == outcome and current.blocked


def test_firewalld(tmp_path, monkeypatch):
    (tmp_path / "ufw/ufw.conf").unlink()
    monkeypatch.setattr(Path, "exists", lambda self: str(self) == fw.FIREWALL)
    current = []
    responses = {"--list-all-policies": "allow-host-ipv6 (active)", "--state": "running", "--get-zone-of-interface=wlan0": "home",
                 "--get-active-zones": "home\n  interfaces: wlan0",
                 "--list-all": "home (active)\n  target: default\n  ports: 80/tcp\n  services: ssh",
                 "--info-service=ssh": "ssh\n  ports: 22/tcp"}

    def query(program, *args):
        if program == "/usr/bin/systemctl":
            assert args == ("is-active", "firewalld.service")
            return "active"
        assert program == "/usr/bin/firewall-cmd"
        if args[-1] == "--list-rich-rules":
            return "\n".join(current)
        return responses[args[-1]]

    async def authorize(args):
        assert args[:4] == PREFIX + [fw.FIREWALL, "--zone=home"]
        verb = "remove" if current else "add"
        assert args[4:] == [f'--{verb}-rich-rule=rule priority="27511" family="ipv4" source address="{SUBNET}" '
                            f'port port="53317" protocol="{kind}" accept' for kind in ("tcp", "udp")]
        current[:] = [] if current else [a.split("=", 1)[1] for a in args[4:]]
        return 0

    monkeypatch.setattr(fw, "query", query)
    monkeypatch.setattr(fw, "authorize", authorize)
    responses["--list-all-policies"] = "custom (active)"
    assert not fw.inspect(*LINK).blocked
    responses["--list-all-policies"] = ""
    policy = fw.inspect(*LINK)
    assert policy.blocked and policy.append
    assert asyncio.run(fw.change(EXPECTED, policy))[0] == "allowed"
    assert len(current) == 2
    assert asyncio.run(fw.revoke(fw.removals()[0])) == "removed"
    assert not current
    current.append(fw.rich(SUBNET, "tcp"))
    assert not fw.removals() and not fw.inspect(*LINK).append
    current.clear()
    responses["--info-service=ssh"] = "LocalSend\n  ports: 53317/tcp 53317/udp"
    assert not fw.inspect(*LINK).blocked
    responses["--get-zone-of-interface=wlan0"] = "home; touch /tmp/no"
    assert fw.inspect(*LINK) is None


def test_discovery_retries_with_same_pin(monkeypatch):
    attempts, events = [], []

    async def discover(local, pin):
        attempts.append((local, pin))
        if len(attempts) == 1:
            raise phone.Stop("identity")
        return "192.168.11.4"

    async def authorize(args):
        rules(OWN)
        return 0

    async def answer():
        return {"action": "firewall" if len(events) == 1 else "find"}

    monkeypatch.setattr(fw, "authorize", authorize)
    monkeypatch.setattr(receive, "discover", discover)
    monkeypatch.setattr(receive, "emit", lambda state, **data: events.append((state, data["permission"])))
    assert asyncio.run(receive.find_phone(LOCAL, "pin", EXPECTED, answer)) == "192.168.11.4"
    assert events == [("blocked", ""), ("blocked", "asking"), ("finding", "allowed")]
    assert attempts == [(LOCAL, "pin")] * 2


def test_receiving_survives_cancel_then_approval(tmp_path, monkeypatch):
    events = []

    async def authorize(args):
        if len(events) == 2:
            return 126
        rules(OWN)
        return 0

    async def answer():
        return {"action": "firewall"}

    async def scenario():
        receiver = receive.Receiver(ipaddress.ip_interface("127.0.0.1/24"), tmp_path, answer)
        def capture(state, **data):
            assert state == "listening"
            events.append((data["permission"], data["firewall"], receiver.port))
            if data["permission"] == "allowed":
                receiver.done.set_result({"state": "refused"})
        monkeypatch.setattr(receive, "emit", capture)
        await asyncio.wait_for(receiver.serve(0, False, EXPECTED), 5)

    monkeypatch.setattr(fw, "authorize", authorize)
    asyncio.run(scenario())
    assert [(a, b) for a, b, _ in events] == [("", True), ("asking", True), ("cancelled", True), ("asking", True), ("allowed", False)]
    assert len(set(port for _, _, port in events)) == 1


def test_password_process_is_fixed(monkeypatch):
    calls = []

    class StandIn:
        returncode = 126

        async def wait(self):
            return self.returncode

    async def spawn(*args, **kwargs):
        calls.append((list(args), kwargs))
        return StandIn()

    monkeypatch.setattr(asyncio, "create_subprocess_exec", spawn)
    args = fw.command(EXPECTED, fw.inspect(*LINK), False)
    assert asyncio.run(AUTHORIZE(args)) == 126
    assert calls == [(PREFIX + [fw.UFW] + RULE, dict(cwd="/", stdin=asyncio.subprocess.DEVNULL,
                     stdout=asyncio.subprocess.DEVNULL, stderr=asyncio.subprocess.DEVNULL,
                     env={"PATH": "/usr/bin", "LC_ALL": "C"}))]


def test_device_and_label_are_untrusted(monkeypatch):
    monkeypatch.setattr(phone, "links", lambda: [LINK])
    monkeypatch.setattr(phone.shutil, "which", lambda _: True)
    monkeypatch.setattr(phone, "cli", lambda *args: EXPECTED[2] + "\n" + EXPECTED[3])
    assert phone.network(LINK)[3] == EXPECTED[3].replace("\u202e", "")
    for device in ("--help", "../wlan0", "wlan0;echo", "wlan0+", "wlan0\n"):
        assert fw.inspect(device, LOCAL) is None


def test_root_check_rejects_a_user_tree(tmp_path):
    program = tmp_path / "ufw"
    program.touch(mode=0o755)
    assert not TRUSTED(program)
    link = tmp_path / "alias"
    link.symlink_to(program)
    assert not TRUSTED(link)
