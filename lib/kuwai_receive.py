import asyncio
from collections import Counter
import hashlib
import json
from pathlib import Path
import re
import secrets
import unicodedata
from contextlib import suppress

import kuwai_firewall as firewall
from kuwai_phone import API, MAX_FILES, Progress, Stop, certificate, clean, emit, message, peer_ip, room, save, size_check
from kuwai_local_tls import GROUP, PORT, Listener, multicast, parse, tls_context

PATIENCE = 90
STALL = 60
JOINERS = {0x200c: None, 0x200d: None}


def sender(alias):
    if not isinstance(alias, str) or len(alias) > 256:
        raise Stop("name")
    plain = "".join(" " if c in "/\\:\u2028\u2029" else c for c in alias if unicodedata.category(c)[0] != "C")
    return clean(plain.strip(" .") or "Phone")[:40].strip()


def link_copies(copies):
    from kuwai_bucket_job import shared_links
    try:
        texts = []
        for name, stamp, raw in copies:
            text = message(raw.decode("utf-8-sig").replace("\r\n", "\n"))
            if re.search(r"(?im)^[ \t]*KB\d+[ \t]*\|", text) or not shared_links(text)[0]:
                return {}
            texts.append(text)
        combined = "\n".join(texts)
        shared_links(combined)
        return dict(text=combined, copies=[dict(name=n, stamp=s) for n, s, _ in copies])
    except (Stop, ValueError):
        return {}


