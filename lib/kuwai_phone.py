import asyncio
import base64
from collections import Counter
import errno
import fcntl
from contextlib import ExitStack
import hashlib
import ipaddress
import io
import json
import mimetypes
import os
from pathlib import Path
import re
import secrets
import shutil
import signal
import socket
import ssl
import stat
import struct
import subprocess
import sys
import tempfile
import time
import unicodedata


LIMIT = (1 << 53) - 1
MAX_FILES = 200
RESERVE = 128 * 1024 * 1024
BLOCK = 128 * 1024
PRIVATE = tuple(map(ipaddress.ip_network, ("10.0.0.0/8", "172.16.0.0/12", "192.168.0.0/16")))
API = "/api/localsend/v2/"


class Stop(Exception):
    pass


def emit(state, **fields):
    print(json.dumps(dict(state=state, **fields)), flush=True)


def clean(name):
    if not isinstance(name, str) or len(name) > 256:
        raise Stop("name")
    name = unicodedata.normalize("NFKC", name)
    if not name or name.startswith(".") or name != name.strip() or len(name.encode()) > 180 or any(
            c in '/\\:\u2028\u2029' or unicodedata.category(c)[0] == "C" for c in name):
        raise Stop("name")
    marks = "".join("m" if unicodedata.category(c)[0] == "M" else " " for c in name)
    if "m" * 5 in marks:
        raise Stop("name")
    if name.lower().endswith((".desktop", ".lnk", ".url", ".appimage", ".service")):
        raise Stop("name")
    return name


def size_check(size):
    if type(size) is not int or not 0 < size <= LIMIT:
        raise Stop("size")
    return size


def regular(path):
    p = Path(path)
    if not p.is_absolute() or ".." in p.parts or (any(c.startswith(".") for c in p.parts) and p.parent != pairing().parent / "notes"):
        raise Stop("file")
    parent = os.open("/", os.O_DIRECTORY)
    try:
        for part in p.parts[1:-1]:
            child = os.open(part, os.O_DIRECTORY | os.O_NOFOLLOW, dir_fd=parent)
            os.close(parent)
            parent = child
        fd = os.open(p.name, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK, dir_fd=parent)
    finally:
        os.close(parent)
    if not stat.S_ISREG(os.fstat(fd).st_mode):
        os.close(fd)
        raise Stop("file")
    return os.fdopen(fd, "rb")


def newest():
    folder = Path(os.getenv("XDG_PICTURES_DIR") or Path.home() / "Pictures") / "Screenshots"
    shots = (p for p in folder.glob("*") if p.suffix.lower() in (".png", ".jpg", ".jpeg", ".webp")
             and p.is_file() and not p.is_symlink() and not p.name.startswith("."))
    path = max(shots, key=lambda p: p.stat().st_mtime_ns, default=None)
    if not path:
        raise Stop("shot")
    return str(path)


def message(value):
    if not isinstance(value, str) or not value.strip() or len(value.encode()) > 65536:
        raise Stop("size")
    if any(c not in "\n\t" and (unicodedata.category(c)[0] == "C" or c in "\u2028\u2029") for c in value):
        raise Stop("text")
    return value


async def clipboard_text():
    from kuwai_clipstore import is_secret

    async def read(*options):
        process = await asyncio.create_subprocess_exec("wl-paste", *options, stdout=asyncio.subprocess.PIPE,
                                                       stderr=asyncio.subprocess.DEVNULL, limit=65537)
        try:
            async with asyncio.timeout(3):
                try:
                    await process.stdout.readexactly(65537)
                    raise Stop("size")
                except asyncio.IncompleteReadError as e:
                    if await process.wait() != 0:
                        raise Stop("text")
                    return e.partial.decode()
        finally:
            if process.returncode is None:
                process.kill()
                await process.communicate()

    types = (await read("--list-types")).splitlines()
    if not types or is_secret(types) or not any(t.startswith("text/plain") for t in types):
        raise Stop("text")
    mime = next((t for t in types if t.lower() == "text/plain;charset=utf-8"), "text/plain")
    return message(await read("--no-newline", "--type", mime))


def payload(job, stack):
    paths, text = job.get("paths", []), job.get("text", "")
    if text and not paths:
        raw = message(text).encode()
        return [("Note.txt", len(raw), io.BytesIO(raw))]
    if not 1 <= len(paths) <= MAX_FILES or text:
        raise Stop("file")
    sources = []
    total = 0
    for path in paths:
        src = stack.enter_context(regular(path))
        size = size_check(os.fstat(src.fileno()).st_size)
        total = size_check(total + size)
        sources.append((clean(Path(path).name), size, src))
    return sources


def summary(sources):
    return (sources[0][0] if len(sources) == 1 else f"{len(sources)} files",
            sum(size for _, size, _ in sources))


