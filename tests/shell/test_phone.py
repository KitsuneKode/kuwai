import asyncio
from contextlib import ExitStack
import hashlib
import io
import ipaddress
import os
from pathlib import Path
import ssl
import sys

import pytest

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "lib"))
import kuwai_phone as phone

LOCAL = ipaddress.ip_interface("127.0.0.1/8")


@pytest.mark.parametrize("name", ["", ".", "..", ".hidden", "../file", "/etc/x", "a\\b", "a\x00", "a\u202eb",
                                 "bad\n", "a.desktop", "full／width", "x" * 181, "a.url", "x:", None])
def test_hostile_name(name):
    with pytest.raises(phone.Stop):
        phone.clean(name)


def test_limits_and_peer():
    for size in [-1, 0, True, 2 ** 53, "1", None]:
        with pytest.raises(phone.Stop):
            phone.size_check(size)
    local = ipaddress.ip_interface("192.168.2.4/24")
    for peer in ["192.168.2.4", "192.168.2.255", "192.168.2.0", "10.0.0.1", "127.0.0.1", "::1", "x.local"]:
        with pytest.raises(phone.Stop):
            phone.peer_ip(peer, local)
    assert phone.peer_ip("192.168.2.6", local) == "192.168.2.6"


def test_outgoing(tmp_path):
    a, b = tmp_path / "photo.jpg", tmp_path / "歌.png"
    a.write_bytes(b"image")
    b.write_bytes(b"picture")
    link = tmp_path / "alias"
    link.symlink_to(a)
    (tmp_path / "sub").symlink_to(tmp_path)
    pipe = tmp_path / "pipe"
    os.mkfifo(pipe)
    with ExitStack() as stack:
        for path in [pipe, link, tmp_path, tmp_path / "sub" / "photo.jpg", tmp_path / ".." / "x"]:
            with pytest.raises((phone.Stop, OSError)):
                phone.payload(dict(paths=[str(path)]), stack)
        for job in [dict(paths=[str(a)] * 201), dict(text="ø" * 40000), dict(text="a", paths=[str(a)])]:
            with pytest.raises(phone.Stop):
                phone.payload(job, stack)
        parts = phone.payload(dict(paths=[str(a), str(b)]), stack)
        assert [(name, size, src.read()) for name, size, src in parts] == [
            ("photo.jpg", 5, b"image"), ("歌.png", 7, b"picture")]
        assert phone.payload(dict(text="/etc/passwd"), stack)[0][2].read() == b"/etc/passwd"
        assert phone.size_check(2 ** 31) == 2 ** 31


def test_newest(tmp_path, monkeypatch):
    monkeypatch.setenv("XDG_PICTURES_DIR", str(tmp_path))
    folder = tmp_path / "Screenshots"
    folder.mkdir()
    with pytest.raises(phone.Stop):
        phone.newest()
    (folder / "old.png").touch()
    os.utime(folder / "old.png", (1, 1))
    (folder / "new.png").touch()
    (folder / "link.png").symlink_to(folder / "new.png")
    assert phone.newest() == str(folder / "new.png")


class Stream:
    def __init__(self, block):
        self.block = block

    async def iter_chunked(self, size):
        yield self.block


def test_save_never_overwrites(tmp_path):
    folder = tmp_path / "Inbox"
    folder.mkdir(mode=0o700)
    dest = tmp_path / "existing"
    dest.write_text("safe")
    (folder / "x").symlink_to(dest)
    for block in [b"x", b"extra"]:
        with pytest.raises(phone.Stop):
            asyncio.run(phone.save(Stream(block), folder, "x", 2))
    assert len(list(folder.iterdir())) == 1
    path = Path(asyncio.run(phone.save(Stream(b"ok"), folder, "x", 2)))
    assert path.name == "1-x" and path.read_bytes() == b"ok" and dest.read_text() == "safe"
    assert path.stat().st_mode & 0o777 == 0o600
    (tmp_path / "alias").symlink_to(folder)
    with pytest.raises((OSError, phone.Stop)):
        asyncio.run(phone.save(Stream(b"ok"), tmp_path / "alias", "bad", 2))


