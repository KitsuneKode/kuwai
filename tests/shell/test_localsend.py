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
