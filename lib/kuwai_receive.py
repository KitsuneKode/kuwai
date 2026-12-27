import asyncio
import hashlib
import json
from pathlib import Path
import re
import secrets
import shutil
import subprocess
from contextlib import suppress

from kuwai_phone import API, MAX_FILES, Progress, Stop, certificate, clean, emit, message, peer_ip, room, save, size_check
from kuwai_local_tls import GROUP, PORT, Listener, multicast, parse, tls_context


def blocked(device):
    if not shutil.which("firewall-cmd"):
        return False
    def query(*args):
        return subprocess.run(["firewall-cmd", *args], timeout=2, capture_output=True, text=True)
    try:
        zone = query("--get-zone-of-interface=" + device)
        if zone.returncode or not re.fullmatch(r"[a-zA-Z0-9_-]+", zone.stdout.strip()):
            return False
        option = "--zone=" + zone.stdout.strip()
        return any(query(option, "--query-port=53317/" + kind).returncode == 1 for kind in ("tcp", "udp"))
    except (OSError, subprocess.SubprocessError):
        return False


class Receiver:
    def __init__(self, local, folder, answer, trusted=(), paired=None):
        self.local, self.folder, self.answer = local, folder, answer
        self.trusted = trusted
        self.paired = paired or {}
        self.ip = str(local.ip)
        self.done = asyncio.get_running_loop().create_future()
        self.session = self.peer = None
        self.claimed = False
        self.deadline = asyncio.get_running_loop().time() + 600
        self.files = {}
        self.tickets = {}
        self.active = set()
        self.completed = []
        self.offer = None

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
        who = clean(info.get("alias"))[:40]
        items = {}
        total = 0
        for fid, item in files.items():
            if not re.fullmatch("[a-zA-Z0-9_.-]{1,128}", fid) or not isinstance(item, dict) or item.get("id") != fid:
                raise ValueError
            name, size = clean(item.get("fileName")), size_check(item.get("size"))
            digest = item.get("sha256")
            if digest is not None and (not isinstance(digest, str) or not re.fullmatch("[a-fA-F0-9]{64}", digest)):
                raise ValueError
            total = size_check(total + size)
            items[fid] = (name, size, digest)
        return who, items, total

    async def prepare(self, req):
        body = await req.json()
        who, items, total = self.metadata(body)
        item = next(iter(body["files"].values()))
        text = len(items) == 1 and item.get("fileType") == "text/plain" and item.get("preview") is not None
        if text and (total > 65536 or not isinstance(item["preview"], str)):
            raise ValueError
        if self.claimed or asyncio.get_running_loop().time() >= self.deadline:
            return await req.reply(409)
        self.text = text
        self.claimed = True
        self.peer = (req.ip, req.pin)
        self.files = items
        name = next(iter(items.values()))[0] if len(items) == 1 else f"{len(items)} files"
        if text:
            name = "Text"
        if not req.pin or req.pin not in self.trusted:
            emit("ask", sender=self.paired.get(req.pin, who), paired=req.pin in self.paired,
                 ip=req.ip, name=name, total=total, countFiles=len(items), message=text, fingerprint=req.pin)
            if (await asyncio.wait_for(self.answer(), 90)).get("action") != "accept":
                await req.reply(403)
                self.done.set_result(dict(state="refused"))
                return
            if req.pin not in self.paired and len(self.paired) < 4:
                self.offer = (who, body["info"].get("fingerprint"), body["info"].get("port", PORT))
        self.description = dict(sender=self.paired.get(req.pin, who), item=name)
        if text and len(item["preview"].encode()) == total:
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
            except (OSError, TimeoutError):
                if self.peer == (req.ip, req.pin) and not self.done.done():
                    self.done.set_exception(Stop("incomplete"))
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
            path = await save(req, self.folder, name, size, digest=digest, meter=self.meter)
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

    async def serve(self, port=PORT, advertise=True, device=""):
        firewall = await asyncio.to_thread(blocked, device) if device else False
        context, pin = certificate(self.ip, factory=tls_context)
        listener = Listener(self.local, context, self.handle)
        try:
            server = await asyncio.start_server(listener.accept, self.ip, port, backlog=8)
        except OSError:
            raise Stop("port") from None
        self.port = server.sockets[0].getsockname()[1]
        self.info = dict(alias="kuwai", version="2.2", deviceType="desktop", protocol="https",
                         fingerprint=pin.upper(), port=self.port, download=False)
        announce = asyncio.create_task(self.announcements()) if advertise else None
        try:
            minutes = 0
            while not self.done.done():
                left = self.deadline - asyncio.get_running_loop().time()
                if not self.claimed and int(left / 60) + 1 != minutes:
                    minutes = int(left / 60) + 1
                    emit("listening", ip=self.ip, minutes=minutes, firewall=firewall)
                if not self.active and left <= 0:
                    raise Stop("expired" if not self.claimed else "incomplete")
                await asyncio.wait([self.done], timeout=1)
            result = await self.done
        finally:
            server.close()
            await listener.close()
            await server.wait_closed()
            if announce:
                announce.cancel()
                await asyncio.gather(announce, return_exceptions=True)

        if result["state"] == "done":
            result.update(self.description, paths=self.completed)
            if self.offer:
                candidate = await self.candidate()
                if candidate:
                    result["candidate"] = candidate
        return result

    async def candidate(self):
        from kuwai_phone import identify
        alias, claimed, port = self.offer
        ip, pin = self.peer
        if not pin:
            if port != PORT or not isinstance(claimed, str) or not re.fullmatch("[0-9a-fA-F]{64}", claimed):
                return None
            try:
                pin = await asyncio.wait_for(identify(peer_ip(ip, self.local), PORT, local_addr=(self.ip, 0)), 2)
            except (OSError, TimeoutError, Stop, subprocess.SubprocessError):
                return None
            if not secrets.compare_digest(pin, claimed.lower()):
                return None
        if pin in self.paired:
            return None
        return dict(ip=ip, pin=pin, name=alias[:18].strip())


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
    async with await asyncio.start_server(listener.accept, ip, 0, backlog=8) as server:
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
