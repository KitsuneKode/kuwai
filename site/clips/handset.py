"""The phone at the other end of a transfer: takes one file the way LocalSend does, over TLS. `handset.py FOLDER ADDRESS`."""
import hashlib
import json
import ssl
import subprocess
import sys
from pathlib import Path

from aiohttp import web

FOLDER, ADDRESS = Path(sys.argv[1]), sys.argv[2]
FOLDER.mkdir(parents=True, exist_ok=True)
KEY, CERT, PAIR = FOLDER / "key", FOLDER / "cert", Path.home() / ".local/state/kuwai/phone.json"
subprocess.run(["openssl", "req", "-x509", "-newkey", "ec", "-pkeyopt", "ec_paramgen_curve:P-256", "-nodes", "-days", "2", "-subj", "/CN=phone",
                "-keyout", KEY, "-out", CERT], capture_output=True, check=True)
PAIR.parent.mkdir(parents=True, exist_ok=True)
PAIR.write_text(json.dumps({"ip": ADDRESS, "pin": hashlib.sha256(ssl.PEM_cert_to_DER_cert(CERT.read_text())).hexdigest()}))
names = {}


async def prepare(request):
    names.update({key: Path(meta["fileName"]).name for key, meta in (await request.json())["files"].items()})
    return web.json_response({"sessionId": "film", "files": {key: "token" for key in names}})


async def upload(request):
    got = await request.read()
    part = FOLDER / "part"
    part.write_bytes(got)
    part.rename(FOLDER / "arrived.png")
    return web.Response()


app = web.Application(client_max_size=50_000_000)
app.router.add_post("/api/localsend/v2/prepare-upload", prepare)
app.router.add_post("/api/localsend/v2/upload", upload)
lock = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
lock.load_cert_chain(CERT, KEY)
web.run_app(app, host=ADDRESS, port=53317, ssl_context=lock, print=lambda _: (FOLDER / "ready").touch())
