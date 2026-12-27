import asyncio
import hashlib
import ipaddress
import os
from pathlib import Path

import pytest

import kuwai_phone as phone

aiohttp = pytest.importorskip("aiohttp")
pytest.importorskip("h11")
pytest.importorskip("OpenSSL")
from kuwai_receive import Receiver

LOCAL = ipaddress.ip_interface("127.0.0.1/8")
API = "/api/localsend/v2/"


def offer(data=b"hello", name="from-phone.png", **extra):
    item = dict(id="1", fileName=name, size=len(data), fileType="image/png", **extra)
    return dict(info=dict(alias="Phone", version="2.1", protocol="https", fingerprint="untrusted"), files={"1": item})


def params(reply, fid="1"):
    return dict(sessionId=reply["sessionId"], fileId=fid, token=reply["files"][fid])


async def connect(receiver, ip="127.0.0.2", identity=None):
    while not hasattr(receiver, "info"):
        await asyncio.sleep(.005)
    pin = bytes.fromhex(receiver.info["fingerprint"])
    tls = aiohttp.TCPConnector(local_addr=(ip, 0), ssl=aiohttp.Fingerprint(pin))
    return aiohttp.ClientSession(f"https://127.0.0.1:{receiver.port}", connector=tls)


def exercise(tmp_path, monkeypatch, run, accept=True, auto=False):
    events = []
    monkeypatch.setattr(phone, "emit", lambda state, **kw: events.append(dict(state=state, **kw)))
    monkeypatch.setattr("kuwai_receive.emit", phone.emit)

    async def answer():
        assert events[-1]["state"] == "ask" and events[-1]["sender"] == "Phone"
        assert events[-1]["total"] > 0 and events[-1]["countFiles"] >= 1
        return dict(action="accept" if accept else "refuse", offer=events[-1]["offer"])

    async def scenario():
        ctx, pin = phone.certificate("127.0.0.2", client=True)
        receiver = Receiver(LOCAL, tmp_path / "in", answer, [pin] if auto else [])
        task = asyncio.create_task(receiver.serve(0, False))
        try:
            async with await connect(receiver) as client:
                async def post(path, **kwargs):
                    kwargs.setdefault("ssl", ctx)
                    return await client.post(API + path, allow_redirects=False, **kwargs)
                await run(post, task, receiver, events)
        finally:
            task.cancel()
            await asyncio.gather(task, return_exceptions=True)
        with pytest.raises(OSError):
            await asyncio.open_connection("127.0.0.1", receiver.port)

    asyncio.run(asyncio.wait_for(scenario(), 18))


@pytest.mark.parametrize("auto", [False, True])
def test_phone_upload(tmp_path, monkeypatch, auto):
    async def run(post, task, receiver, events):
        assert (await post("register", json=offer()["info"])).status == 200
        assert (await post("upload", data=b"hello")).status == 403
        reply = await (await post("prepare-upload", json=offer())).json()
        assert any(e["state"] == "ask" for e in events) is not auto
        assert (await post("prepare-upload", json=offer())).status == 409
        credentials = params(reply)
        assert (await post("upload", params=dict(credentials, token="wrong"), data=b"hello")).status == 403
        other, _ = phone.certificate("127.0.0.2", client=True)
        assert (await post("upload", params=credentials, ssl=other, data=b"hello")).status == 403
        assert (await post("upload", params=credentials, data=b"hello")).status == 200
        result = await task
        assert Path(result["path"]).read_bytes() == b"hello"
    exercise(tmp_path, monkeypatch, run, auto=auto)


def test_reject_spoof_and_unsafe(tmp_path, monkeypatch):
    async def run(post, task, receiver, events):
        for name in ("../x", "bad\u202eexe", ".ssh", "a/b", "a\x00"):
            assert (await post("prepare-upload", json=offer(name=name))).status == 400
        assert (await post("prepare-upload", data=b"{" * 300000)).status == 400
        doc = offer()
        doc["info"]["fingerprint"] = receiver.trusted[0]
        other, _ = phone.certificate("127.0.0.2", client=True)
        assert (await post("prepare-upload", ssl=other, json=doc)).status == 403
        assert not task.done() and events[-1]["state"] == "listening"
        assert not receiver.folder.exists()
    exercise(tmp_path, monkeypatch, run, accept=False, auto=True)


