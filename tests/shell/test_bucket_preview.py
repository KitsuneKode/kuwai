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
                                    "64:ff9b::7f00:1", "224.1.1.1", "ff02::1"])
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