def room(folder, total):
    parent = folder
    while not parent.exists():
        parent = parent.parent
    if shutil.disk_usage(parent).free < total + RESERVE:
        raise Stop("space")


def networks():
    info = subprocess.run(["/usr/bin/ip", "-j", "-4", "address", "show", "up", "scope", "global"],
                          capture_output=True, check=True, timeout=2)
    for item in json.loads(info.stdout):
        device = item["ifname"]
        if not re.fullmatch(r"[a-zA-Z0-9_.-]+", device) or not (Path("/sys/class/net") / device / "device").exists():
            continue
        for addr in item["addr_info"]:
            local = ipaddress.ip_interface(f'{addr["local"]}/{addr["prefixlen"]}')
            if local.version == 4 and any(local.network.subnet_of(n) for n in PRIVATE):
                yield device, local


def links():
    try:
        found = list(dict.fromkeys(networks()))
    except (OSError, subprocess.SubprocessError, ValueError):
        raise Stop("network") from None
    if not found:
        raise Stop("network")
    return found


def network(link):
    try:
        device, local = link
        if link not in links():
            raise Stop("network")
        label, uuid = device, ""
        if shutil.which("/usr/bin/nmcli"):
            fields = cli("/usr/bin/nmcli", "-e", "no", "-g", "GENERAL.CON-UUID,GENERAL.CONNECTION", "device", "show", device).splitlines()
            if len(fields) < 2 or not re.fullmatch("[0-9a-fA-F-]{36}", fields[0]):
                raise Stop("network")
            uuid = fields[0]
            label = "".join(c for c in fields[1] if unicodedata.category(c)[0] != "C")[:40] or device
        elif (Path("/sys/class/net") / device / "wireless").exists():
            raise Stop("network")
        return device, local, uuid, label
    except (StopIteration, OSError, subprocess.SubprocessError, ValueError):
        raise Stop("network") from None


def peer_ip(address, local):
    try:
        ip = ipaddress.IPv4Address(address)
    except ValueError:
        raise Stop("address") from None
    if ip not in local.network or ip in (local.ip, local.network.broadcast_address, local.network.network_address):
        raise Stop("address")
    return str(ip)


def pulse(device):
    try:
        root = Path("/sys/class/net") / device
        with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as sock:
            address = fcntl.ioctl(sock, 0x8915, struct.pack("256s", device[:15].encode()))[20:24]
        return (root / "carrier_changes").read_text(), (root / "ifindex").read_text(), address
    except OSError:
        return None


async def guard(expected):
    before, checked = None, 0
    while True:
        await asyncio.sleep(1)
        now = pulse(expected[0])
        if now and now == before and time.monotonic() - checked < 30:
            continue
        if await asyncio.to_thread(network, expected[:2]) != expected:
            raise Stop("network")
        before, checked = now, time.monotonic()


def certificate(ip, client=False, factory=None):
    with tempfile.TemporaryDirectory() as d:
        key, cert = Path(d) / "key", Path(d) / "cert"
        subprocess.run(["openssl", "req", "-x509", "-newkey", "ec", "-pkeyopt", "ec_paramgen_curve:P-256",
                        "-nodes", "-days", "1", "-subj", "/CN=kuwai-" + secrets.token_hex(6), "-addext", f"subjectAltName=IP:{ip}",
                        "-keyout", str(key), "-out", str(cert)], capture_output=True, check=True, timeout=5)
        if factory:
            return factory(cert, key), hashlib.sha256(ssl.PEM_cert_to_DER_cert(cert.read_text())).hexdigest()
        ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_CLIENT if client else ssl.PROTOCOL_TLS_SERVER)
        if client:
            ctx.check_hostname = False
            ctx.verify_mode = ssl.CERT_NONE
        ctx.minimum_version = ssl.TLSVersion.TLSv1_2
        ctx.load_cert_chain(cert, key)
        return ctx, hashlib.sha256(ssl.PEM_cert_to_DER_cert(cert.read_text())).hexdigest()


def qr(url):
    result = subprocess.run(["qrencode", "-o", "-", "-s", "6"], input=url.encode(),
                            capture_output=True, check=True, timeout=4)
    return "data:image/png;base64," + base64.b64encode(result.stdout).decode()


class Progress:
    def __init__(self, state, total, **description):
        self.state, self.total = state, total
        self.description = description
        self.start = time.monotonic()
        self.last = self.count = 0
        emit(state, total=total, count=0, speed=0, **description)

    def add(self, n):
        self.count += n
        now = time.monotonic()
        if self.count > self.total:
            raise Stop("size")
        if now - self.last >= .15 or self.count == self.total:
            self.last = now
            emit(self.state, total=self.total, count=self.count, speed=round(self.count / max(.001, now - self.start)), **self.description)