@pytest.mark.parametrize("how", ["phone", "desktop", "cut", "checksum"])
def test_interrupted(tmp_path, monkeypatch, how):
    async def run(post, task, receiver, events):
        reply = await (await post("prepare-upload", json=offer(sha256="0" * 64))).json()
        async def partial():
            yield b"hi"
            if how == "checksum":
                yield b"llo"
            elif how != "cut":
                await asyncio.sleep(10)
        transfer = asyncio.create_task(post("upload", params=params(reply), data=partial()))
        try:
            if how in ("desktop", "phone"):
                while not receiver.active:
                    await asyncio.sleep(.01)
                if how == "phone":
                    assert (await post("cancel", params={"sessionId": reply["sessionId"]})).status == 200
                    assert (await task)["state"] == "refused"
                else:
                    task.cancel()
                    with pytest.raises(asyncio.CancelledError):
                        await asyncio.wait_for(task, 1)
            else:
                assert (await transfer).status == (422 if how == "checksum" else 400)
                with pytest.raises(phone.Stop):
                    await task
        finally:
            transfer.cancel()
            await asyncio.gather(transfer, return_exceptions=True)
        assert not list(receiver.folder.glob("*"))
    exercise(tmp_path, monkeypatch, run)


def test_opt_in_requires_exact_wifi_profile(tmp_path, monkeypatch):
    monkeypatch.setenv("XDG_STATE_HOME", str(tmp_path))
    chosen = ("wifi", LOCAL, "a" * 36, "Home")
    monkeypatch.setattr(phone, "links", lambda: [chosen[:2]])
    monkeypatch.setattr(phone, "network", lambda _: chosen)
    monkeypatch.setattr(phone, "wifi", lambda _: True)
    monkeypatch.setattr(phone, "emit", lambda *a, **kw: None)
    started = []

    async def run(job, *args):
        started.append(job["mode"])
        return {"state": "done"}

    async def opt_in():
        return {"action": "always"}

    monkeypatch.setattr(phone, "transfer", run)
    asyncio.run(phone.run({"mode": "ready"}, None))
    assert started == []
    asyncio.run(phone.run({"mode": "receive"}, opt_in))
    asyncio.run(phone.run({"mode": "ready"}, None))
    assert started == ["receive", "ready"]
    monkeypatch.setattr(phone, "network", lambda _: ("wifi", LOCAL, "b" * 36, "Home"))
    asyncio.run(phone.run({"mode": "ready"}, None))
    assert started == ["receive", "ready"]
    asyncio.run(phone.run({"mode": "disable"}, None))
    assert phone.enabled_wifi() == []


def test_batch(tmp_path, monkeypatch):
    async def run(post, task, receiver, events):
        body = offer()
        body["files"] = {str(i): dict(id=str(i), fileName=f"shot-{i}.jpg", size=5, fileType="image/jpeg") for i in range(200)}
        reply = await (await post("prepare-upload", json=body)).json()
        for i in range(0, 200, 4):
            replies = await asyncio.gather(*(post("upload", data=b"hello", params=params(reply, str(j))) for j in range(i, i + 4)))
            assert all(response.status == 200 for response in replies)
        assert (await task)["countFiles"] == 200
        assert all((receiver.folder / f"shot-{i}.jpg").read_bytes() == b"hello" for i in range(200))
        assert events[-1]["count"] == events[-1]["total"] == 1000
    exercise(tmp_path, monkeypatch, run)


def test_no_room(tmp_path, monkeypatch):
    async def run(post, task, receiver, events):
        body = offer()
        body["files"]["1"]["size"] = 2 ** 53 - 1
        assert (await post("prepare-upload", json=body)).status == 507
        with pytest.raises(phone.Stop, match="space"):
            await task
        assert not receiver.folder.exists()
    exercise(tmp_path, monkeypatch, run)


