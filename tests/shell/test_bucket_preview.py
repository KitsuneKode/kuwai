import json
import socket
import threading
from http.server import BaseHTTPRequestHandler, HTTPServer

import pytest
import kuwai_bucket_preview as p
import kuwai_bucket_job as job
import kuwai_buckets as b


@pytest.mark.parametrize("address", ["127.0.0.1", "0.0.0.0", "10.1.2.3", "172.17.0.2", "169.254.169.254",
                                    "192.168.0.1", "100.64.0.1", "::1", "fe80::1", "fc00::", "::ffff:127.0.0.1",
                                    "64:ff9b::7f00:1", "fec0::1", "224.1.1.1", "ff02::1"])
def test_private(address):
    assert not p.public(address)


def test_hostile_server():
    seen = []
    class Handler(BaseHTTPRequestHandler):
        def do_GET(self):
            seen.append((self.path, self.headers))
            self.send_response(302 if self.path == "/redirect" else 200)
            self.send_header("Location", "http://private.test/secret")
            self.send_header("Set-Cookie", "private=never")
            self.send_header("Content-Type", "text/html")
            self.end_headers()
            self.wfile.write(b'<title>Good</title><script>Bad</script><p>Read me</p><meta property="og:image" content="/bad">')

    with HTTPServer(("127.0.0.1", 0), Handler) as server:
        thread = threading.Thread(target=server.serve_forever, daemon=True)
        thread.start()
        def resolve(host, port, **kwargs):
            ip = "127.0.0.1" if host == "test.org" else "10.0.0.1"
            return socket.getaddrinfo(ip, server.server_port, **kwargs)
        def local(url, limit):
            return p.download(url, limit, resolve, lambda addr: addr == "127.0.0.1")
        try:
            with pytest.raises(ValueError):
                p.download("http://test.org", 512, resolve)
            assert not seen
            with pytest.raises(ValueError):
                local("http://test.org/redirect", 512)
            with pytest.raises(ValueError):
                local("http://test.org/huge", 20)
            fields, image = p.capture("http://test.org/", local)
            assert fields["title"] == "Good" and fields["readable"] == "Read me" and not image
            assert [x for x, h in seen] == ["/redirect", "/huge", "/", "/bad"]
            assert all("Cookie" not in h and h["User-Agent"] == "LinkPreview/1.0" for x, h in seen)
        finally:
            server.shutdown()
            thread.join()


def test_public_post():
    def fake(url, limit):
        assert url.startswith("https://publish.twitter.com/oembed?") and "tracking" not in url
        return url, "application/json", json.dumps({"author_name": "A", "html": "<p>Public</p>"}).encode()
    assert p.capture("https://x.com/a/status/20?tracking=true", fake)[0]["readable"] == "Public"


def test_offline(monkeypatch, tmp_path):
    monkeypatch.setenv("XDG_DATA_HOME", str(tmp_path))
    store = b.Store()
    with store.edit() as state:
        state["fetch"] = True
    uid, = job.run(dict(op="save", text="https://example.org"), store)["pending"]
    def fail(url):
        raise TimeoutError
    monkeypatch.setattr(p, "timed", fail)
    job.preview(store, uid)
    assert store.read()["items"][0]["status"] == "failed"
    monkeypatch.setattr(p, "timed", lambda url: ({"title": "Online"}, None))
    job.preview(store, uid, True)
    assert store.read()["items"][0]["title"] == "Online"
    assert not job.run(dict(op="save", text="https://example.org"), store)["pending"]


def test_offer_and_one_pass_across_pages(monkeypatch, tmp_path):
    monkeypatch.setenv("XDG_DATA_HOME", str(tmp_path))
    store = b.Store()
    with store.edit() as state:
        b.add(state, "templates", [dict(url="https://other.example")], "Phone")
        b.add(state, "inbox", [dict(text="Notes")], "Phone")
    assert not job.run(dict(op="page"), store)["offer"]
    with store.edit() as state:
        missing, failed, saved = b.add(state, "inbox", [dict(url=f"https://site.test/{i}") for i in range(3)], "Phone")
        failed["status"] = "failed"
        saved.update(status="saved", title="Already saved")
        b.add(state, "inbox", [dict(text="Notes")] * 61, "Phone")
    assert job.run(dict(op="page", query="Notes"), store)["offer"]
    def change(action, value=True):
        return job.run(dict(op="change", key="inbox", action=action, value=value), store)
    change("dismiss")
    assert not job.run(dict(op="page"), b.Store())["offer"] and not store.read()["fetch"]
    assert change("fetch")["backfill"] == [failed["id"], missing["id"]]
    assert not change("fetch")["backfill"]
    assert not job.run(dict(op="page"), store)["offer"]
    calls = []
    def capture(url):
        calls.append(url)
        return {"title": "Found"}, None
    monkeypatch.setattr(p, "timed", capture)
    def preview(item):
        job.run(dict(op="preview", id=item["id"], key="inbox", explicit=True), store)
    preview(failed)
    preview(failed)
    with store.edit() as state:
        b.get(state, "inbox", missing["id"])["bucket"] = "templates"
    preview(missing)
    change("fetch", False)
    preview(saved)
    assert calls == [failed["url"]]
    assert b.get(store.read(), "inbox", failed["id"])["title"] == "Found"