async def chunks(source, meter=None):
    _, total, src = source
    meter = meter or Progress("sending", total)
    while total:
        chunk = src.read(min(BLOCK, total))
        if not chunk:
            raise Stop("file")
        total -= len(chunk)
        yield chunk
        meter.add(len(chunk))


def copy_stamp(info):
    return f"{info.st_dev}:{info.st_ino}:{info.st_ctime_ns}:{info.st_size}"


async def save(stream, folder, name, total, digest=None, meter=None, copies=None):
    check = hashlib.sha256() if digest else None
    name = clean(name)
    room(folder, size_check(total))
    meter = meter or Progress("receiving", total)
    written = 0
    sample = bytearray() if copies is not None else None
    folder.parent.mkdir(mode=0o700, exist_ok=True)
    if folder.parent.is_symlink():
        raise Stop("folder")
    folder.mkdir(mode=0o700, exist_ok=True)
    directory = os.open(folder, os.O_DIRECTORY | os.O_NOFOLLOW)
    try:
        info = os.fstat(directory)
        if info.st_uid != os.getuid() or info.st_mode & 0o077:
            raise Stop("folder")
        with os.fdopen(os.open(".", os.O_TMPFILE | os.O_WRONLY, 0o600, dir_fd=directory), "wb") as out:
            blocks = aiter(stream.iter_chunked(BLOCK))
            while True:
                chunk = await asyncio.wait_for(anext(blocks, None), 20)
                if chunk is None:
                    break
                written += len(chunk)
                if written > total:
                    raise Stop("size")
                if written // (4 * 1024 ** 2) != (written - len(chunk)) // (4 * 1024 ** 2):
                    space = os.fstatvfs(directory)
                    if space.f_bavail * space.f_frsize < RESERVE + len(chunk):
                        raise Stop("space")
                meter.add(len(chunk))
                if check:
                    check.update(chunk)
                if sample is not None:
                    sample.extend(chunk)
                out.write(chunk)
            if written != total:
                raise Stop("incomplete")
            if check and check.hexdigest() != digest.lower():
                raise Stop("checksum")
            out.flush()
            await asyncio.to_thread(os.fsync, out.fileno())
            for n in range(MAX_FILES + 1):
                target = name if not n else f"{n}-{name}"
                try:
                    os.link(f"/proc/self/fd/{out.fileno()}", target, dst_dir_fd=directory, follow_symlinks=True)
                    if copies is not None:
                        copies.append((target, copy_stamp(os.fstat(out.fileno())), sample))
                    return str(folder / target)
                except FileExistsError:
                    continue
            raise Stop("folder")
    except OSError as error:
        if error.errno in (errno.EDQUOT, errno.ENOSPC):
            raise Stop("space") from None
        raise
    finally:
        os.close(directory)