@pytest.mark.parametrize("mode", ["batch", "decline", "cut", "cancel", "text"])
def test_outbound_peer(mode, monkeypatch):
    import io
    from aiohttp import web
    monkeypatch.setattr(phone, "emit", lambda *args, **kw: None)

    async def scenario():
        received, keys = {}, {}
        started, cancelled = asyncio.Event(), asyncio.Event()

        async def prepare(req):
            files = (await req.json())["files"]
            if mode == "decline":
                return web.Response(status=403)
            if mode == "text":
                item, = files.values()
                assert item["preview"] == "hi" and item["fileType"] == "text/plain" and item["size"] == 2
                return web.Response(status=204)
            for fid, entry in files.items():
                keys[fid] = entry["fileName"]
            return web.json_response({"sessionId": "test", "files": keys})

        async def upload(req):
            assert req.query["sessionId"] == "test" and keys[req.query["fileId"]] == req.query["token"]
            if mode == "cut":
                req.transport.abort()
                return web.Response()
            if mode == "cancel":
                await req.content.read(1)
                started.set()
                await cancelled.wait()
                return web.Response(status=403)
            received[req.query["token"]] = await req.read()
            return web.Response()

        async def cancel(req):
            assert req.query["sessionId"] == "test"
            cancelled.set()
            return web.Response()

        ctx, pin = phone.certificate("127.0.0.2")
        app = web.Application()
        for name, handler in [("prepare-upload", prepare), ("upload", upload), ("cancel", cancel)]:
            app.router.add_post(API + name, handler)
        runner = web.AppRunner(app, access_log=None, shutdown_timeout=.1)
        await runner.setup()
        try:
            await web.TCPSite(runner, "127.0.0.2", 0, ssl_context=ctx).start()
            files = [(f"f{i}.txt", 1, io.BytesIO(bytes([i]))) for i in range(200)]
            if mode == "cancel":
                files = [("big", 16 * 2**20, io.BytesIO(b"x" * (16 * 2**20)))]
            if mode == "text":
                result = await phone.send_phone([("Note.txt", 2, io.BytesIO(b"hi"))], "127.0.0.2", pin, None,
                                                runner.addresses[0][1], text="hi")
                assert result == {"state": "done"} and not received
                return
            task = asyncio.create_task(phone.send_phone(files, "127.0.0.2", pin, None, runner.addresses[0][1]))
            if mode == "cancel":
                await started.wait()
                task.cancel()
                with pytest.raises(asyncio.CancelledError):
                    await task
                assert cancelled.is_set()
            elif mode == "cut":
                with pytest.raises(aiohttp.ClientError):
                    await task
            elif mode == "decline":
                assert (await task)["state"] == "refused" and not received
            else:
                assert (await task)["state"] == "done"
                assert received == {f"f{i}.txt": bytes([i]) for i in range(200)}
        finally:
            await runner.cleanup()
    asyncio.run(asyncio.wait_for(scenario(), 12))


def test_changed_address(tmp_path, monkeypatch):
    from kuwai_receive import discover
    from aiohttp import web

    async def scenario():
        ctx, pin = phone.certificate("127.0.0.3")
        runner = web.AppRunner(web.Application(), access_log=None)
        await runner.setup()
        try:
            await web.TCPSite(runner, "127.0.0.3", 0, ssl_context=ctx).start()
            port = runner.addresses[0][1]
            monkeypatch.setattr("kuwai_receive.PORT", port)

            async def announce(info):
                assert info["port"] == port
                endpoint = f"https://127.0.0.1:{info['port']}" + API + "register"
                tls = aiohttp.Fingerprint(bytes.fromhex(info["fingerprint"]))
                connector = aiohttp.TCPConnector(local_addr=("127.0.0.3", 0), ssl=tls)
                async with aiohttp.ClientSession(connector=connector) as client:
                    async with client.post(endpoint, json=dict(protocol="https", alias="Phone", port=port,
                                                               fingerprint=claimed)) as reply:
                        assert reply.status == 200

            claimed = "0" * 64
            with pytest.raises(phone.Stop, match="identity"):
                await discover(LOCAL, claimed, .4, announce)
            claimed = pin
            assert await discover(LOCAL, pin, 2, announce) == "127.0.0.3"
        finally:
            await runner.cleanup()

    asyncio.run(scenario())


