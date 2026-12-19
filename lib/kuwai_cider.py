"""Kuwai's Cider bridge. Only loopback receives the keyring credential."""
import http.client
import json
import re
import subprocess
import sys
from urllib.parse import urlsplit

BASE = "http://127.0.0.1:10767/api/"
ACTIONS = {
    "love": ("POST", "v2/library/now-playing/love", "/set-rating", {"rating": 1}),
    "unlove": ("DELETE", "v2/library/now-playing/rating", "/set-rating", {"rating": 0}),
    "library": ("POST", "v2/library/now-playing/add", "/add-to-library", None),
}


class Problem(Exception):
    def __init__(self, code, message):
        super().__init__(message)
        self.code = code


def keyring():
    try:
        r = subprocess.run(["setpriv", "--pdeathsig", "KILL", "--", "secret-tool", "lookup", "service", "kuwai-cider"],
                           stdin=subprocess.DEVNULL, capture_output=True, timeout=3)
        return r.stdout.strip() if r.returncode == 0 else b""
    except (OSError, subprocess.TimeoutExpired):
        return b""


def request(method, path, token, body=None):
    if any(c < 33 or c > 126 for c in token):
        raise Problem(3, "Reconnect Cider in Now Playing")
    args = ["setpriv", "--pdeathsig", "KILL", "--", "curl", "-q", "--noproxy", "*", "-s",
            "--max-time", "4", "--max-filesize", "1048576", "-X", method, "-w", "\n%{http_code}", BASE + path]
    if token:
        args += ["-H", "@-"]
    if body is not None:
        args += ["-H", "Content-Type: application/json", "--data", json.dumps(body)]
    try:
        run = subprocess.run(args, input=b"apptoken: " + token + b"\n" if token else b"", capture_output=True, timeout=5)
    except (OSError, subprocess.TimeoutExpired):
        run = None
    if not run or run.returncode:
        raise Problem(2, "Cider isn't answering. Open it and check its connection settings.")
    raw, _, code = run.stdout.rpartition(b"\n")
    if not re.fullmatch(rb"\d{3}", code):
        raise Problem(1, "Cider's answer wasn't readable")
    status = int(code)
    if status in (401, 403):
        raise Problem(3, "Reconnect Cider in Now Playing")
    if status == 429:
        raise Problem(4, "Cider is busy. Try again later.")
    if status in (404, 405):
        raise Problem(5, "This action isn’t available")
    if not 200 <= status < 300:
        raise Problem(1, "Cider couldn’t do that")
    if not raw.strip():
        return {}
    try:
        data = json.loads(raw)
    except (ValueError, UnicodeError):
        raise Problem(1, "Cider's answer wasn't readable") from None
    if isinstance(data, dict) and (data.get("error") or data.get("status") == "error"):
        raise Problem(1, "Cider couldn’t do that")
    return data


def connect():
    conn = http.client.HTTPConnection("127.0.0.1", 10767, timeout=125)
    try:
        conn.request("POST", "/api/v2/auth/request",
                     json.dumps({"app_name": "Kuwai", "scopes": ["playback", "library"]}),
                     {"Content-Type": "application/json"})
        r = conn.getresponse()
        if r.status == 409:
            raise Problem(4, "Finish the open request in Cider first")
        if r.status == 429:
            raise Problem(4, "Please wait before reconnecting")
        if r.status in (403, 408):
            raise Problem(3, "Connection cancelled or expired")
        if not 200 <= r.status < 300:
            raise Problem(1, "Cider couldn’t start pairing")
        reply = json.loads(r.read(65537))
        data = reply.get("data") if isinstance(reply, dict) else None
        tok = data.get("token") if isinstance(data, dict) else None
        if not isinstance(tok, str) or not re.fullmatch(r"[!-~]{1,4096}", tok):
            raise Problem(1, "Cider didn’t return a usable connection")
        scopes = data.get("scopes")
        if not isinstance(scopes, list) or "playback" not in scopes:
            raise Problem(3, "Playback access is needed to read the current song")
        saved = subprocess.run(["setpriv", "--pdeathsig", "KILL", "--", "secret-tool", "store",
                                "--label", "Cider app token (kuwai)", "service", "kuwai-cider"],
                               input=tok.encode(), capture_output=True, timeout=15)
        if saved.returncode != 0:
            raise Problem(1, "Unlock the keyring to save this connection")
        print("Cider connected" if "library" in scopes else "Connected without library controls")
    except (http.client.HTTPException, ValueError, OSError, subprocess.TimeoutExpired):
        raise Problem(2, "Couldn’t connect. Open Cider and check its connection settings.") from None
    finally:
        conn.close()


def https(value, domain):
    if not isinstance(value, str) or len(value) > 4096 or re.search(r"[\s\\\x00-\x1f]", value):
        return ""
    try:
        u = urlsplit(value)
        host = u.hostname or ""
        if u.scheme == "https" and not u.username and not u.password and u.port in (None, 443):
            if host == domain or (domain == "mzstatic.com" and host.endswith("." + domain)):
                return value
    except ValueError:
        pass
    return ""


def track(payload):
    if not isinstance(payload, dict):
        raise Problem(1, "Cider's answer wasn't readable")
    data = payload.get("data", payload.get("info", payload))
    if isinstance(data, dict):
        data = data.get("nowPlaying", data)
    if not isinstance(data, dict) or not data:
        raise Problem(6, "Nothing playing in Cider")
    attrs = data.get("attributes")
    item = {**data, **attrs} if isinstance(attrs, dict) else data
    if not isinstance(item.get("name"), str) or not item["name"].strip():
        raise Problem(6, "Nothing playing in Cider")
    out = {"title": item["name"], "artist": str(item.get("artistName") or ""),
           "loved": item.get("inFavorites") is True or item.get("rating") == 1,
           "library": item.get("inLibrary") is True}
    art = item.get("artwork")
    image = https(art.get("url") if isinstance(art, dict) else art, "mzstatic.com")
    if image:
        out["art"] = image
    link = https(item.get("url"), "music.apple.com") or https(item.get("shareUrl"), "music.apple.com")
    params = item.get("playParams") or {}
    if isinstance(params, dict):
        song = str(params.get("catalogId") or params.get("id") or item.get("id") or "")
        if not link and re.fullmatch(r"[0-9]{5,24}", song) and params.get("kind", item.get("type", "songs")) in ("song", "songs"):
            link = "https://music.apple.com/song/" + song
    if link:
        out["url"] = link
    return out


def main(action):
    if action == "connect":
        connect()
        return
    if action not in ("state", "alive", *ACTIONS):
        raise Problem(64, "usage: kuwai player cider connect|state|alive|love|unlove|library")
    token = keyring()
    if action in ACTIONS:
        method, path, old, body = ACTIONS[action]
        try:
            request(method, path, token)
        except Problem as e:
            if e.code != 5:
                raise
            request("POST", "v1/playback" + old, token, body)
        return
    try:
        data = request("GET", "v2/playback/" + ("state" if action == "alive" else "now-playing"), token)
    except Problem as e:
        if e.code != 5:
            raise
        data = request("GET", "v1/playback/" + ("active" if action == "alive" else "now-playing"), token)
    if action == "state":
        print(json.dumps(track(data), ensure_ascii=False))


if __name__ == "__main__":
    try:
        main(sys.argv[1] if len(sys.argv) == 2 else "")
    except Problem as e:
        print(e, file=sys.stderr)
        sys.exit(e.code)
