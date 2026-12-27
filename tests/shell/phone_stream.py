import asyncio
import contextlib
import os
from pathlib import Path
import resource
import sys
import tempfile
import time

import aiohttp
from aiohttp import web

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "lib"))
import kuwai_phone as phone


async def send(mode, port, pin, path):
    phone.emit = lambda *args, **kwargs: None
    with contextlib.ExitStack() as stack:
        sources = phone.payload({"paths": [path]}, stack)
        started = time.monotonic()
        if mode == "phone":
            result = await phone.send_phone(sources, "127.0.0.1", pin, None, int(port))
            assert result["state"] == "done"
        else:
            async with aiohttp.ClientSession() as client:
                async with client.post(f"https://127.0.0.1:{port}/plain", ssl=aiohttp.Fingerprint(bytes.fromhex(pin)),
                                       data=phone.chunks(sources[0]), headers={"Content-Length": str(sources[0][1])}) as reply:
                    assert reply.status == 200
        elapsed = time.monotonic() - started
        print(mode, sources[0][1], f"{elapsed:.3f}s", f"{sources[0][1] / 2**20 / elapsed:.1f} MiB/s",
              "peak KiB", resource.getrusage(resource.RUSAGE_SELF).ru_maxrss, flush=True)


async def bench(folder):
    async def prepare(req):
        metadata = await req.json()
        return web.json_response({"sessionId": "test", "files": {fid: "test" for fid in metadata["files"]}})

    async def consume(req):
        count = 0
        async for chunk in req.content.iter_chunked(phone.BLOCK):
            count += len(chunk)
        assert count == req.content_length == length
        return web.Response()

    ctx, pin = phone.certificate("127.0.0.1")
    app = web.Application()
    app.router.add_post("/api/localsend/v2/prepare-upload", prepare)
    app.router.add_post("/api/localsend/v2/upload", consume)
    app.router.add_post("/plain", consume)
    runner = web.AppRunner(app, access_log=None)
    await runner.setup()
    try:
        await web.TCPSite(runner, "127.0.0.1", 0, ssl_context=ctx).start()
        with tempfile.TemporaryDirectory(dir=folder) as root:
            path = Path(root) / "sparse"
            for length in (64 * 2**20, 2**31):
                with path.open("wb") as f:
                    f.truncate(length)
                for mode in ("plain", "phone"):
                    worker = await asyncio.create_subprocess_exec(sys.executable, __file__, mode, str(runner.addresses[0][1]),
                                                                   pin, str(path), env=dict(HOME=root, PATH="/usr/bin", TMPDIR=root))
                    assert await worker.wait() == 0
    finally:
        await runner.cleanup()


if __name__ == "__main__":
    asyncio.run(bench(sys.argv[1]) if len(sys.argv) == 2 else send(*sys.argv[1:]))
