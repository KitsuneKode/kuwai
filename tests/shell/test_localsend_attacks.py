import asyncio
import ctypes
import ctypes.util
import socket
import ssl
import time

import pytest

import kuwai_phone as phone

aiohttp = pytest.importorskip("aiohttp")
pytest.importorskip("h11")
SSL = pytest.importorskip("OpenSSL.SSL")
import kuwai_receive
from kuwai_receive import Receiver
from test_localsend import API, LOCAL, connect, offer, params

PHONE, STRANGER = "127.0.0.2", "127.0.0.9"


class Peer:
    def __init__(self, receiver, ip=PHONE, identity=None):
        self.receiver, self.ip = receiver, ip
        self.identity, self.pin = identity or phone.certificate(ip, client=True)

    async def __aenter__(self):
        self.client = await connect(self.receiver, ip=self.ip)
        return self

    async def __aexit__(self, *error):
        await self.client.close()

    async def post(self, path, **kwargs):
        return await self.client.post(API + path, ssl=self.identity, allow_redirects=False, **kwargs)

    async def send(self, data=b"hello", **extra):
        reply = await (await self.post("prepare-upload", json=offer(data, **extra))).json()
        return await self.post("upload", params=params(reply), data=data)


class Person:
    def __init__(self, *choices):
        self.choices, self.events, self.late = list(choices), [], []
        self.changed = asyncio.Event()

    def emit(self, state, **fields):
        self.events.append(dict(state=state, **fields))
        self.changed.set()

    def asks(self):
        return [e for e in self.events if e["state"] == "ask"]

    async def answer(self):
        if self.late:
            return self.late.pop(0)
        if not self.choices:
            await asyncio.Event().wait()
        return dict(action=self.choices.pop(0), offer=self.events[-1].get("offer"))

    async def until(self, check):
        while not check():
            self.changed.clear()
            await self.changed.wait()


def live(tmp_path, monkeypatch, scenario, *choices, seconds=18, **options):
    async def run():
        person = Person(*choices)
        monkeypatch.setattr(phone, "emit", person.emit)
        monkeypatch.setattr(kuwai_receive, "emit", person.emit)
        receiver = Receiver(LOCAL, tmp_path / "in", person.answer, **options)
        task = asyncio.create_task(receiver.serve(0, False))
        try:
            await scenario(receiver, task, person)
        finally:
            task.cancel()
            await asyncio.gather(task, return_exceptions=True)
    asyncio.run(asyncio.wait_for(run(), seconds))


def test_one_stranger_cannot_hold_every_connection(tmp_path, monkeypatch):
    async def scenario(receiver, task, person):
        async with Peer(receiver) as owner:
            held = []

            async def crowd():
                while True:
                    held.append(await asyncio.open_connection("127.0.0.1", receiver.port, local_addr=(STRANGER, 0)))
                    await asyncio.sleep(.005)

            flood = asyncio.create_task(crowd())
            try:
                while len(held) < 40:
                    await asyncio.sleep(.01)
                assert (await owner.send()).status == 200
                assert (await task)["state"] == "done"
                assert len(receiver.listener.tasks) <= 32
            finally:
                flood.cancel()
                for _, writer in held:
                    writer.close()
    live(tmp_path, monkeypatch, scenario, "accept")


def test_a_refused_stranger_does_not_end_the_window(tmp_path, monkeypatch):
    async def scenario(receiver, task, person):
        async with Peer(receiver, STRANGER) as stranger, Peer(receiver) as owner:
            assert (await stranger.post("prepare-upload", json=offer())).status == 403
            assert person.events[-1]["state"] == "listening"
            assert (await owner.send(b"mine")).status == 200
            result = await task
            assert result["candidate"]["pin"] == owner.pin
            assert [p.read_bytes() for p in receiver.folder.iterdir()] == [b"mine"]
    live(tmp_path, monkeypatch, scenario, "refuse", "accept")