def test_two_phones(tmp_path, monkeypatch):
    from kuwai_shelf import save
    monkeypatch.setenv("XDG_STATE_HOME", str(tmp_path))
    save(phone.pairing(), dict(pin="1" * 64, ip="127.0.0.2"))
    assert next(iter(phone.phones().values()))["name"] == "My phone"

    async def identify(ip, *args, **kwargs):
        return "2" * 64

    async def send(source, ip, pin, *args, **kwargs):
        assert ip == "127.0.0.3" and pin == "2" * 64
        return {"state": "done"}

    monkeypatch.setattr(phone, "emit", lambda *a, **kw: None)
    monkeypatch.setattr(phone, "identify", identify)
    monkeypatch.setattr(phone, "send_phone", send)
    answers = iter([dict(ip="127.0.0.3"), dict(action="pair", name="Pixel"), dict(action="Pixel")])

    async def answer():
        return next(answers)

    asyncio.run(phone.transfer({"mode": "add"}, None, LOCAL, answer))
    assert len(phone.phones()) == 2
    assert not any(p["auto"] for p in phone.phones().values())
    assert asyncio.run(phone.transfer({"mode": "phone"}, None, LOCAL, answer))["state"] == "done"
    asyncio.run(phone.run(dict(mode="auto", target="Pixel"), None))
    assert phone.phones()["2" * 64]["auto"]
    asyncio.run(phone.run(dict(mode="forget", target="My phone"), None))
    assert list(phone.phones()) == ["2" * 64]
    assert phone.pairing().stat().st_mode & 0o777 == 0o600


@pytest.mark.parametrize("value,code", [("https://example.org/a", 204), ("Notes 一", 204), ("bad\u202etxt", 422)])
def test_receive_text(tmp_path, monkeypatch, value, code):
    async def run(post, task, receiver, events):
        body = offer(value.encode(), name="Text", preview=value)
        body["files"]["1"]["fileType"] = "text/plain"
        assert (await post("prepare-upload", json=body)).status == code
        if code == 204:
            assert (await task)["text"] == value
        else:
            with pytest.raises(phone.Stop):
                await task
        assert not receiver.folder.exists()
    exercise(tmp_path, monkeypatch, run)


def test_clipboard(tmp_path, monkeypatch):
    import sys
    tool = tmp_path / "wl-paste"
    monkeypatch.setenv("PATH", str(tmp_path))
    for data, types, expected in [("abc", "text/plain", True), ("x" * 70000, "text/plain", False),
                                  ("secret", "text/plain\nx-kde-passwordManagerHint", False)]:
        tool.write_text(f"#!{sys.executable}\nimport sys\nprint({types!r} if '--list-types' in sys.argv else {data!r}, end='')")
        tool.chmod(0o700)
        if expected:
            assert asyncio.run(phone.clipboard_text()) == data
        else:
            with pytest.raises(phone.Stop):
                asyncio.run(phone.clipboard_text())


@pytest.mark.parametrize("mode", ["shot", "phone", "paste"])
@pytest.mark.parametrize("trusted", [True, False])
def test_actions_to_send(tmp_path, monkeypatch, mode, trusted):
    monkeypatch.setenv("XDG_STATE_HOME", str(tmp_path))
    profile = ("wifi", LOCAL, "a" * 36, "Home")
    f = tmp_path / "shot.png"
    f.write_bytes(b"pixels")
    monkeypatch.setattr(phone, "newest", lambda: str(f))
    monkeypatch.setattr(phone, "phones", lambda: {"a": {"name": "iPhone"}})
    monkeypatch.setattr(phone, "links", lambda: [profile[:2]])
    monkeypatch.setattr(phone, "network", lambda _: profile)
    monkeypatch.setattr(phone, "wifi", lambda _: True)
    monkeypatch.setattr(phone, "enabled_wifi", lambda: [profile[2]] if trusted else [])
    events = []
    actions = []
    monkeypatch.setattr(phone, "emit", lambda state, **kw: events.append(state))

    async def paste():
        return "https://example.org"

    async def answer():
        actions.append("Trust once")
        return {"action": "trust"}

    async def transfer(job, source, local, answer):
        assert job["mode"] == "phone" and local == LOCAL
        assert source[0][2].read() == (b"https://example.org" if mode == "paste" else b"pixels")
        return dict(state="done")

    monkeypatch.setattr(phone, "transfer", transfer)
    monkeypatch.setattr(phone, "clipboard_text", paste)
    asyncio.run(phone.run(dict(mode=mode, paths=[str(f)]), answer))
    assert len(actions) == int(not trusted)
    assert events[-1] == ("trusted" if trusted else "trust")