class Nearby:
    def __init__(self, local, source, answer, folder):
        self.local, self.answer, self.folder = local, answer, folder
        self.source = [source] if isinstance(source, tuple) else source
        self.index = 0
        self.meter = None
        self.token = secrets.token_urlsafe(32)
        self.ticket = self.sender = ""
        self.done = asyncio.get_running_loop().create_future()

    async def handle(self, request):
        from aiohttp import web
        if request.host != self.host or ipaddress.ip_address(request.remote) not in self.local.network:
            raise web.HTTPForbidden()
        if request.method == "GET":
            page = Path(__file__).with_name("kuwai_phone.html").read_text()
            return web.Response(text=page.replace("RECEIVE_MODE", "false" if self.source else "true"),
                                content_type="text/html", headers={"Cache-Control": "no-store",
                                "Referrer-Policy": "no-referrer", "X-Frame-Options": "DENY",
                                "Content-Security-Policy": "default-src 'none'; style-src 'unsafe-inline'; script-src 'unsafe-inline'; connect-src 'self'; base-uri 'none'; form-action 'none'"})
        if request.headers.get("Origin") != "https://" + self.host or "Content-Encoding" in request.headers:
            raise web.HTTPForbidden()
        token = request.headers.get("X-Invitation", "")
        offer = request.path == "/offer"
        expected = self.token if offer else self.ticket
        if not expected or not token.isascii() or not secrets.compare_digest(token, expected):
            raise web.HTTPForbidden()
        if not offer and request.remote != self.sender:
            raise web.HTTPForbidden()
        if offer:
            self.token = ""
            self.sender = request.remote
        else:
            self.ticket = ""
        try:
            if offer:
                if not request.content_length or request.content_length > 2048:
                    raise Stop("size")
                body = json.loads((await asyncio.wait_for(request.read(), 10)).decode("utf-8"))
                if not isinstance(body, dict):
                    raise Stop("name")
                who = clean(body.get("sender"))[:40]
                self.name, self.size = summary(self.source) if self.source else (clean(body.get("name")), size_check(body.get("size")))
                if not self.source:
                    room(self.folder, self.size)
                emit("allow" if self.source else "ask", name=self.name, total=self.size, sender=who, ip=self.sender)
                if (await self.answer()).get("action") != "accept":
                    self.done.set_result({"state": "refused"})
                    return web.Response(status=403)
                self.ticket = secrets.token_urlsafe(32)
                return web.json_response({"ticket": self.ticket, "name": self.name, "names": [f[0] for f in self.source or []]}, headers={"Cache-Control": "no-store"})
            if self.source:
                current = self.source[self.index]
                self.meter = self.meter or Progress("sending", self.size)
                following = secrets.token_urlsafe(32) if self.index + 1 < len(self.source) else ""
                response = web.StreamResponse(headers={"Content-Type": "application/octet-stream",
                    "X-Next": following, "Content-Length": str(current[1]), "Cache-Control": "no-store", "X-Content-Type-Options": "nosniff"})
                await response.prepare(request)
                async for chunk in chunks(current, self.meter):
                    await asyncio.wait_for(response.write(chunk), 20)
                await response.write_eof()
                if following:
                    self.index += 1
                    self.ticket = following
                    return response
                result = {}
            else:
                if request.content_length != self.size:
                    raise Stop("size")
                path = await save(request.content, self.folder, self.name, self.size)
                response = web.Response(text="Saved")
                result = {"path": path, "name": Path(path).name}
            self.done.set_result(dict(state="done", **result))
            return response
        except (ValueError, OSError, Stop, web.HTTPException) as error:
            self.done.set_exception(error if isinstance(error, Stop) else Stop("incomplete"))
            return web.Response(status=400)

    async def accept(self, sock, server, context):
        loop = asyncio.get_running_loop()
        pending = {}

        async def handshake(client):
            try:
                await loop.connect_accepted_socket(server, client, ssl=context, ssl_handshake_timeout=5)
            except (OSError, TimeoutError, ConnectionError):
                client.close()

        try:
            while True:
                client, address = await loop.sock_accept(sock)
                if ipaddress.ip_address(address[0]) not in self.local.network:
                    client.close()
                    continue
                held = [(owner, task.cancel) for task, owner in pending.items()]
                held += [((c.transport.get_extra_info("peername") or ("",))[0], c.transport.abort)
                         for c in server.connections if c.transport]
                if len(held) >= 32:
                    crowd = Counter(owner for owner, _ in held)
                    loose = [item for item in held if item[0] != self.sender]
                    if not loose:
                        client.close()
                        continue
                    max(loose, key=lambda item: crowd[item[0]])[1]()
                task = asyncio.create_task(handshake(client))
                pending[task] = address[0]
                task.add_done_callback(lambda ended: pending.pop(ended, None))
        finally:
            rest = list(pending)
            for task in rest:
                task.cancel()
            await asyncio.gather(*rest, return_exceptions=True)

    async def serve(self):
        from aiohttp import web
        ip = str(self.local.ip)
        ctx, fingerprint = certificate(ip)
        app = web.Application(client_max_size=4096)
        app.router.add_get("/", self.handle)
        app.router.add_post("/offer", self.handle)
        app.router.add_post("/file", self.handle)
        runner = web.AppRunner(app, access_log=None, shutdown_timeout=1, auto_decompress=False, keepalive_timeout=5)
        await runner.setup()
        try:
            with socket.create_server((ip, 0), backlog=8) as sock:
                sock.setblocking(False)
                self.host = f"{ip}:{sock.getsockname()[1]}"
                emit("scan", qr=qr("https://" + self.host + "/#" + self.token), fingerprint=fingerprint)
                accepting = asyncio.create_task(self.accept(sock, runner.server, ctx))
                try:
                    return await asyncio.wait_for(self.done, 300)
                finally:
                    accepting.cancel()
                    await asyncio.gather(accepting, return_exceptions=True)
        finally:
            await runner.cleanup()


async def peer_certificate(ip, port, *, local_addr=None):
    ctx, _ = certificate("127.0.0.1", client=True)
    _, writer = await asyncio.open_connection(ip, port, ssl=ctx, local_addr=local_addr)
    try:
        return writer.get_extra_info("ssl_object").getpeercert(binary_form=True)
    finally:
        writer.close()


async def identify(ip, port, *, local_addr=None):
    der = await peer_certificate(ip, port, local_addr=local_addr)
    return hashlib.sha256(der).hexdigest()


def identity_file():
    return pairing().parent / "phone-identity" / "client.pem"


