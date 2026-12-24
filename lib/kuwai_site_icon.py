"""The icon a website gives itself, fetched once and checked before it is kept."""
import json
import re
import time
import urllib.parse
import urllib.request
from html.parser import HTMLParser

PAGE_LIMIT = 512 * 1024
ICON_LIMIT = 1024 * 1024
WAIT = 5
MOST_TRIES = 5
IN_ALL = 12
AGENT = "Mozilla/5.0 (X11; Linux x86_64) site-icon"


class _Links(HTMLParser):
    def __init__(self):
        super().__init__()
        self.icons = []
        self.manifest = ""

    def handle_starttag(self, tag, attrs):
        if tag != "link":
            return
        got = {k: v or "" for k, v in attrs}
        rel = got.get("rel", "").lower().split()
        href = got.get("href", "").strip()
        if not href:
            return
        if "manifest" in rel:
            self.manifest = self.manifest or href
        elif "apple-touch-icon" in rel or "apple-touch-icon-precomposed" in rel:
            self.icons.append((_side(got.get("sizes", "")) or 180, href))
        elif "icon" in rel:
            self.icons.append((_side(got.get("sizes", "")) or 32, href))


def _side(sizes):
    found = [int(n) for n in re.findall(r"(\d{1,4})x\d{1,4}", str(sizes).lower())]
    return max(found, default=0)


def _score(side):
    return (side < 64, abs(side - 256))


def kind(data):
    if data.startswith(b"\x89PNG\r\n\x1a\n"):
        return ".png"
    if data[:4] == b"RIFF" and data[8:12] == b"WEBP":
        return ".webp"
    if data.startswith(b"\xff\xd8\xff"):
        return ".jpg"
    if data.startswith(b"\x00\x00\x01\x00"):
        return ".ico"
    return ""


def _allowed(link, page):
    a, b = urllib.parse.urlsplit(link), urllib.parse.urlsplit(page)
    if a.username or a.password or not a.hostname:
        return False
    return a.scheme == "https" or (a.scheme == "http" and a.netloc == b.netloc)


class _Careful(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        if not _allowed(newurl, req.full_url):
            return None
        return super().redirect_request(req, fp, code, msg, headers, newurl)


def _get(url, limit):
    opener = urllib.request.build_opener(_Careful())
    with opener.open(urllib.request.Request(url, headers={"User-Agent": AGENT}), timeout=WAIT) as r:
        data = r.read(limit + 1)
        if len(data) > limit:
            raise ValueError("too large")
        return data, r.geturl()


def _from_manifest(link, get):
    try:
        data, at = get(link, PAGE_LIMIT)
        icons = json.loads(data).get("icons") or []
        return [(_side(i.get("sizes", "")) or 192, urllib.parse.urljoin(at, i["src"]))
                for i in icons if isinstance(i, dict) and isinstance(i.get("src"), str)
                and "monochrome" not in str(i.get("purpose", ""))]
    except (OSError, ValueError, AttributeError, TypeError):
        return []


def find(url, get=_get):
    """(bytes, extension) of the best picture the site offers, or None."""
    choices, at, until = [], url, time.monotonic() + IN_ALL
    try:
        page, at = get(url, PAGE_LIMIT)
        links = _Links()
        links.feed(page.decode("utf-8", "replace"))
        choices = [(side, urllib.parse.urljoin(at, href)) for side, href in links.icons]
        if links.manifest:
            manifest = urllib.parse.urljoin(at, links.manifest)
            if _allowed(manifest, at):
                choices += _from_manifest(manifest, get)
    except (OSError, ValueError):
        pass
    choices.sort(key=lambda c: _score(c[0]))
    usual = [urllib.parse.urljoin(at, p) for p in ("/apple-touch-icon.png", "/favicon.ico")]
    tried = []
    for link in [c[1] for c in choices][:MOST_TRIES] + usual:
        if time.monotonic() > until:
            break
        if link in tried or not _allowed(link, at):
            continue
        tried.append(link)
        try:
            data, _ = get(link, ICON_LIMIT)
        except (OSError, ValueError):
            continue
        if kind(data):
            return data, kind(data)
    return None