def test_restart_leaves_no_partial_or_listener(tmp_path):
    import subprocess
    import sys
    import json
    import select
    lib = Path(phone.__file__).parent
    bridge = """
import asyncio, ipaddress, sys
from pathlib import Path
import kuwai_receive
from kuwai_receive import Receiver

asked = {}
say = kuwai_receive.emit

def emit(state, **fields):
    asked.update(fields)
    say(state, **fields)

kuwai_receive.emit = emit

async def allow():
    return {"action":"accept", "offer":asked["offer"]}

async def listen():
    receiver = Receiver(ipaddress.ip_interface("127.0.0.1/8"), Path.home() / "in", allow)
    serve = asyncio.create_task(receiver.serve(0, False))
    while not hasattr(receiver, "port"):
        await asyncio.sleep(.01)
    print(receiver.port, flush=True)
    await serve
asyncio.run(listen())
"""
    parent = """
import subprocess,sys
p = subprocess.Popen(["setpriv", "--pdeathsig", "KILL", "--", sys.executable, "-c", sys.argv[1]])
sys.stdin.read(1)
"""
    env = dict(PATH="/usr/bin", HOME=str(tmp_path), TMPDIR=str(tmp_path), PYTHONPATH=str(lib))
    with subprocess.Popen([sys.executable, "-c", parent, bridge], stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                          stderr=subprocess.DEVNULL, env=env, bufsize=0) as shell:
        def line():
            assert select.select([shell.stdout], [], [], 5)[0]
            return shell.stdout.readline()

        async def scenario():
            assert json.loads(line())["state"] == "listening"
            port = int(line())
            ctx, _ = phone.certificate("127.0.0.2", client=True)
            connector = aiohttp.TCPConnector(local_addr=("127.0.0.2", 0), ssl=ctx)
            async with aiohttp.ClientSession(f"https://127.0.0.1:{port}", connector=connector) as client:
                reply = await (await client.post(API + "prepare-upload", json=offer())).json()

                async def interrupted():
                    yield b"hi"
                    await asyncio.sleep(30)

                task = asyncio.create_task(client.post(API + "upload", params=params(reply), data=interrupted()))
                try:
                    assert json.loads(line())["state"] == "ask"
                    assert json.loads(line())["count"] == 0
                    assert json.loads(await asyncio.to_thread(line))["count"] == 2
                    shell.stdin.close()
                    shell.wait(5)
                    assert line() == b""
                    with pytest.raises(OSError):
                        await asyncio.open_connection("127.0.0.1", port)
                    assert list((tmp_path / "in").iterdir()) == []
                finally:
                    task.cancel()
                    await asyncio.gather(task, return_exceptions=True)
        try:
            asyncio.run(asyncio.wait_for(scenario(), 15))
        finally:
            shell.stdin.close()


def test_session_timeout_and_connection_cap(tmp_path, monkeypatch):
    async def run(post, task, receiver, events):
        clients = []
        try:
            for _ in range(40):
                _, writer = await asyncio.open_connection("127.0.0.1", receiver.port, local_addr=("127.0.0.2", 0))
                clients.append(writer)
            assert (await post("register", json=offer()["info"])).status == 200
            assert len(receiver.listener.tasks) <= 32
        finally:
            for writer in clients:
                writer.close()
        receiver.deadline = 0
        with pytest.raises(phone.Stop, match="expired"):
            await task
    exercise(tmp_path, monkeypatch, run)