def ensure_identity(rotate=False):
    path = identity_file()
    path.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
    folder = path.parent.lstat()
    if not stat.S_ISDIR(folder.st_mode) or folder.st_uid != os.getuid() or folder.st_mode & 0o077:
        raise Stop("folder")
    if not rotate and path.exists():
        info = path.lstat()
        if not stat.S_ISREG(info.st_mode) or info.st_uid != os.getuid() or info.st_mode & 0o777 != 0o600:
            raise Stop("identity")
        return path
    with tempfile.TemporaryDirectory(dir=path.parent) as root:
        key, cert = Path(root) / "key", Path(root) / "cert"
        subprocess.run(["openssl", "req", "-x509", "-newkey", "ec", "-pkeyopt", "ec_paramgen_curve:P-256",
                        "-nodes", "-days", "3650", "-subj", "/CN=kuwai-" + secrets.token_hex(8),
                        "-keyout", str(key), "-out", str(cert)], capture_output=True, check=True, timeout=5)
        with key.open("ab") as pem:
            os.fchmod(pem.fileno(), 0o600)
            pem.write(cert.read_bytes())
            pem.flush()
            os.fsync(pem.fileno())
        os.replace(key, path)
    return path


async def private_client(ip, port, pin, local_addr, der):
    if pin not in phones():
        raise Stop("identity")
    if der is None:
        der = await asyncio.wait_for(peer_certificate(ip, port, local_addr=local_addr), 4)
    if not secrets.compare_digest(hashlib.sha256(der).hexdigest(), pin):
        raise Stop("identity")
    ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_CLIENT)
    ctx.check_hostname = False
    ctx.minimum_version = ssl.TLSVersion.TLSv1_2
    ctx.verify_flags |= ssl.VERIFY_X509_PARTIAL_CHAIN
    ctx.load_verify_locations(cadata=der)
    path = ensure_identity()
    ctx.load_cert_chain(path)
    pem = path.read_text()
    own = ssl.PEM_cert_to_DER_cert(pem[pem.index("-----BEGIN CERTIFICATE-----"):])
    return ctx, hashlib.sha256(own).hexdigest()


async def send_phone(source, ip, pin, answer, port=53317, *, local_addr=None, text="", trusted=False, verified=None):
    import aiohttp
    sources = [source] if isinstance(source, tuple) else source
    name, size = summary(sources)
    base = f"https://{ip}:{port}" + API
    tls = aiohttp.Fingerprint(bytes.fromhex(pin))
    if trusted:
        identity, fingerprint = await private_client(ip, port, pin, local_addr, verified)
    else:
        identity, fingerprint = certificate("127.0.0.1", client=True)
    async with aiohttp.ClientSession(connector=aiohttp.TCPConnector(ssl=tls, local_addr=local_addr), auto_decompress=False,
                                     timeout=aiohttp.ClientTimeout(total=None, sock_connect=6, sock_read=120)) as client:
        by_id = {secrets.token_hex(16): item for item in sources}
        info = dict(alias="kuwai", version="2.1", deviceType="desktop", protocol="https", port=53317,
                    fingerprint=fingerprint.upper(), download=False)
        meta = {fid: dict(id=fid, fileName=n, size=length, fileType=mimetypes.guess_type(n)[0] or "application/octet-stream")
                for fid, (n, length, _) in by_id.items()}
        if text:
            next(iter(meta.values())).update(fileType="text/plain", preview=message(text), fileName="Text")
        params = {}
        for attempt in range(2):
            emit("waiting", name=name, total=size)
            async with client.post(base + "prepare-upload", ssl=identity, params=params, json=dict(info=info, files=meta),
                                   allow_redirects=False) as response:
                if response.status == 401 and not attempt:
                    emit("pin")
                    code = (await answer()).get("pin", "")
                    if not re.fullmatch(r"[0-9]{4,12}", code):
                        raise Stop("pin")
                    params = {"pin": code}
                    continue
                if response.status == 204 and text:
                    Progress("sending", size).add(size)
                    return {"state": "done"}
                if response.status == 403:
                    return {"state": "refused"}
                if response.status != 200:
                    raise Stop("pin" if response.status == 401 else "busy")
                raw = bytearray()
                async for part in response.content.iter_chunked(8192):
                    raw.extend(part)
                    if len(raw) > 131072:
                        raise Stop("incomplete")
                result = json.loads(raw)
                break
        tokens, session = result["files"], result["sessionId"]
        if not isinstance(tokens, dict) or tokens.keys() != by_id.keys() or not all(
                isinstance(v, str) and 0 < len(v) <= 512 for v in (session, *tokens.values())):
            raise Stop("incomplete")
        meter = Progress("sending", size)
        try:
            for fid, item in by_id.items():
                params = dict(sessionId=session, fileId=fid, token=tokens[fid])
                async with client.post(base + "upload", ssl=identity, params=params, data=chunks(item, meter), allow_redirects=False,
                                       headers={"Content-Length": str(item[1]), "Content-Type": "application/octet-stream"}) as response:
                    if response.status not in (200, 204):
                        raise Stop("incomplete")
            if meter.count != size:
                raise Stop("incomplete")
        except (Exception, asyncio.CancelledError):
            try:
                async with asyncio.timeout(2):
                    async with client.post(base + "cancel", ssl=identity, params=dict(sessionId=session), allow_redirects=False):
                        pass
            except Exception:
                pass
            raise
    return {"state": "done"}