class Receiver:
    def __init__(self, local, folder, answer, trusted=(), paired=None, familiar=False):
        self.local, self.folder, self.answer = local, folder, answer
        self.trusted = trusted
        self.paired = paired or {}
        self.familiar = familiar
        self.unfit = False
        self.ip = str(local.ip)
        self.done = asyncio.get_running_loop().create_future()
        self.session = self.peer = self.holder = None
        self.claimed = self.contested = False
        self.turned = Counter()
        self.minutes = 0
        self.deadline = asyncio.get_running_loop().time() + 600
        self.samples = None
        self.files = {}
        self.tickets = {}
        self.active = set()
        self.completed = []
        self.offer = None
        self.reading = None
        self.permission = self.subnet = ""
        self.policy = None

    async def broadcast(self):
        with multicast(self.ip) as sock:
            loop = asyncio.get_running_loop()
            last = 0
            while True:
                packet = json.dumps(dict(self.info, announce=True)).encode()
                await loop.sock_sendto(sock, packet, (GROUP, PORT))
                last = loop.time()
                async with asyncio.timeout(30):
                    while True:
                        data, addr = await loop.sock_recvfrom(sock, 4097)
                        await asyncio.sleep(.02)
                        if len(data) > 4096 or loop.time() - last < .3:
                            continue
                        with suppress(ValueError, RecursionError, Stop):
                            peer_ip(addr[0], self.local)
                            if parse(data).get("announce") is True:
                                last = loop.time()
                                packet = json.dumps(dict(self.info, announce=False)).encode()
                                await loop.sock_sendto(sock, packet, (GROUP, PORT))

    async def announcements(self):
        while True:
            try:
                await self.broadcast()
            except TimeoutError:
                continue
            except OSError:
                return

    def metadata(self, body):
        info, files = body.get("info"), body.get("files")
        if not isinstance(info, dict) or info.get("protocol") != "https" or not isinstance(files, dict) or not 1 <= len(files) <= MAX_FILES:
            raise ValueError
        who = sender(info.get("alias"))
        items = {}
        total = 0
        for fid, item in files.items():
            if not re.fullmatch("[a-zA-Z0-9_.-]{1,128}", fid) or not isinstance(item, dict) or item.get("id") != fid:
                raise ValueError
            name = item.get("fileName")
            name, size = clean(name.translate(JOINERS) if isinstance(name, str) else name), size_check(item.get("size"))
            digest = item.get("sha256")
            if digest is not None and (not isinstance(digest, str) or not re.fullmatch("[a-fA-F0-9]{64}", digest)):
                raise ValueError
            total = size_check(total + size)
            items[fid] = (name, size, digest)
        return who, items, total

    async def decide(self, req, **about):
        mark = secrets.token_hex(8)
        emit("ask", offer=mark, ip=req.ip, fingerprint=req.pin, **about)

        async def spoken():
            while (reply := await self.answer()).get("offer") != mark:
                continue
            return reply.get("action") == "accept"

        said, left = asyncio.create_task(spoken()), asyncio.create_task(req.gone())
        try:
            await asyncio.wait([said, left], timeout=PATIENCE, return_when=asyncio.FIRST_COMPLETED)
            return said.result() if said.done() and not left.done() else None
        finally:
            said.cancel()
            left.cancel()
            await asyncio.gather(said, left, return_exceptions=True)

    async def release(self, req, chances):
        self.turned[req.ip] += chances
        self.claimed = False
        self.peer = self.holder = None
        self.listener.keep = ""
        self.minutes = 0
        over = sum(self.turned.values()) >= 9
        if not over:
            self.listening()
        try:
            await req.reply(403)
        finally:
            if over:
                self.done.set_result(dict(state="refused"))

    async def prepare(self, req):
        body = await req.json()
        if self.familiar and req.pin not in self.paired:
            return await req.reply(403)
        try:
            who, items, total = self.metadata(body)
        except (Stop, ValueError):
            if not self.unfit and not self.claimed:
                self.unfit, self.minutes = True, 0
                self.listening()
            raise
        item = next(iter(body["files"].values()))
        text = len(items) == 1 and item.get("fileType") == "text/plain" and item.get("preview") is not None
        if text and (total > 65536 or not isinstance(item["preview"], str)):
            raise ValueError
        shown = len(item["preview"].encode()) if text else 0
        if self.turned[req.ip] >= 3:
            return await req.reply(403)
        if self.claimed or asyncio.get_running_loop().time() >= self.deadline:
            self.contested = self.contested or (self.claimed and self.peer != (req.ip, req.pin))
            return await req.reply(409)
        self.text = text
        self.claimed = True
        if self.reading:
            self.reading.cancel()
        self.contested = self.unfit = False
        self.peer, self.holder = (req.ip, req.pin), req
        self.listener.keep = req.ip
        self.files = items
        self.samples = {} if not text and total + len(items) - 1 <= 65536 and all(
            Path(name).suffix.lower() == ".txt" for name, _, _ in items.values()) else None
        name = next(iter(items.values()))[0] if len(items) == 1 else f"{len(items)} files"
        if text:
            name = "Text"
        if not req.pin or req.pin not in self.trusted:
            accepted = await self.decide(req, sender=self.paired.get(req.pin, who), paired=req.pin in self.paired,
                                         name=name, total=total, countFiles=len(items), message=text)
            if not accepted:
                return await self.release(req, 1 if accepted is None or req.pin in self.paired else 2)
            if req.pin and req.pin not in self.paired and len(self.paired) < 4:
                self.offer = who
        self.description = dict(sender=self.paired.get(req.pin, who), item=name)
        if text and shown == total:
            try:
                value = message(item["preview"])
                if item.get("sha256") and hashlib.sha256(value.encode()).hexdigest() != item["sha256"].lower():
                    raise Stop("checksum")
            except Stop as exc:
                await req.reply(422)
                self.done.set_exception(exc)
                return
            Progress("receiving", total, **self.description).add(total)
            await req.reply(204)
            self.done.set_result(dict(state="done", text=value))
            return
        try:
            if not text:
                room(self.folder, total)
        except Stop as error:
            await req.reply(507)
            self.done.set_exception(error)
            return
        self.session = secrets.token_urlsafe(24)
        self.tickets = {fid: secrets.token_urlsafe(32) for fid in items}
        self.deadline = asyncio.get_running_loop().time() + 45
        self.meter = Progress("receiving", total, **self.description)
        await req.reply(200, dict(sessionId=self.session, files=self.tickets))

    async def handle(self, req):
        if req.method == b"GET" and req.path == API + "info":
            return await req.reply(200, self.info)
        if req.method != b"POST":
            return await req.reply(405)
        if req.path == API + "register":
            await req.json()
            return await req.reply(200, self.info)
        if req.path == API + "prepare-upload":
            try:
                return await self.prepare(req)
            except Exception as error:
                if self.holder is req and not self.done.done():
                    self.done.set_exception(error if isinstance(error, Stop) else Stop("incomplete"))
                raise
        if not self.session or self.peer != (req.ip, req.pin) or req.params.get("sessionId") != self.session:
            return await req.reply(403)
        if req.path == API + "cancel":
            self.session = None
            for task in self.active:
                task.cancel()
            await req.reply(200)
            if not self.done.done():
                self.done.set_result(dict(state="refused"))
            return
        fid = req.params.get("fileId")
        if req.path != API + "upload" or fid not in self.tickets or req.params.get("token") != self.tickets[fid]:
            return await req.reply(403)
        name, size, digest = self.files[fid]
        if req.length is not None and req.length != size:
            return await req.reply(400)
        del self.tickets[fid]
        task = asyncio.current_task()
        self.active.add(task)
        try:
            if self.text:
                raw = bytearray()
                async for chunk in req.iter_chunked(65536):
                    self.meter.add(len(chunk))
                    raw.extend(chunk)
                if len(raw) != size:
                    raise Stop("incomplete")
                if digest and hashlib.sha256(raw).hexdigest() != digest.lower():
                    raise Stop("checksum")
                value = message(raw.decode())
                await req.reply(200)
                self.done.set_result(dict(state="done", text=value))
                return
            copies = [] if self.samples is not None else None
            path = await save(req, self.folder, name, size, digest=digest, meter=self.meter, copies=copies)
            if copies:
                self.samples[fid] = copies[0]
            await req.reply(200)
            self.completed.append(path)
            if len(self.completed) == len(self.files) and not self.done.done():
                self.done.set_result(dict(state="done", path=path, name=Path(path).name if len(self.files) == 1 else f"{len(self.files)} files", countFiles=len(self.files)))
        except Exception as exc:
            try:
                await req.reply(422 if str(exc) == "checksum" else 400)
            finally:
                if not self.done.done():
                    self.done.set_exception(exc if isinstance(exc, Stop) else Stop("incomplete"))
        finally:
            self.active.discard(task)
            self.deadline = asyncio.get_running_loop().time() + 45

    def listening(self):
        minutes = int((self.deadline - asyncio.get_running_loop().time()) / 60) + 1
        if not self.claimed and minutes != self.minutes:
            self.minutes = minutes
            emit("listening", ip=self.ip, minutes=max(1, minutes), firewall=bool(self.policy and self.policy.blocked),
                 subnet=self.subnet, permission=self.permission, temporary=bool(self.policy and self.policy.zone), unfit=self.unfit)

    def stalled(self, now):
        progress = (self.meter.count // 65536, len(self.completed)) if self.session and self.active else None
        if progress is None or progress != self.progress:
            self.progress, self.since = progress, now
        return now - self.since > STALL

    async def permission_request(self, expected):
        if not self.subnet or self.claimed:
            await asyncio.wait([self.done], timeout=1)
            return False
        if not self.reading:
            self.reading = asyncio.create_task(self.answer())
        await asyncio.wait([self.done, self.reading], timeout=1)
        if self.done.done() or not self.reading.done():
            return False
        task, self.reading = self.reading, None
        if task.cancelled() or self.claimed or self.done.done():
            return False
        try:
            if task.result().get("action") != "firewall":
                return False
        except TimeoutError:
            return False
        self.permission, self.minutes = "asking", 0
        self.listening()
        self.permission, current = await firewall.change(expected, self.policy)
        if current:
            self.policy = current
        self.subnet = await asyncio.to_thread(firewall.offer, expected, current)
        self.minutes = 0
        return self.permission == "allowed"

    async def serve(self, port=PORT, advertise=True, expected=None):
        if expected:
            self.policy = await asyncio.to_thread(firewall.inspect, *expected[:2])
            self.subnet = await asyncio.to_thread(firewall.offer, expected, self.policy)
        self.progress = self.since = None
        context, pin = certificate(self.ip, factory=tls_context)
        listener = self.listener = Listener(self.local, context, self.handle)
        try:
            server = await asyncio.start_server(listener.accept, self.ip, port, backlog=32)
        except OSError:
            raise Stop("port") from None
        self.port = server.sockets[0].getsockname()[1]
        self.info = dict(alias="kuwai", version="2.2", deviceType="desktop", protocol="https",
                         fingerprint=pin.upper(), port=self.port, download=False)
        announce = asyncio.create_task(self.announcements()) if advertise else None
        try:
            while not self.done.done():
                now = asyncio.get_running_loop().time()
                self.listening()
                asking = self.claimed and not self.session
                if (not self.active and not asking and now >= self.deadline) or self.stalled(now):
                    raise Stop("expired" if not self.claimed else "incomplete")
                if await self.permission_request(expected) and announce:
                    announce.cancel()
                    await asyncio.gather(announce, return_exceptions=True)
                    announce = asyncio.create_task(self.announcements())
            result = await self.done
        finally:
            if self.reading:
                self.reading.cancel()
                await asyncio.gather(self.reading, return_exceptions=True)
            server.close()
            await listener.close()
            await server.wait_closed()
            if announce:
                announce.cancel()
                await asyncio.gather(announce, return_exceptions=True)

        if result["state"] == "done":
            result.update(self.description, paths=self.completed)
            if self.samples:
                result.update(link_copies([self.samples[fid] for fid in self.files]))
            if self.offer and self.contested:
                result["contested"] = True
            elif self.offer:
                result["candidate"] = dict(ip=self.peer[0], pin=self.peer[1], name=self.offer[:18].strip())
        return result


async def discover(local, expected, seconds=4, announce=None):
    from kuwai_phone import identify
    loop = asyncio.get_running_loop()
    ip = str(local.ip)
    context, fingerprint = certificate(ip, factory=tls_context)
    found = loop.create_future()
    tried = set()
    probes = set()

    async def confirm(address):
        with suppress(OSError, TimeoutError):
            pin = await asyncio.wait_for(identify(address, PORT, local_addr=(ip, 0)), 2)
            if secrets.compare_digest(pin, expected) and not found.done():
                found.set_result(address)

    def consider(address, data, pin=""):
        if data.get("protocol") != "https" or data.get("port", PORT) != PORT:
            return
        if (pin and pin != expected) or address in tried or len(tried) >= 12:
            return
        if not pin and str(data.get("fingerprint", "")).lower() != expected:
            return
        tried.add(peer_ip(address, local))
        probes.add(asyncio.create_task(confirm(address)))

    async def register(req):
        if req.method != b"POST" or req.path != API + "register":
            return await req.reply(403)
        consider(req.ip, await req.json(), req.pin)
        await req.reply(200, info)

    async def exchange():
        with multicast(ip) as sock:
            await loop.sock_sendto(sock, json.dumps(dict(info, announce=True)).encode(), (GROUP, PORT))
            while True:
                raw, address = await loop.sock_recvfrom(sock, 4097)
                with suppress(Stop, ValueError, RecursionError):
                    if len(raw) <= 4096:
                        consider(address[0], parse(raw))
                await asyncio.sleep(.01)

    listener = Listener(local, context, register)
    try:
        server = await asyncio.start_server(listener.accept, ip, PORT, backlog=8)
    except OSError:
        raise Stop("port") from None
    async with server:
        info = dict(alias="kuwai", version="2.2", protocol="https", port=server.sockets[0].getsockname()[1],
                    deviceType="desktop", fingerprint=fingerprint.upper(), download=False)
        sender = asyncio.create_task(announce(info) if announce else exchange())
        try:
            return await asyncio.wait_for(found, seconds)
        except TimeoutError:
            raise Stop("identity") from None
        finally:
            sender.cancel()
            for task in probes:
                task.cancel()
            await asyncio.gather(sender, *probes, return_exceptions=True)
            await listener.close()


async def find_phone(local, pin, expected, answer):
    while True:
        try:
            return await discover(local, pin)
        except Stop as error:
            if str(error) != "identity" or not expected:
                raise
            policy = await asyncio.to_thread(firewall.inspect, *expected[:2])
            if not policy or not policy.blocked:
                raise
        permission = ""
        while True:
            subnet = await asyncio.to_thread(firewall.offer, expected, policy)
            fields = dict(firewall=True, subnet=subnet, temporary=bool(policy and policy.zone))
            emit("blocked", permission=permission, **fields)
            action = (await answer()).get("action")
            if action == "find":
                break
            if action != "firewall" or not subnet:
                raise Stop("identity")
            emit("blocked", permission="asking", **fields)
            permission, policy = await firewall.change(expected, policy)
            if permission == "allowed":
                break
        emit("finding", permission=permission)
        if (await answer()).get("action") != "find":
            raise Stop("address")