def test_only_remembered_phones_can_ask_when_always_ready(tmp_path, monkeypatch):
    owner = phone.certificate(PHONE, client=True)

    async def scenario(receiver, task, person):
        async with Peer(receiver, STRANGER) as stranger, Peer(receiver, identity=owner) as known:
            for _ in range(12):
                assert (await stranger.post("prepare-upload", json=offer())).status == 403
            assert not person.asks() and not receiver.claimed
            assert (await known.send(b"mine")).status == 200
            assert (await task)["state"] == "done" and len(person.asks()) == 1
    live(tmp_path, monkeypatch, scenario, "accept", paired={owner[1]: "My phone"}, familiar=True)


def test_an_offer_that_cannot_be_received_is_said_once(tmp_path, monkeypatch):
    async def scenario(receiver, task, person):
        async with Peer(receiver) as owner:
            for _ in range(3):
                assert (await owner.post("prepare-upload", json=offer(b""))).status == 400
            said = [e["unfit"] for e in person.events if e["state"] == "listening"]
            assert said == [False, True] and not person.asks()
            assert (await owner.send(b"mine")).status == 200
            assert (await task)["state"] == "done"
    live(tmp_path, monkeypatch, scenario, "accept")


def test_downloads_on_another_disk(tmp_path, monkeypatch):
    (tmp_path / "home").mkdir()
    (tmp_path / "disk").mkdir()
    (tmp_path / "home/Downloads").symlink_to(tmp_path / "disk")
    monkeypatch.setenv("HOME", str(tmp_path / "home"))
    folder = phone.downloads()
    assert folder == tmp_path / "disk/kuwai"

    async def scenario(receiver, task, person):
        receiver.folder = folder
        async with Peer(receiver) as owner:
            assert (await owner.send(b"mine")).status == 200
            assert (await task)["state"] == "done"
        assert [p.read_bytes() for p in folder.iterdir()] == [b"mine"]
    live(tmp_path, monkeypatch, scenario, "accept")


def test_questions_run_out(tmp_path, monkeypatch):
    async def scenario(receiver, task, person):
        with pytest.raises(aiohttp.ClientConnectionError):
            for host in range(20, 40):
                async with Peer(receiver, f"127.0.0.{host}") as stranger:
                    for _ in range(4):
                        assert (await stranger.post("prepare-upload", json=offer())).status == 403
        assert (await task)["state"] == "refused"
        assert len(person.asks()) == 5
    live(tmp_path, monkeypatch, scenario, *["refuse"] * 20)


def test_a_late_click_cannot_accept_the_next_request(tmp_path, monkeypatch):
    async def scenario(receiver, task, person):
        async with Peer(receiver) as owner, Peer(receiver, STRANGER) as stranger:
            first = asyncio.create_task(owner.post("prepare-upload", json=offer()))
            await person.until(lambda: len(person.asks()) == 1)
            first.cancel()
            await asyncio.gather(first, return_exceptions=True)
            await person.until(lambda: person.events[-1]["state"] == "listening")
            person.late.append(dict(action="accept", offer=person.asks()[0]["offer"]))
            second = asyncio.create_task(stranger.post("prepare-upload", json=offer()))
            await person.until(lambda: len(person.asks()) == 2)
            done, _ = await asyncio.wait([second], timeout=.5)
            assert not done and not receiver.session and not person.late
            second.cancel()
            await asyncio.gather(second, return_exceptions=True)
    live(tmp_path, monkeypatch, scenario)


def test_unanswered_question_gives_the_window_back(tmp_path, monkeypatch):
    monkeypatch.setattr(kuwai_receive, "PATIENCE", .2)

    async def scenario(receiver, task, person):
        async with Peer(receiver, STRANGER) as stranger, Peer(receiver) as owner:
            assert (await stranger.post("prepare-upload", json=offer())).status == 403
            person.choices.append("accept")
            assert (await owner.send()).status == 200
    live(tmp_path, monkeypatch, scenario)