def pairing():
    root = Path(os.getenv("XDG_STATE_HOME") or Path.home() / ".local/state") / "kuwai"
    return root / "phone.json"


def phones():
    try:
        with os.fdopen(os.open(pairing(), os.O_NOFOLLOW | os.O_RDONLY | os.O_NONBLOCK)) as src:
            saved = json.loads(src.read(16384))
        result = {}
        for item in (saved if isinstance(saved, list) else [saved])[:4]:
            if not isinstance(item, dict) or not re.fullmatch("[a-f0-9]{64}", str(item.get("pin"))):
                continue
            name = clean(item.get("name", "My phone"))[:18]
            result[item["pin"]] = dict(ip=str(ipaddress.IPv4Address(item["ip"])), pin=item["pin"],
                                        name=name, auto=item.get("auto") is True)
        return result
    except (ValueError, KeyError, OSError, Stop):
        return {}


def store_phones(items, *, previous=None):
    from kuwai_shelf import save as remember
    path = pairing()
    path.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
    directory = os.open(path.parent, os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW)
    try:
        fcntl.flock(directory, fcntl.LOCK_EX | fcntl.LOCK_NB)
        if phones() != (previous or {}):
            raise Stop("device")
        if items:
            ensure_identity()
        remember(path, list(items.values()))
        if not items:
            shutil.rmtree(identity_file().parent, ignore_errors=True)
    except BlockingIOError:
        raise Stop("busy") from None
    finally:
        os.close(directory)


def remember_phone(items, ip, pin, name):
    if len(items) >= 4:
        raise Stop("full")
    name = clean(name)
    if not isinstance(pin, str) or not re.fullmatch("[a-f0-9]{64}", pin) or str(ipaddress.IPv4Address(ip)) != ip:
        raise Stop("identity")
    if len(name) > 18 or pin in items or any(p["name"].casefold() == name.casefold() for p in items.values()):
        raise Stop("duplicate")
    added = dict(ip=ip, pin=pin, name=name, auto=False)
    store_phones({**items, pin: added}, previous=items)
    return dict(state="changed", name=name, enabled=True)


def choices_for(items):
    return [dict(name=p["name"], auto=p["auto"]) for p in items.values()]


def readiness():
    return pairing().with_name("phone-wifi.json")


def enabled_wifi():
    try:
        with os.fdopen(os.open(readiness(), os.O_NOFOLLOW | os.O_RDONLY | os.O_NONBLOCK)) as src:
            value = json.loads(src.read(2048))
        if isinstance(value, list):
            return [v for v in value if isinstance(v, str) and re.fullmatch("[0-9a-fA-F-]{36}", v)][:16]
    except (OSError, ValueError):
        pass
    return []


def wifi(expected):
    if not expected[2] or not (Path("/sys/class/net") / expected[0] / "wireless").exists():
        return False
    try:
        kind = cli("/usr/bin/nmcli", "-g", "802-11-wireless-security.key-mgmt", "connection", "show", "uuid", expected[2])
    except (OSError, subprocess.SubprocessError):
        return False
    return kind in ("wpa-psk", "sae", "wpa-eap", "wpa-eap-suite-b-192")


def downloads():
    return (Path.home() / "Downloads").resolve() / "kuwai"


