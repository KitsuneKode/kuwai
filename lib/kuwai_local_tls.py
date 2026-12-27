import asyncio
from collections import Counter
import hashlib
import json
import socket
from contextlib import suppress
from urllib.parse import parse_qsl, urlsplit

import h11
from OpenSSL import SSL, crypto


class Request:
    def __init__(self, context, reader, writer):
        self.reader, self.writer = reader, writer
        self.ip = writer.get_extra_info("peername")[0]
        self.http = h11.Connection(h11.SERVER, max_incomplete_event_size=16384)
        self.tls = SSL.Connection(context, None)
        self.tls.set_accept_state()

    async def flush(self):
        with suppress(SSL.WantReadError):
            while True:
                self.writer.write(self.tls.bio_read(65536))
        await self.writer.drain()

    async def read(self, operation, *args):
        while True:
            try:
                return operation(*args)
            except SSL.WantReadError:
                await self.flush()
                block = await self.reader.read(65536)
                if not block:
                    raise ConnectionError
                self.tls.bio_write(block)

    async def event(self):
        async with asyncio.timeout(15):
            while (event := self.http.next_event()) is h11.NEED_DATA:
                self.http.receive_data(await self.read(self.tls.recv, 65536))
            return event

    async def begin(self):
        async with asyncio.timeout(8):
            await self.read(self.tls.do_handshake)
            await self.flush()
            cert = self.tls.get_peer_certificate()
            self.pin = hashlib.sha256(crypto.dump_certificate(crypto.FILETYPE_ASN1, cert)).hexdigest() if cert else ""
            event = await self.event()
        if not isinstance(event, h11.Request):
            raise ValueError
        target = urlsplit(event.target.decode("ascii"))
        self.method, self.path = event.method, target.path
        query = parse_qsl(target.query, strict_parsing=True, max_num_fields=5)
        self.params = dict(query)
        headers = dict(event.headers)
        if target.netloc or target.scheme or len(query) != len(self.params) or b"content-encoding" in headers:
            raise ValueError
        self.length = int(headers[b"content-length"]) if b"content-length" in headers else None

    async def iter_chunked(self, size):
        while True:
            event = await self.event()
            if isinstance(event, h11.EndOfMessage):
                break
            if not isinstance(event, h11.Data):
                raise ValueError
            yield event.data

    async def json(self):
        data = bytearray()
        async with asyncio.timeout(10):
            async for chunk in self.iter_chunked(65536):
                data.extend(chunk)
                if len(data) > 262144:
                    raise ValueError
        return parse(data)

    async def gone(self):
        with suppress(SSL.Error, OSError):
            for _ in range(64):
                await self.read(self.tls.recv, 65536)

    async def reply(self, code, value=None):
        raw = b"" if value is None else json.dumps(value).encode()
        headers = [(b"Content-Type", b"application/json"), (b"Content-Length", str(len(raw)).encode()),
                   (b"Connection", b"close"), (b"Cache-Control", b"no-store")]
        response = h11.Response(status_code=code, headers=headers)
        payload = self.http.send(response) + self.http.send(h11.Data(data=raw)) + self.http.send(h11.EndOfMessage())
        async with asyncio.timeout(5):
            while payload:
                payload = payload[self.tls.send(payload[:16384]):]
                await self.flush()
            with suppress(SSL.Error):
                self.tls.shutdown()
            await self.flush()


def parse(raw):
    def unique(pairs):
        value = dict(pairs)
        if len(value) != len(pairs):
            raise ValueError
        return value
    result = json.loads(raw.decode("utf-8"), object_pairs_hook=unique)
    if not isinstance(result, dict):
        raise ValueError
    return result


def tls_context(cert, key):
    context = SSL.Context(SSL.TLS_SERVER_METHOD)
    context.set_min_proto_version(SSL.TLS1_2_VERSION)
    context.use_certificate_file(str(cert))
    context.use_privatekey_file(str(key))
    context.set_verify(SSL.VERIFY_PEER, lambda conn, cert, error, depth, ok: depth <= 4)
    context.set_options(SSL.OP_NO_RENEGOTIATION)
    return context


class Listener:
    def __init__(self, local, context, serve):
        self.context, self.serve, self.local = context, serve, local
        self.tasks = {}
        self.leaving = set()
        self.keep = ""

    def accept(self, reader, writer):
        ip = (writer.get_extra_info("peername") or ("",))[0]
        if len(self.tasks) >= 32:
            loose = [task for task, owner in self.tasks.items() if owner != self.keep]
            if not loose:
                writer.transport.abort()
                return
            crowd = Counter(self.tasks.values())
            victim = max(loose, key=lambda task: crowd[self.tasks[task]])
            del self.tasks[victim]
            self.leaving.add(victim)
            victim.cancel()
        task = asyncio.create_task(self.handle(reader, writer))
        self.tasks[task] = ip
        task.add_done_callback(lambda ended: self.drop(ended, writer))

    def drop(self, task, writer):
        self.tasks.pop(task, None)
        self.leaving.discard(task)
        if writer.transport.get_write_buffer_size():
            writer.transport.abort()
        writer.close()

    async def handle(self, reader, writer):
        try:
            request = Request(self.context, reader, writer)
            from kuwai_phone import peer_ip, Stop
            try:
                peer_ip(request.ip, self.local)
                await request.begin()
                await self.serve(request)
            except (ValueError, Stop, RecursionError, h11.RemoteProtocolError):
                await request.reply(400)
        except (OSError, TimeoutError, SSL.Error, h11.ProtocolError):
            pass

    async def close(self):
        tasks = [*self.tasks, *self.leaving]
        for task in tasks:
            task.cancel()
        await asyncio.gather(*tasks, return_exceptions=True)


GROUP = "224.0.0.167"
PORT = 53317


def multicast(ip):
    sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    try:
        sock.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
        sock.setsockopt(socket.IPPROTO_IP, socket.IP_MULTICAST_IF, socket.inet_aton(ip))
        sock.setsockopt(socket.IPPROTO_IP, socket.IP_MULTICAST_TTL, 1)
        sock.setsockopt(socket.IPPROTO_IP, getattr(socket, "IP_MULTICAST_ALL", 49), 0)
        sock.bind((GROUP, PORT))
        sock.setsockopt(socket.IPPROTO_IP, socket.IP_ADD_MEMBERSHIP, socket.inet_aton(GROUP) + socket.inet_aton(ip))
        sock.setblocking(False)
        return sock
    except Exception:
        sock.close()
        raise