def test_racing_sender_is_never_offered_to_remember(tmp_path, monkeypatch):
    async def scenario(receiver, task, person):
        async with Peer(receiver, STRANGER) as stranger, Peer(receiver) as owner:
            first = asyncio.create_task(stranger.post("prepare-upload", json=offer()))
            await person.until(person.asks)
            assert (await owner.post("prepare-upload", json=offer())).status == 409
            person.late.append(dict(action="accept", offer=person.asks()[0]["offer"]))
            reply = await (await first).json()
            assert (await stranger.post("upload", params=params(reply), data=b"hello")).status == 200
            result = await task
            assert result["contested"] and "candidate" not in result

    async def answer(self):
        while not self.late:
            await asyncio.sleep(.01)
        return self.late.pop(0)

    monkeypatch.setattr(Person, "answer", answer)
    live(tmp_path, monkeypatch, scenario)


def test_relay_cannot_offer_a_bystanders_phone(tmp_path, monkeypatch):
    async def scenario(receiver, task, person):
        reached = []
        context, pin = phone.certificate(PHONE)
        phone_server = await asyncio.start_server(lambda r, w: None, PHONE, 0, ssl=context)
        behind = phone_server.sockets[0].getsockname()[1]

        async def pipe(source, target):
            try:
                while block := await source.read(65536):
                    target.write(block)
            except OSError:
                pass
            target.close()

        async def relay(reader, writer):
            reached.append(writer)
            back, forth = await asyncio.open_connection(PHONE, behind)
            await asyncio.gather(pipe(reader, forth), pipe(back, writer))

        server = await asyncio.start_server(relay, STRANGER, 0)
        port = server.sockets[0].getsockname()[1]
        monkeypatch.setattr(kuwai_receive, "PORT", port)
        nameless = ssl.SSLContext(ssl.PROTOCOL_TLS_CLIENT)
        nameless.check_hostname, nameless.verify_mode = False, ssl.CERT_NONE
        async with server, phone_server, Peer(receiver, STRANGER, (nameless, "")) as stranger:
            body = offer()
            body["info"].update(fingerprint=pin, port=port)
            reply = await (await stranger.post("prepare-upload", json=body)).json()
            assert (await stranger.post("upload", params=params(reply), data=b"hello")).status == 200
            result = await task
            assert result["state"] == "done" and "candidate" not in result and not reached
    live(tmp_path, monkeypatch, scenario, "accept")


def test_broken_text_never_reaches_the_person(tmp_path, monkeypatch):
    async def scenario(receiver, task, person):
        body = offer(b"abc", name="note.txt", preview="\ud800")
        body["files"]["1"]["fileType"] = "text/plain"
        async with Peer(receiver) as owner:
            assert (await owner.post("prepare-upload", json=body)).status == 400
            assert not person.asks() and not receiver.claimed
            assert (await owner.send()).status == 200
    live(tmp_path, monkeypatch, scenario, "accept")


def test_trickled_upload_ends(tmp_path, monkeypatch):
    monkeypatch.setattr(kuwai_receive, "STALL", 1)

    async def scenario(receiver, task, person):
        async def drip():
            while True:
                yield b"x"
                await asyncio.sleep(.1)

        async with Peer(receiver) as owner:
            body = offer()
            body["files"]["1"]["size"] = 2 ** 20
            reply = await (await owner.post("prepare-upload", json=body)).json()
            upload = asyncio.create_task(owner.post("upload", params=params(reply), data=drip()))
            with pytest.raises(phone.Stop, match="incomplete"):
                await asyncio.wait_for(task, 6)
            await asyncio.gather(upload, return_exceptions=True)
            assert not list(receiver.folder.iterdir())
            with pytest.raises(OSError):
                await asyncio.open_connection("127.0.0.1", receiver.port)
    live(tmp_path, monkeypatch, scenario, "accept")


def test_slow_disk_does_not_freeze_the_helper(tmp_path, monkeypatch):
    monkeypatch.setattr(phone.os, "fsync", lambda fd: time.sleep(1))

    async def scenario(receiver, task, person):
        async with Peer(receiver) as owner:
            upload = asyncio.create_task(owner.send())
            worst = 0
            while not upload.done():
                before = time.monotonic()
                await asyncio.sleep(.01)
                worst = max(worst, time.monotonic() - before)
            assert (await upload).status == 200 and worst < .6
    live(tmp_path, monkeypatch, scenario, "accept")