async def transfer(job, source, local, answer):
    if job["mode"] in ("receive", "ready"):
        from kuwai_receive import Receiver
        known = phones()
        pins = [p["pin"] for p in known.values() if p["auto"]]
        paired = {pin: item["name"] for pin, item in known.items()}
        return await Receiver(local, downloads(), answer, pins, paired, job["mode"] == "ready").serve(expected=job.get("expected"))
    if job["mode"] in ("nearby", "browser"):
        return await Nearby(local, source, answer, downloads()).serve()
    if job["mode"] not in ("phone", "add"):
        raise Stop("file")
    items = phones()
    known = None
    if job.get("target") and not items:
        raise Stop("device")
    if job["mode"] != "add" and items:
        if job.get("target"):
            known = next((item for item in items.values() if item["name"] == job["target"]), None)
            if not known:
                raise Stop("device")
        elif len(items) == 1:
            known = next(iter(items.values()))
        else:
            emit("picker", phones=choices_for(items))
            choice = (await answer()).get("action")
            known = next((item for item in items.values() if item["name"] == choice), None)
            if not known:
                raise Stop("device")
    trusted = bool(known and job.get("trusted_wifi"))
    verified = None
    if not known:
        if len(items) >= 4:
            raise Stop("full")
        emit("pair")
        ip = peer_ip((await answer()).get("ip", ""), local)
        pin = await asyncio.wait_for(identify(ip, 53317, local_addr=(str(local.ip), 0)), 7)
        emit("verify", ip=ip, fingerprint=pin)
        reply = await answer()
        if reply.get("action") != "pair":
            return {"state": "refused"}
        paired = remember_phone(items, ip, pin, reply.get("name") or f"Phone {len(items) + 1}")
        if job["mode"] == "add":
            return paired
    else:
        pin = known["pin"]
        try:
            ip = peer_ip(known["ip"], local)
            if trusted:
                verified = await asyncio.wait_for(peer_certificate(ip, 53317, local_addr=(str(local.ip), 0)), 1.5)
                actual = hashlib.sha256(verified).hexdigest()
            else:
                actual = await asyncio.wait_for(identify(ip, 53317, local_addr=(str(local.ip), 0)), 1.5)
            if not secrets.compare_digest(actual, pin):
                raise Stop("identity")
        except (OSError, TimeoutError, Stop):
            from kuwai_receive import find_phone
            emit("finding")
            if (await answer()).get("action") != "find":
                raise Stop("address")
            verified = None
            ip = await find_phone(local, pin, job.get("expected"), answer)
            store_phones({**items, pin: dict(known, ip=ip)}, previous=items)
    import aiohttp
    try:
        return await send_phone(source, ip, pin, answer, local_addr=(str(local.ip), 0), text=job.get("text", ""),
                                trusted=trusted, verified=verified)
    except aiohttp.ServerFingerprintMismatch:
        raise Stop("identity") from None


def cli(*args):
    return subprocess.run(args, capture_output=True, timeout=6, text=True, check=True).stdout.strip()


def paired_device():
    devices = cli("kdeconnect-cli", "-a", "--id-only").splitlines()
    if len(devices) != 1 or not re.fullmatch("[a-zA-Z0-9_-]+", devices[0]):
        raise Stop("device")
    return devices[0]


def kde(action):
    device = paired_device()
    if action == "battery":
        level = cli("busctl", "--user", "get-property", "org.kde.kdeconnect",
                    "/modules/kdeconnect/devices/" + device + "/battery", "org.kde.kdeconnect.device.battery", "charge")
        if not re.fullmatch(r"[iu] (?:100|[1-9]?[0-9])", level):
            raise Stop("device")
        return dict(state="battery", level=int(level.split()[1]))
    cli("kdeconnect-cli", "-d", device, {"ring": "--ring", "clipboard": "--send-clipboard"}[action])
    return {"state": "requested"}


PLUGINS = {
    "kdeconnect_notifications": "Notifications and replies",
    "kdeconnect_mpriscontrol": "Desktop media controls",
    "kdeconnect_mprisremote": "Phone media",
    "kdeconnect_clipboard": "Clipboard sync",
    "kdeconnect_battery": "Battery",
    "kdeconnect_findmyphone": "Find my phone",
}


async def plugins(answer):
    device = paired_device()
    target = ("org.kde.kdeconnect", "/modules/kdeconnect/devices/" + device, "org.kde.kdeconnect.device")

    def prop(key):
        return json.loads(cli("busctl", "--user", "--json=short", "get-property", *target, key))["data"]

    def enabled(key):
        value = cli("busctl", "--user", "call", *target, "isPluginEnabled", "s", key)
        if value not in ("b true", "b false"):
            raise Stop("device")
        return value == "b true"

    supported = prop("supportedPlugins")
    available = {key: enabled(key) for key in PLUGINS if key in supported}
    if not available:
        raise Stop("device")
    emit("plugins", device=clean(prop("name"))[:48],
         items=[dict(key=k, title=PLUGINS[k], enabled=v) for k, v in available.items()])
    key = (await answer()).get("action")
    if key not in available or paired_device() != device or enabled(key) != available[key]:
        raise Stop("device")
    cli("busctl", "--user", "call", *target, "setPluginEnabled", "sb", key, "false" if available[key] else "true")
    if enabled(key) == available[key]:
        raise Stop("device")
    return dict(state="changed", name=PLUGINS[key], enabled=not available[key])