def test_invalid_metadata_does_not_consume_offer(tmp_path, monkeypatch):
    async def run(post, task, receiver, events):
        for bad in (b'{"files":{},"files":{}}', b'{"info":[]}', b"[" * 5000, b"null"):
            assert (await post("prepare-upload", data=bad)).status == 400
        for bad in ("1", -1, 0, 2**63, True, None):
            doc = offer()
            doc["files"]["1"]["size"] = bad
            assert (await post("prepare-upload", json=doc)).status == 400
        doc = offer()
        doc["files"] = {str(i): dict(id=str(i), fileName="x", size=2) for i in range(201)}
        assert (await post("prepare-upload", json=doc)).status == 400
        assert all(e["state"] == "listening" for e in events)
        assert (await post("prepare-upload", json=offer())).status == 403
    exercise(tmp_path, monkeypatch, run, accept=False)


def test_relocate_only_after_proof(tmp_path, monkeypatch):
    monkeypatch.setenv("XDG_STATE_HOME", str(tmp_path))
    pin = "c" * 64
    phone.store_phones({pin: dict(pin=pin, ip="127.0.0.2", name="iPhone", auto=True)})
    calls = []
    monkeypatch.setattr(phone, "emit", lambda state, **kw: calls.append(state))

    async def old_address(*args, **kwargs):
        return "e" * 64

    async def new_address(local, expected):
        assert expected == pin and local == LOCAL
        return "127.0.0.3"

    async def send(source, ip, expected, *args, **kwargs):
        assert expected == pin and ip == "127.0.0.3"
        calls.append("upload")
        return dict(state="done")

    async def answer():
        return {"action": "find" if len(calls) == 2 else "cancel"}

    monkeypatch.setattr(phone, "identify", old_address)
    monkeypatch.setattr(phone, "send_phone", send)
    monkeypatch.setattr("kuwai_receive.discover", new_address)
    with pytest.raises(phone.Stop, match="address"):
        asyncio.run(phone.transfer({"mode": "phone"}, None, LOCAL, answer))
    assert phone.phones()[pin]["ip"] == "127.0.0.2"
    asyncio.run(phone.transfer({"mode": "phone"}, None, LOCAL, answer))
    assert calls == ["finding", "finding", "upload"]
    assert phone.phones()[pin] == dict(pin=pin, ip="127.0.0.3", name="iPhone", auto=True)


def test_token_reuse_and_cancel_by_stranger(tmp_path, monkeypatch):
    async def run(post, task, receiver, events):
        doc = offer()
        doc["files"]["2"] = dict(id="2", fileName="next.png", size=5)
        reply = await (await post("prepare-upload", json=doc)).json()
        first = params(reply)
        assert (await post("upload", params=first, data=b"hello")).status == 200
        assert (await post("upload", params=first, data=b"other")).status == 403
        assert (await post("cancel", params=dict(sessionId="wrong"))).status == 403
        async with await connect(receiver, ip="127.0.0.3") as stranger:
            result = await stranger.post(API + "cancel", params=dict(sessionId=reply["sessionId"]))
            assert result.status == 403
        assert (await post("upload", params=params(reply, "2"), data=b"there")).status == 200
        assert (await task)["state"] == "done"
        assert (receiver.folder / "from-phone.png").read_bytes() == b"hello"
    exercise(tmp_path, monkeypatch, run)


def test_remember_uses_only_peer_certificate(tmp_path, monkeypatch):
    monkeypatch.setenv("XDG_STATE_HOME", str(tmp_path))

    async def run(post, task, receiver, events):
        claimed = "d" * 64
        body = offer()
        body["info"]["fingerprint"] = claimed
        reply = await (await post("prepare-upload", json=body)).json()
        assert not phone.phones()
        assert (await post("upload", data=b"hello", params=params(reply))).status == 200
        result = await task
        candidate = result["candidate"]
        assert claimed != candidate["pin"] == receiver.peer[1]
        assert candidate["name"] == "Phone" and candidate["ip"] == "127.0.0.2"
        assert not phone.phones()
        await phone.run(dict(mode="remember", target=dict(candidate, name="iPhone")), None)
        before = phone.phones()
        assert list(before) == [receiver.peer[1]] and not before[receiver.peer[1]]["auto"]
        with pytest.raises(phone.Stop, match="duplicate"):
            await phone.run(dict(mode="remember", target=dict(candidate, pin=claimed, name="IPHONE")), None)
        assert phone.phones() == before
    exercise(tmp_path, monkeypatch, run)