def test_peer_that_never_reads_leaves_no_socket(tmp_path, monkeypatch):
    lib = ctypes.CDLL(ctypes.util.find_library("ssl"))
    lib.SSL_key_update.argtypes = [ctypes.c_void_p, ctypes.c_int]
    from kuwai_local_tls import Listener, tls_context
    writers = []

    def flood(port):
        with socket.socket() as sock:
            sock.setsockopt(socket.SOL_SOCKET, socket.SO_RCVBUF, 2048)
            sock.bind((STRANGER, 0))
            sock.connect(("127.0.0.1", port))
            sock.settimeout(1)
            tls = SSL.Connection(SSL.Context(SSL.TLS_CLIENT_METHOD), None)
            tls.set_connect_state()
            ready = False
            handle = int(SSL._ffi.cast("uintptr_t", tls._ssl))
            try:
                while True:
                    try:
                        tls.do_handshake()
                        ready = True
                    except SSL.WantReadError:
                        pass
                    if ready:
                        lib.SSL_key_update(handle, 1)
                        tls.do_handshake()
                    try:
                        sock.sendall(tls.bio_read(65536))
                    except SSL.WantReadError:
                        pass
                    if not ready:
                        tls.bio_write(sock.recv(65536))
            except OSError:
                return time.sleep(1)

    async def scenario():
        context, _ = phone.certificate("127.0.0.1", factory=tls_context)
        listener = Listener(LOCAL, context, None)

        def accept(reader, writer):
            writers.append(writer)
            listener.accept(reader, writer)

        async with await asyncio.start_server(accept, "127.0.0.1", 0) as server:
            attack = asyncio.create_task(asyncio.to_thread(flood, server.sockets[0].getsockname()[1]))
            while not writers or not writers[0].transport.get_write_buffer_size():
                await asyncio.sleep(.01)
            await listener.close()
            await asyncio.sleep(.1)
            assert writers[0].transport.get_extra_info("socket").fileno() == -1
            await attack
    asyncio.run(asyncio.wait_for(scenario(), 15))


@pytest.mark.parametrize("trusted", [False, True])
def test_files_never_go_to_another_certificate(tmp_path, monkeypatch, trusted):
    import io
    from kuwai_local_tls import Listener, tls_context
    monkeypatch.setenv("XDG_STATE_HOME", str(tmp_path))
    monkeypatch.setattr(phone, "emit", lambda *a, **kw: None)
    requests = []

    async def scenario():
        async def handle(req):
            requests.append(req.pin)
            await req.reply(403)

        phone.remember_phone({}, PHONE, "b" * 64, "Phone")
        context, _ = phone.certificate(PHONE, factory=tls_context)
        listener = Listener(LOCAL, context, handle)
        async with await asyncio.start_server(listener.accept, "127.0.0.3", 0) as server:
            with pytest.raises((aiohttp.ServerFingerprintMismatch, phone.Stop)):
                await phone.send_phone([("a", 1, io.BytesIO(b"a"))], "127.0.0.3", "b" * 64, None,
                                       server.sockets[0].getsockname()[1], local_addr=("127.0.0.4", 0), trusted=trusted)
        await listener.close()
        assert not requests
    asyncio.run(asyncio.wait_for(scenario(), 8))


@pytest.mark.parametrize("kind,offered", [("", False), ("none", False), ("owe", False), ("wpa-psk", True), ("sae", True)])
def test_open_wifi_is_never_always_ready(tmp_path, monkeypatch, kind, offered):
    wireless = tmp_path / "net/wlan0/wireless"
    wireless.mkdir(parents=True)
    real = phone.Path
    monkeypatch.setattr(phone, "Path", lambda *p: real(tmp_path / "net") if p == ("/sys/class/net",) else real(*p))
    monkeypatch.setattr(phone, "cli", lambda *args: kind)
    assert phone.wifi(("wlan0", LOCAL, "a" * 36, "Cafe")) is offered


