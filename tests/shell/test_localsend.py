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
        return dict(action="accept" if accept else "refuse")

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
        assert (await task)["state"] == "refused"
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
                        await task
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