async def run(job, answer):
    mode = job["mode"]
    if mode == "rotate":
        if not phones():
            raise Stop("device")
        ensure_identity(rotate=True)
        return dict(state="changed", name="New identity", enabled=True)
    if mode == "remember":
        target = job["target"]
        return remember_phone(phones(), target["ip"], target["pin"], target["name"])
    if mode == "disable":
        readiness().unlink(missing_ok=True)
        return dict(state="changed", name="Always ready", enabled=False)
    if mode in ("auto", "forget"):
        items = phones()
        item = next((item for item in items.values() if item["name"] == job.get("target")), None)
        if not item:
            raise Stop("device")
        if mode == "forget":
            store_phones({k: v for k, v in items.items() if k != item["pin"]}, previous=items)
            return {"state": "forgot"}
        item = dict(item, auto=not item["auto"])
        store_phones({**items, item["pin"]: item}, previous=items)
        return dict(state="changed", name="Auto-accept from " + item["name"], enabled=item["auto"])
    if mode == "list":
        return dict(state="choose", phones=choices_for(phones()))
    if mode in ("options", "revoke"):
        from kuwai_firewall import removals, revoke
        permission = await revoke(job["target"]) if mode == "revoke" else ""
        return dict(state="options", rules=removals(), permission=permission,
                    phones=choices_for(phones()), ready=bool(enabled_wifi()), kde=bool(shutil.which("kdeconnect-cli")),
                    settings=bool(shutil.which("kdeconnect-settings")))
    if mode == "paste":
        mode = "phone"
        job = dict(mode=mode, text=await clipboard_text())
    if mode == "shot":
        paths = [newest()]
        if not phones():
            return dict(state="choose", paths=paths)
        emit("selected", paths=paths)
        mode = "phone"
        job = dict(mode=mode, paths=paths)
    if mode == "note":
        text = job.get("text", "")
        if not 0 < len(text.encode()) <= 65536:
            raise Stop("size")
        folder = pairing().parent / "notes"
        folder.mkdir(mode=0o700, parents=True, exist_ok=True)
        with tempfile.NamedTemporaryFile(mode="w", dir=folder, prefix="Note-", suffix=".txt", delete=False) as note:
            note.write(text)
        return dict(state="kept", paths=[note.name])
    with ExitStack() as stack:
        control = mode in ("ring", "clipboard", "battery", "plugins")
        source = None if control or mode in ("receive", "ready", "browser", "add") else payload(job, stack)
        choices = links()
        index = 0
        if mode == "ready":
            trusted = enabled_wifi()
            for index, choice in enumerate(choices):
                expected = network(choice)
                if wifi(expected) and expected[2] in trusted:
                    break
            else:
                return dict(state="offline")
        while mode != "ready":
            expected = network(choices[index])
            if mode == "phone" and len(choices) == 1 and phones() and wifi(expected) and expected[2] in enabled_wifi():
                if network(choices[index]) != expected:
                    raise Stop("network")
                emit("trusted")
                break
            device, local, _, label = expected
            description = f"{label} · {device}" if device != label else device
            emit("trust", network=f"{description} · {local.network}", name=summary(source)[0] if source else "",
                 total=summary(source)[1] if source else 0, countFiles=len(job.get("paths", [])),
                 wifi=mode == "receive" and wifi(expected), position=index + 1, connections=1 if control else len(choices))
            action = (await answer()).get("action")
            if action == "next" and not control and len(choices) > 1:
                index = (index + 1) % len(choices)
                continue
            if expected != network(choices[index]):
                raise Stop("network")
            if action == "always" and mode == "receive" and wifi(expected):
                from kuwai_shelf import save as remember
                remember(readiness(), list(dict.fromkeys([expected[2], *enabled_wifi()]))[:16])
            elif action != "trust":
                raise Stop("network")
            break
        if control and mode != "plugins":
            return kde(mode)
        job = dict(job, expected=expected, device=expected[0], trusted_wifi=wifi(expected) and expected[2] in enabled_wifi())
        watch = asyncio.create_task(guard(expected))
        task = asyncio.create_task(plugins(answer) if mode == "plugins" else transfer(job, source, expected[1], answer))
        try:
            done, _ = await asyncio.wait([watch, task], return_when=asyncio.FIRST_COMPLETED)
            return await (watch if watch in done else task)
        finally:
            for pending in (watch, task):
                pending.cancel()
            await asyncio.gather(watch, task, return_exceptions=True)


async def main():
    asyncio.get_running_loop().add_signal_handler(signal.SIGTERM, asyncio.current_task().cancel)
    stream = asyncio.StreamReader(limit=512000)
    await asyncio.get_running_loop().connect_read_pipe(lambda: asyncio.StreamReaderProtocol(stream), sys.stdin)

    async def answer():
        line = await asyncio.wait_for(stream.readline(), 300)
        if not line:
            raise Stop("incomplete")
        return json.loads(line)

    try:
        async with asyncio.timeout(86400):
            result = await run(await answer(), answer)
            emit(**result)
    except asyncio.CancelledError:
        return
    except Stop as e:
        emit("failed", reason=str(e))
    except TimeoutError:
        emit("failed", reason="expired")
    except ImportError:
        emit("failed", reason="setup")
    except FileNotFoundError as e:
        emit("failed", reason="setup" if e.filename in ("openssl", "qrencode") else "file")
    except Exception:
        emit("failed", reason="connection")


if __name__ == "__main__":
    asyncio.run(main())