def test_quiet_link_needs_no_programs(monkeypatch):
    expected = ("wlan0", LOCAL, "a" * 36, "Home")
    now, checks, beats = ["up"], [], []
    pause = asyncio.sleep

    async def tick(seconds):
        beats.append(seconds)
        if len(beats) == 20:
            now[0] = "changed"
        await pause(0)

    def network(link):
        checks.append(link)
        return expected if now[0] == "up" else ("wlan0", LOCAL, "b" * 36, "Home")

    monkeypatch.setattr(phone, "pulse", lambda device: now[0], raising=False)
    monkeypatch.setattr(phone, "network", network)
    monkeypatch.setattr(phone.asyncio, "sleep", tick)
    with pytest.raises(phone.Stop, match="network"):
        asyncio.run(asyncio.wait_for(phone.guard(expected), 5))
    assert len(checks) == 2 and len(beats) == 20


@pytest.mark.parametrize("alias,shown", [("Ada\u202e’s iPhone", "Ada’s iPhone"), ("👨\u200d👩\u200d👧 phone", "👨👩👧 phone"),
                                         ("Home: iPhone\n", "Home  iPhone"), ("\u200b", "Phone")])
def test_phone_names(alias, shown):
    assert kuwai_receive.sender(alias) == shown


def test_stacked_marks_cannot_paint_over_the_question():
    with pytest.raises(phone.Stop):
        kuwai_receive.sender("iPhone" + "\u0336" * 30)
    with pytest.raises(phone.Stop):
        phone.clean("a" + "\u0489" * 60 + ".jpg")
    assert phone.clean("ที่นี่.jpg") and phone.clean("Tiếng Việt.jpg")


def test_joined_emoji_and_persian_names_arrive(tmp_path, monkeypatch):
    async def scenario(receiver, task, person):
        async with Peer(receiver) as owner:
            assert (await owner.send(name="می\u200cخواهم 👩\u200d🍳.jpg")).status == 200
            assert person.asks()[0]["name"] == (await task)["name"] == "میخواهم 👩🍳.jpg"
    live(tmp_path, monkeypatch, scenario, "accept")


def test_forgetting_clears_an_interrupted_key(tmp_path, monkeypatch):
    monkeypatch.setenv("XDG_STATE_HOME", str(tmp_path))
    phone.remember_phone({}, PHONE, "a" * 64, "Phone")
    left = phone.identity_file().parent / "tmpleft"
    left.mkdir()
    (left / "key").write_text("private")
    asyncio.run(phone.run(dict(mode="forget", target="Phone"), None))
    assert not phone.identity_file().parent.exists()


def test_browser_code_survives_idle_connections(tmp_path, monkeypatch):
    async def scenario():
        person = Person("accept")
        monkeypatch.setattr(phone, "emit", person.emit)
        monkeypatch.setattr(phone, "qr", lambda url: url)
        nearby = phone.Nearby(LOCAL, None, person.answer, tmp_path / "in")
        task = asyncio.create_task(nearby.serve())
        held = []
        try:
            await person.until(lambda: person.events)
            port = int(nearby.host.rsplit(":", 1)[1])
            stranger = ssl.SSLContext(ssl.PROTOCOL_TLS_CLIENT)
            stranger.check_hostname, stranger.verify_mode = False, ssl.CERT_NONE
            for _ in range(40):
                held.append(await asyncio.open_connection("127.0.0.1", port, ssl=stranger, local_addr=(STRANGER, 0)))
            await asyncio.sleep(.2)
            pin = aiohttp.Fingerprint(bytes.fromhex(person.events[0]["fingerprint"]))
            head = {"Origin": "https://" + nearby.host, "X-Invitation": nearby.token}
            async with aiohttp.ClientSession(connector=aiohttp.TCPConnector(ssl=pin, local_addr=(PHONE, 0)), headers=head) as client:
                async with client.post(f"https://{nearby.host}/offer", json=dict(sender="Ada", name="a.txt", size=1)) as reply:
                    assert reply.status == 200
        finally:
            for _, writer in held:
                writer.close()
            task.cancel()
            await asyncio.gather(task, return_exceptions=True)
    asyncio.run(asyncio.wait_for(scenario(), 12))