def answer(*replies, seen=None):
    import io
    queue = list(replies)
    class Socket:
        def __init__(self, *args):
            pass
        def settimeout(self, seconds):
            pass
        def connect(self, address):
            self.address = address
        def getpeername(self):
            return self.address
        def sendall(self, data):
            (seen if seen is not None else []).append(data)
        def makefile(self, mode):
            return io.BytesIO(queue.pop(0))
        def close(self):
            pass
    return Socket


def route(monkeypatch, own, peer, *replies, seen=None):
    monkeypatch.setattr(p, "own", lambda family, address: own, raising=False)
    monkeypatch.setattr(p.socket, "socket", answer(*replies, seen=seen))
    monkeypatch.setattr(p.ssl, "create_default_context", lambda: type("Tls", (), {"wrap_socket": lambda self, s, server_hostname: s})())
    family = socket.AF_INET6 if ":" in peer else socket.AF_INET
    return lambda host, port, **kwargs: [(family, socket.SOCK_STREAM, 6, "", (peer, port))]


OK = b"HTTP/1.1 200 OK\r\nContent-Type: text/html\r\nContent-Length: 2\r\n\r\nok"


@pytest.mark.parametrize("own,peer", [("2a00:1450:4001:801::5", "2a00:1450:4001:801::1"), ("2a00:1450:4001:801::5", "2a00:1450:4001:8ff::1"),
                                      ("8.8.8.8", "8.8.8.8"), ("8.8.8.8", "8.8.8.1")])
def test_never_the_same_network_by_its_public_address(monkeypatch, own, peer):
    seen = []
    resolve = route(monkeypatch, own, peer, OK, seen=seen)
    with pytest.raises(ValueError):
        p.download("http://router.test/", 512, resolve)
    assert not seen


def test_a_site_sees_its_own_name_and_only_web_ports(monkeypatch):
    seen = []
    resolve = route(monkeypatch, "192.168.1.5", "8.8.8.8", OK, OK, seen=seen)
    p.download("https://site.test/", 512, resolve)
    assert b"\r\nHost: site.test\r\n" in seen[0]
    p.download("http://site.test:8080/", 512, resolve)
    for port in (22, 25, 445, 631):
        with pytest.raises(ValueError):
            p.download(f"http://site.test:{port}/", 512, resolve)
    assert len(seen) == 2


def test_a_bad_picture_keeps_the_words():
    import struct
    import zlib
    head = b"IHDR" + struct.pack(">IIBBBBB", 60000, 60000, 8, 2, 0, 0, 0)
    bomb = b"\x89PNG\r\n\x1a\n" + struct.pack(">I", 13) + head + struct.pack(">I", zlib.crc32(head)) + struct.pack(">I", 0) + b"IDAT" + struct.pack(">I", zlib.crc32(b"IDAT"))
    def fetch(url, limit):
        if url.endswith("/i"):
            return url, "image/png", bomb
        return url, "text/html", b"<title>Good</title><meta property='og:image' content='/i'>"
    fields, image = p.capture("https://site.test/", fetch)
    assert fields["title"] == "Good" and image is None


def test_a_heavy_page_still_has_a_title():
    def fetch(url, limit):
        raw = b"<title>Video</title><script>" + b"x" * 1500000 + b"</script><p>About"
        if len(raw) > limit:
            raise ValueError
        return url, "text/html", raw
    fields, _ = p.capture("https://video.test/watch", fetch)
    assert fields["title"] == "Video" and fields["readable"] == "About"


def test_turning_previews_off_says_so(monkeypatch, tmp_path):
    monkeypatch.setenv("XDG_DATA_HOME", str(tmp_path))
    store = b.Store()
    uid, = job.run(dict(op="save", text="https://example.org"), store)["ids"]
    monkeypatch.setattr(p, "timed", lambda url: pytest.fail("fetched while off"))
    assert job.preview(store, uid) == {"off": True}


@pytest.mark.parametrize("content_type,body,title,words", [
    ("text/html; charset=windows-1252", b"<meta charset=utf-8><title>Caf\xe9</title><p>\x801", "Café", "€1"),
    ("text/plain; charset=iso-8859-1", b"Cr\xe8me", "", "Crème"),
    ("text/html", '<META charset="shift_jis"><title>東京</title><p>日本'.encode("shift_jis"), "東京", "日本"),
    ("text/html", b"<meta content='text/html; charset=windows-1252' http-equiv='Content-Type'><p>\x93Hi\x94", "", "“Hi”"),
    ("text/html", b"<meta charset=unicode_escape><title>\\u0041</title><p>\\n", r"\u0041", r"\n"),
    ("text/html", b"<meta charset=base64><title>Readable</title><p>Hi", "Readable", "Hi"),
])
def test_preview_page_charset(monkeypatch, content_type, body, title, words):
    reply = b"HTTP/1.1 200 OK\r\nContent-Type: " + content_type.encode() + b"\r\n\r\n" + body
    resolve = route(monkeypatch, "192.168.1.5", "8.8.8.8", reply)
    fields, _ = p.capture("http://site.test", lambda url, limit: p.download(url, limit, resolve))
    assert fields["title"] == title and fields["readable"] == words