def test_identity_lifetime(tmp_path, monkeypatch):
    monkeypatch.setenv("XDG_STATE_HOME", str(tmp_path))
    phone.remember_phone({}, "127.0.0.2", "a" * 64, "Phone")
    path = phone.identity_file()
    assert path.stat().st_mode & 0o777 == 0o600
    assert path.parent.stat().st_mode & 0o777 == 0o700
    before = hashlib.sha256(path.read_bytes()).digest()
    phone.remember_phone(phone.phones(), "127.0.0.3", "b" * 64, "Pixel")
    assert before == hashlib.sha256(path.read_bytes()).digest()
    asyncio.run(phone.run(dict(mode="rotate"), None))
    assert before != hashlib.sha256(path.read_bytes()).digest()
    asyncio.run(phone.run(dict(mode="forget", target="Phone"), None))
    assert path.exists()
    asyncio.run(phone.run(dict(mode="forget", target="Pixel"), None))
    assert not path.exists()


def test_identity_is_private(tmp_path, monkeypatch):
    import io
    from kuwai_local_tls import Listener, tls_context
    monkeypatch.setenv("XDG_STATE_HOME", str(tmp_path))
    monkeypatch.setattr(phone, "emit", lambda *args, **kw: None)

    async def scenario():
        observed = []

        async def handle(req):
            body = await req.json()
            assert req.pin == body["info"]["fingerprint"].lower()
            observed.append(req.pin)
            await req.reply(403)

        ctx, pin = phone.certificate("127.0.0.2", factory=tls_context)
        phone.remember_phone({}, "127.0.0.2", pin, "Phone")
        listener = Listener(ipaddress.ip_interface("127.0.0.2/8"), ctx, handle)
        async with await asyncio.start_server(listener.accept, "127.0.0.2", 0) as server:
            port = server.sockets[0].getsockname()[1]
            source = [("a", 1, io.BytesIO(b"a"))]
            for trusted in [True, True, False, False]:
                await phone.send_phone(source, "127.0.0.2", pin, None, port, local_addr=("127.0.0.1", 0), trusted=trusted)
            assert observed[0] == observed[1] and len(set(observed)) == 3
            await phone.run(dict(mode="rotate"), None)
            await phone.send_phone(source, "127.0.0.2", pin, None, port, trusted=True)
            assert observed[-1] not in observed[:-1]
            with pytest.raises(phone.Stop, match="identity"):
                await phone.send_phone(source, "127.0.0.2", "a" * 64, None, port, trusted=True)
            assert len(observed) == 5
        await listener.close()

        receiver = Receiver(LOCAL, tmp_path, None, [pin], {pin: "Phone"})
        task = asyncio.create_task(receiver.serve(0, False))
        async with await connect(receiver) as unknown:
            result = await (await unknown.get(API + "info")).json()
            assert result["fingerprint"].lower() not in observed
        task.cancel()
        await asyncio.gather(task, return_exceptions=True)
    asyncio.run(asyncio.wait_for(scenario(), 8))


@pytest.mark.parametrize("trusted", [True, False])
def test_selected_phone_on_chosen_profile(tmp_path, monkeypatch, trusted):
    monkeypatch.setenv("XDG_STATE_HOME", str(tmp_path))
    img = tmp_path / "photo.jpg"
    img.write_bytes(b"image")
    peer_der = b"second"
    pin = hashlib.sha256(peer_der).hexdigest()
    phone.remember_phone({}, "127.0.0.2", "1" * 64, "Pixel")
    phone.remember_phone(phone.phones(), "127.0.0.3", pin, "iPhone")
    profile = ("wifi", LOCAL, "b" * 36, "LAN")
    monkeypatch.setattr(phone, "network", lambda _: profile)
    monkeypatch.setattr(phone, "links", lambda: [profile[:2]])
    monkeypatch.setattr(phone, "wifi", lambda _: True)
    monkeypatch.setattr(phone, "enabled_wifi", lambda: [profile[2]] if trusted else [])
    monkeypatch.setattr(phone, "emit", lambda *a, **kw: None)
    probes = []

    async def probe(ip, port, **kw):
        probes.append(ip)
        return peer_der

    async def answer():
        assert not trusted
        return dict(action="trust")

    async def send(source, ip, expected, respond, **kwargs):
        assert expected == pin and ip == "127.0.0.3"
        assert kwargs["trusted"] == trusted
        assert kwargs["verified"] == (peer_der if trusted else None)
        return dict(state="done")

    monkeypatch.setattr(phone, "peer_certificate", probe)
    monkeypatch.setattr(phone, "send_phone", send)
    job = dict(mode="phone", paths=[str(img)], target="iPhone")
    assert asyncio.run(phone.run(job, answer))["state"] == "done"
    assert probes == ["127.0.0.3"]
    with pytest.raises(phone.Stop, match="device"):
        asyncio.run(phone.run(dict(job, target="Missing"), answer))


