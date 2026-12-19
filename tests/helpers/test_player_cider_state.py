import json
import os
import subprocess
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
PLAYER = ROOT / "bin" / "kuwai-player"


def fake_bin(tmp_path, curl_body, curl_status=0):
    b = tmp_path / "bin"
    b.mkdir()
    (b / "secret-tool").write_text("#!/bin/sh\nexit 1\n")
    (b / "curl").write_text("#!/bin/sh\ncat \"$FAKE_BODY\"\nprintf '\\n200'\nexit \"$FAKE_STATUS\"\n")
    for f in b.iterdir():
        f.chmod(0o755)
    body = tmp_path / "body.json"
    body.write_text(curl_body)
    env = {"PATH": f"{b}:/usr/bin:/bin", "HOME": str(tmp_path), "FAKE_BODY": str(body), "FAKE_STATUS": str(curl_status)}
    return env


def run(env):
    return subprocess.run([str(PLAYER), "cider", "state"], env=env, capture_output=True, text=True, timeout=10)


def test_state_reads_love_and_library(tmp_path):
    info = {"name": "A Song", "artistName": "Someone", "inFavorites": True, "inLibrary": False, "playParams": {"id": "1"}}
    r = run(fake_bin(tmp_path, json.dumps({"status": "ok", "info": info})))
    assert r.returncode == 0, r.stderr
    assert json.loads(r.stdout) == {"title": "A Song", "artist": "Someone", "loved": True, "library": False}


def test_state_missing_fields_are_false(tmp_path):
    r = run(fake_bin(tmp_path, json.dumps({"info": {"name": "Other"}})))
    assert r.returncode == 0, r.stderr
    assert json.loads(r.stdout) == {"title": "Other", "artist": "", "loved": False, "library": False}


def test_state_when_cider_is_away(tmp_path):
    r = run(fake_bin(tmp_path, "", curl_status=7))
    assert r.returncode == 2
    assert r.stdout == ""
    assert "isn't answering" in r.stderr


def test_state_unreadable_answer(tmp_path):
    r = run(fake_bin(tmp_path, "<html>"))
    assert r.returncode == 1
    assert r.stdout == ""


def bridge(monkeypatch):
    monkeypatch.syspath_prepend(str(ROOT / "lib"))
    import kuwai_cider
    return kuwai_cider


def test_cider_v2_track_with_artwork_and_song_link(tmp_path):
    data = {"name":"Daylight", "artistName":"Example", "inFavorites":True, "inLibrary":True,
            "url":"https://music.apple.com/us/album/sample/131413?i=1234567",
            "artwork":{"url":"https://is1-ssl.mzstatic.com/cover/{w}x{h}bb.jpg"}}
    result = run(fake_bin(tmp_path, json.dumps({"data":data})))
    assert result.returncode == 0
    assert json.loads(result.stdout) == dict(title="Daylight", artist="Example", loved=True, library=True,
                                              url=data["url"], art=data["artwork"]["url"])


def test_missing_metadata_and_untrusted_cover_are_never_used(monkeypatch):
    import pytest
    c = bridge(monkeypatch)
    for data in [None, {}, {"nowPlaying":None}]:
        with pytest.raises(c.Problem) as err:
            c.track({"data":data})
        assert err.value.code == 6
    out = c.track({"data":{"name":"Sample","url":"https://music.apple.com.evil.example/song/123",
                            "artwork":{"url":"https://is1-ssl.mzstatic.com@other.example/album.jpg"}}})
    assert "url" not in out and "art" not in out
    assert c.track({"data":{"name":"Sample","playParams":{"kind":"song","id":"1234567"}}})["url"].endswith("/song/1234567")


def test_v2_favorites_and_library_require_the_correct_method(monkeypatch):
    c = bridge(monkeypatch)
    actions = []
    monkeypatch.setattr(c,"keyring",lambda:b"fake")
    monkeypatch.setattr(c,"request",lambda method, path, token, body=None: actions.append((method,path)))
    for action in ["love", "unlove", "library"]:
        c.main(action)
    assert actions == [("POST","v2/library/now-playing/love"), ("DELETE","v2/library/now-playing/rating"),
                       ("POST","v2/library/now-playing/add")]


def test_no_replay_on_denial_or_timeout_and_token_never_in_argv(monkeypatch):
    import pytest
    c = bridge(monkeypatch)
    monkeypatch.setattr(c,"keyring",lambda:b"example-private")
    calls = []
    def send(argv, **opts):
        assert "example-private" not in repr(argv)
        assert opts["input"] == b"apptoken: example-private\n"
        assert "--noproxy" in argv and "-q" in argv
        calls.append(argv)
        return subprocess.CompletedProcess(argv, 0, b'{"error":"UNAUTHORIZED_APP_TOKEN"}\n403')
    monkeypatch.setattr(c.subprocess,"run",send)
    with pytest.raises(c.Problem) as err:
        c.main("love")
    assert err.value.code == 3 and len(calls) == 1


def test_legacy_api_fallback_only_for_missing_endpoint(monkeypatch, capsys):
    c = bridge(monkeypatch)
    calls = []
    def request(method, path, token):
        calls.append(path)
        if path.startswith("v2/"):
            raise c.Problem(5,"missing")
        return {"info":{"name":"Legacy"}}
    monkeypatch.setattr(c,"keyring",lambda:b"")
    monkeypatch.setattr(c,"request",request)
    c.main("state")
    assert calls == ["v2/playback/now-playing","v1/playback/now-playing"]
    assert json.loads(capsys.readouterr().out)["title"] == "Legacy"


def test_connect_requests_minimal_scopes_and_keeps_tokens_off_argv(monkeypatch,capsys):
    c = bridge(monkeypatch)
    calls = []
    class Connection:
        status = 200
        def __init__(self, host, port, **kw):
            assert (host, port) == ("127.0.0.1",10767)
        def request(self, method, path, body, headers):
            assert (method, path) == ("POST", "/api/v2/auth/request")
            assert json.loads(body) == {"app_name":"Kuwai","scopes":["playback","library"]}
        def getresponse(self):
            return self
        def read(self, limit):
            return b'{"data":{"token":"fake-test-secret","scopes":["playback","library"]}}'
        def close(self):
            pass
    def save(argv, **opts):
        assert "fake-test-secret" not in repr(argv)
        assert opts["input"] == b"fake-test-secret"
        assert "secret-tool" in argv and "store" in argv
        calls.append("saved")
        return subprocess.CompletedProcess(argv,0)
    monkeypatch.setattr(c.http.client,"HTTPConnection",Connection)
    monkeypatch.setattr(c.subprocess,"run",save)
    c.connect()
    assert "fake-test-secret" not in str(capsys.readouterr())
    import pytest
    Connection.status = 403
    with pytest.raises(c.Problem):
        c.connect()
    assert calls == ["saved"]


def test_apple_link_is_copied_exactly_without_video_timestamp(tmp_path):
    bin_dir = tmp_path / "bin"
    bin_dir.mkdir()
    stub = bin_dir / "wl-copy"
    stub.write_text('#!/bin/sh\ncat > "$HOME/mock-copy"\n')
    stub.chmod(0o755)
    url = "https://music.apple.com/us/album/example/123456?i=789123"
    r = subprocess.run([str(PLAYER), "link", url, "99"], capture_output=True,
                       env={"PATH": f"{bin_dir}:/usr/bin:/bin", "HOME": str(tmp_path)}, timeout=5)
    assert r.returncode == 0 and (tmp_path/"mock-copy").read_text() == url