@pytest.mark.parametrize("outgoing,consent", [(True, True), (False, True), (False, False)])
def test_one_time_https(tmp_path, monkeypatch, outgoing, consent):
    aiohttp = pytest.importorskip("aiohttp")
    events = []
    monkeypatch.setattr(phone, "emit", lambda state, **kw: events.append(dict(state=state, **kw)))

    async def scenario():
        async def answer():
            assert events[-1]["state"] == ("allow" if outgoing else "ask")
            assert not (tmp_path / "in").exists()
            return dict(action="accept" if consent else "refuse")

        data = os.urandom(phone.BLOCK * 2 + 1)
        source = ("photo.png", len(data), io.BytesIO(data)) if outgoing else None
        share = phone.Nearby(LOCAL, source, answer, tmp_path / "in")
        server = asyncio.create_task(share.serve())
        await asyncio.sleep(0)
        while not events and not server.done():
            await asyncio.sleep(.01)
        if server.done():
            await server
        assert events[0]["qr"].startswith("data:image/png")
        tls = aiohttp.Fingerprint(bytes.fromhex(events[0]["fingerprint"]))
        origin = "https://" + share.host
        async with aiohttp.ClientSession(origin, connector=aiohttp.TCPConnector(ssl=tls)) as client:
            assert "RECEIVE_MODE" not in await (await client.get("/")).text()
            assert (await client.post("/offer")).status == 403
            headers = {"X-Invitation": share.token, "Origin": origin}
            assert (await client.post("/file", headers=headers)).status == 403
            response = await client.post("/offer", headers=headers, json=dict(name="photo.png", size=len(data), sender="Sam"))
            if consent:
                ticket = (await response.json())["ticket"]
                assert (await client.post("/offer", headers=headers)).status == 403
                headers["X-Invitation"] = ticket
                response = await client.post("/file", headers=headers, data=None if outgoing else data)
                assert response.status == 200
                if outgoing:
                    assert await response.read() == data
                else:
                    assert (tmp_path / "in/photo.png").read_bytes() == data
                assert events[-1]["count"] == len(data)
                assert not share.ticket and not share.token
            else:
                assert response.status == 403
                assert not (tmp_path / "in").exists()
        assert (await server)["state"] == ("done" if consent else "refused")

    asyncio.run(asyncio.wait_for(scenario(), 10))


def test_pinned_localsend(monkeypatch):
    aiohttp = pytest.importorskip("aiohttp")
    from aiohttp import web
    received = []

    async def prepare(request):
        meta = await request.json()
        cert = request.transport.get_extra_info("ssl_object").getpeercert(binary_form=True)
        assert hashlib.sha256(cert).hexdigest().upper() == meta["info"]["fingerprint"]
        fid, = meta["files"]
        assert meta["files"][fid]["size"] == 5
        if request.query.get("pin") != "123456":
            return web.Response(status=401)
        return web.json_response({"sessionId": "123", "files": {fid: "ticket"}})

    async def upload(request):
        assert request.query["token"] == "ticket" and request.query["sessionId"] == "123"
        received.append(await request.read())
        return web.Response()

    async def answer():
        return {"pin": "123456"}

    async def scenario():
        ip = str(LOCAL.ip)
        ctx, pin = phone.certificate(ip)
        old = phone.certificate
        def client_identity(ip, client=False):
            def trust(server, cert, key):
                ctx.load_verify_locations(cafile=str(cert))
                return original_load(server, cert, key)

            original_load = ssl.SSLContext.load_cert_chain
            with monkeypatch.context() as patch:
                patch.setattr(ssl.SSLContext, "load_cert_chain", trust)
                return old(ip, client=client)

        monkeypatch.setattr(phone, "certificate", client_identity)
        ctx.verify_mode = ssl.CERT_REQUIRED
        app = web.Application()
        app.router.add_post(phone.API + "prepare-upload", prepare)
        app.router.add_post(phone.API + "upload", upload)
        runner = web.AppRunner(app)
        await runner.setup()
        try:
            await web.TCPSite(runner, ip, 0, ssl_context=ctx).start()
            port = runner.addresses[0][1]
            assert await phone.identify(ip, port, local_addr=(ip, 0)) == pin
            source = ("test.txt", 5, io.BytesIO(b"hello"))
            with pytest.raises(aiohttp.ServerFingerprintMismatch):
                await phone.send_phone(source, ip, "ff" * 32, answer, port)
            assert received == []
            assert await phone.send_phone(source, ip, pin, answer, port, local_addr=(ip, 0)) == {"state": "done"}
            assert received == [b"hello"]
        finally:
            await runner.cleanup()
    asyncio.run(asyncio.wait_for(scenario(), 10))