@pytest.mark.parametrize("second,auto", [(b"See https://b.test\njust for me", True), (b"not a link", False),
                                        (b"\xffhttps://b.test", False), (b"KB1|Inbox|https://b.test", False),
                                        (b"x" * 65536 + b"https://b.test", False)])
def test_link_copies(tmp_path, monkeypatch, second, auto):
    from kuwai_bucket_job import run
    import kuwai_buckets as buckets
    monkeypatch.setenv("XDG_DATA_HOME", str(tmp_path / "data"))
    monkeypatch.setattr(phone, "downloads", lambda: tmp_path / "in")
    async def upload(post, task, receiver, events):
        first = b"https://a.test"
        doc = offer(first, "a.txt")
        doc["files"]["2"] = dict(id="2", size=len(second), fileName="b.TXT", fileType="text/plain")
        reply = await (await post("prepare-upload", json=doc)).json()
        for fid, data in [("2", second), ("1", first)]:
            assert (await post("upload", params=params(reply, fid), data=data)).status == 200
        result = await task
        assert all(Path(p).exists() for p in result["paths"])
        if not auto:
            assert "text" not in result and "copies" not in result
            return
        store = buckets.Store()
        assert result["text"] == first.decode() + "\n" + second.decode()
        assert run(dict(op="receive", text=result["text"]), store)["moreText"]
        assert "just for me" not in store.path.read_text()
        a, other = phone.downloads() / "a.txt", phone.downloads() / "b.TXT"
        assert a.exists() and other.exists()
        other.write_bytes(b"mine")
        outcome = run(dict(op="removeCopies", copies=result["copies"]), store)
        assert outcome["remaining"] == 1 and not a.exists() and other.read_bytes() == b"mine"
    exercise(tmp_path, monkeypatch, upload)


@pytest.mark.parametrize("change", ["forget", "auto"])
def test_address_refresh_preserves_newer_phone_choices(tmp_path, monkeypatch, change):
    monkeypatch.setenv("XDG_STATE_HOME", str(tmp_path))
    pin = "a" * 64
    phone.store_phones({pin: dict(pin=pin, ip="127.0.0.2", name="Pixel", auto=True)})
    monkeypatch.setattr(phone, "emit", lambda *args, **kwargs: None)

    async def unavailable(*args, **kwargs):
        raise TimeoutError

    async def answer():
        return {"action": "find"}

    async def relocate(*args):
        await phone.run(dict(mode=change, target="Pixel"), None)
        return "127.0.0.3"

    async def send(*args, **kwargs):
        pytest.fail("A changed pairing needs a fresh selection")

    monkeypatch.setattr(phone, "identify", unavailable)
    monkeypatch.setattr("kuwai_receive.discover", relocate)
    monkeypatch.setattr(phone, "send_phone", send)
    with pytest.raises(phone.Stop, match="device"):
        asyncio.run(phone.transfer({"mode": "phone"}, None, LOCAL, answer))
    if change == "forget":
        assert not phone.phones() and not phone.identity_file().exists()
    else:
        assert not phone.phones()[pin]["auto"]


def test_saving_a_late_pairing_cannot_discard_another_phone(tmp_path, monkeypatch):
    monkeypatch.setenv("XDG_STATE_HOME", str(tmp_path))
    earlier = phone.phones()
    phone.remember_phone({}, "127.0.0.2", "a" * 64, "Pixel")
    with pytest.raises(phone.Stop, match="device"):
        phone.remember_phone(earlier, "127.0.0.3", "b" * 64, "Phone")
    assert list(phone.phones()) == ["a" * 64]