def test_network_must_be_trusted_and_unchanged(monkeypatch):
    expected = ("test", LOCAL, "one", "LAN")
    monkeypatch.setattr(phone, "links", lambda: [expected[:2]])
    events = []
    monkeypatch.setattr(phone, "emit", lambda state, **fields: events.append(state))
    monkeypatch.setattr(phone, "transfer", lambda *a: pytest.fail("transfer started without trust"))

    async def refuse():
        return {"action": "cancel"}

    async def change():
        monkeypatch.setattr(phone, "network", lambda link: ("test", LOCAL, "two", "LAN"))
        return {"action": "trust"}

    for answer in [refuse, change]:
        monkeypatch.setattr(phone, "network", lambda link: expected)
        with pytest.raises(phone.Stop, match="network"):
            asyncio.run(phone.run({"mode": "receive"}, answer))
    assert events == ["trust", "trust"]


def test_kde_single_paired_device_and_plugin_consent(monkeypatch):
    commands = []
    devices = ["abc"]
    plugin = "kdeconnect_notifications"
    active = False

    def cli(*args):
        nonlocal active
        commands.append(args)
        if "-a" in args:
            return "\n".join(devices)
        if args[-1] == "supportedPlugins":
            return '{"data":["kdeconnect_notifications","kdeconnect_runcommand"]}'
        if args[-1] == "name":
            return '{"data":"Phone"}'
        if args[-1] == "charge":
            return "i 88"
        if "isPluginEnabled" in args:
            return "b true" if active else "b false"
        if "setPluginEnabled" in args:
            assert args[-2:] == (plugin, "true")
            active = True
        return ""

    monkeypatch.setattr(phone, "cli", cli)
    assert phone.kde("battery")["level"] == 88
    assert phone.kde("ring") == {"state": "requested"}
    assert commands[-1][-2:] == ("abc", "--ring")
    phone.kde("clipboard")
    assert commands[-1][-2:] == ("abc", "--send-clipboard")

    async def invalid():
        return {"action": "kdeconnect_runcommand"}

    async def allow():
        assert not active
        return {"action": plugin}

    with pytest.raises(phone.Stop):
        asyncio.run(phone.plugins(invalid))
    assert asyncio.run(phone.plugins(allow))["enabled"]
    devices.append("other")
    with pytest.raises(phone.Stop):
        phone.kde("clipboard")
    assert commands[-1] == ("kdeconnect-cli", "-a", "--id-only")


def test_cancel_and_partial_transfer_leave_nothing(tmp_path):
    class Slow:
        async def iter_chunked(self, count):
            yield b"x"
            await asyncio.sleep(30)

    async def scenario():
        task = asyncio.create_task(phone.save(Slow(), tmp_path / "Inbox", "photo.png", 20))
        await asyncio.sleep(0)
        task.cancel()
        with pytest.raises(asyncio.CancelledError):
            await task

    asyncio.run(scenario())
    assert list((tmp_path / "Inbox").iterdir()) == []


def test_invitation_expires_and_closes_listener(tmp_path, monkeypatch):
    pytest.importorskip("aiohttp")
    monkeypatch.setattr(phone, "emit", lambda *args, **kwargs: None)

    async def scenario():
        share = phone.Nearby(LOCAL, None, None, tmp_path)
        task = asyncio.create_task(share.serve())
        while not hasattr(share, "host"):
            if task.done():
                await task
            await asyncio.sleep(.01)
        with pytest.raises(TimeoutError):
            await asyncio.wait_for(task, .02)
        with pytest.raises(OSError):
            await asyncio.open_connection("127.0.0.1", int(share.host.split(":")[1]))

    asyncio.run(asyncio.wait_for(scenario(), 7))


def test_select_private_link_then_trust(monkeypatch):
    first, second = ("ethernet", LOCAL), ("wifi", ipaddress.ip_interface("10.42.0.1/24"))
    available = [first, second]
    events = []
    monkeypatch.setattr(phone, "networks", lambda: iter(available))
    monkeypatch.setattr(phone.shutil, "which", lambda _: None)
    monkeypatch.setattr(phone, "emit", lambda state, **fields: events.append((state, fields)))

    async def deliver(job, source, local, answer):
        assert local == second[1]
        assert [item["position"] for _, item in events] == [1, 2]
        return {"state": "done"}

    monkeypatch.setattr(phone, "transfer", deliver)

    async def choose():
        return {"action": "next" if len(events) == 1 else "trust"}

    assert asyncio.run(phone.run({"mode": "receive"}, choose)) == {"state": "done"}
    assert [e for e, _ in events] == ["trust", "trust"]
    assert all(item["connections"] == 2 for _, item in events)
    events.clear()

    async def drop():
        if len(events) == 2:
            available.pop()
        return await choose()

    with pytest.raises(phone.Stop, match="network"):
        asyncio.run(phone.run({"mode": "receive"}, drop))
    with pytest.raises(phone.Stop, match="network"):
        phone.network(second)
