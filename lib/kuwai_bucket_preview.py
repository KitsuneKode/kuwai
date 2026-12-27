import http.client
import ipaddress
import json
import re
import signal
import socket
import ssl
from html.parser import HTMLParser
from urllib.parse import quote, urlencode, urljoin, urlsplit

from kuwai_bucket_job import jpeg


def public(address):
    ip = ipaddress.ip_address(address)
    return (ip.is_global and not ip.is_multicast and not ip.is_reserved and not ip.is_loopback
            and not ip.is_link_local and not ip.is_unspecified and "%" not in address
            and (ip.version == 4 or (not ip.is_site_local and not ip.ipv4_mapped and not ip.sixtofour and not ip.teredo
                                     and ip not in ipaddress.ip_network("64:ff9b::/96"))))


def own(family, address):
    with socket.socket(family, socket.SOCK_DGRAM) as probe:
        probe.connect(address)
        return probe.getsockname()[0].partition("%")[0]


def nearby(address, mine):
    peer = ipaddress.ip_address(address)
    return public(mine) and peer in ipaddress.ip_network((mine, 24 if peer.version == 4 else 48), strict=False)


def download(url, limit, resolve=socket.getaddrinfo, allowed=public):
    for hop in range(4):
        if len(url) > 4096 or any(ord(c) < 33 or c == "\\" for c in url):
            raise ValueError
        parts = urlsplit(url)
        if parts.scheme not in ("http", "https") or not parts.hostname or "@" in parts.netloc or "%" in parts.netloc:
            raise ValueError
        host = parts.hostname.encode("idna").decode("ascii")
        tls = parts.scheme == "https"
        port = parts.port or (443 if tls else 80)
        if port < 1024 and port not in (80, 443):
            raise ValueError
        addresses = resolve(host, port, type=socket.SOCK_STREAM)
        if not addresses or not all(allowed(addr[0]) for _, _, _, _, addr in addresses):
            raise ValueError
        family, typ, proto, _, address = addresses[0]
        if nearby(address[0], own(family, address)):
            raise ValueError
        conn = http.client.HTTPConnection(host, port, timeout=3)
        conn.default_port = 443 if tls else 80
        try:
            conn.sock = socket.socket(family, typ, proto)
            conn.sock.settimeout(3)
            conn.sock.connect(address)
            peer = conn.sock.getpeername()[0]
            if peer != address[0] or not allowed(peer):
                raise ValueError
            if tls:
                conn.sock = ssl.create_default_context().wrap_socket(conn.sock, server_hostname=host)
            path = quote(parts.path or "/", safe="/%:@!$&'()*+,;=-._~")
            if parts.query:
                path += "?" + quote(parts.query, safe="/?%:@!$&'()*+,;=-._~")
            conn.request("GET", path, headers={"User-Agent": "LinkPreview/1.0", "Connection": "close"})
            with conn.getresponse() as r:
                if r.status in (301, 302, 303, 307, 308):
                    url = urljoin(url, r.headers["Location"] or "")
                    continue
                if r.status != 200 or r.headers.get("Content-Encoding", "identity") != "identity":
                    raise ValueError
                if r.length is not None and r.length > limit:
                    raise ValueError
                raw = r.read(limit + 1)
                if len(raw) > limit:
                    raise ValueError
                mime = r.headers.get_content_type()
                if mime in ("text/plain", "text/html"):
                    charset = encoding(r.headers.get_content_charset())
                    if charset:
                        mime += "; charset=" + charset
                return url, mime, raw
        finally:
            conn.close()
    raise ValueError


CHARSETS = {
    "utf8": "utf-8", "ascii": "ascii", "usascii": "ascii", "latin1": "cp1252",
    "iso88591": "cp1252", "shiftjis": "cp932", "sjis": "cp932", "windows31j": "cp932",
    "eucjp": "euc_jp", "euckr": "cp949", "gb2312": "gb18030", "gbk": "gb18030",
    "gb18030": "gb18030", "big5": "big5", "koi8r": "koi8_r", "koi8u": "koi8_u",
    "utf16": "utf-16", "utf16le": "utf-16-le", "utf16be": "utf-16-be",
    **{f"iso8859{n}": f"iso8859-{n}" for n in range(2, 17) if n != 12},
    **{f"windows{n}": f"cp{n}" for n in range(1250, 1259)},
    **{f"cp{n}": f"cp{n}" for n in [932, 949, *range(1250, 1259)]},
}


def encoding(label):
    if not label or not re.fullmatch(r"[a-zA-Z0-9_-]{1,40}", label):
        return None
    return CHARSETS.get(label.lower().replace("-", "").replace("_", ""))


def decode_page(raw, mime, charset):
    if raw.startswith(b"\xef\xbb\xbf"):
        return raw.decode("utf-8-sig", "replace")
    if raw.startswith((b"\xff\xfe", b"\xfe\xff")):
        return raw.decode("utf-16", "replace")
    codec = encoding(charset)
    if not codec and mime == "text/html":
        head = Page()
        head.feed(raw[:4096].decode("latin1"))
        codec = head.charset
    return raw.decode(codec or "utf-8", "replace")


class Page(HTMLParser):
    def __init__(self):
        super().__init__()
        self.meta = {}
        self.charset = None
        self.headline = []
        self.words = []
        self.hidden = ""
        self.title = False

    def handle_starttag(self, tag, attrs):
        if self.hidden:
            return
        if tag in ("script", "style", "noscript", "svg", "template", "nav", "footer"):
            self.hidden = tag
        if tag == "title":
            self.title = True
        if tag == "meta":
            props = dict(attrs)
            if not self.charset:
                label = props.get("charset") or ""
                if (props.get("http-equiv") or "").lower() == "content-type":
                    match = re.search(r"""(?:^|;)\s*charset\s*=\s*["']?([a-z0-9_-]{1,40})""", props.get("content") or "", re.I)
                    if match:
                        label = match[1]
                self.charset = encoding(label.strip())
            key = (props.get("property") or props.get("name") or "").lower()
            self.meta.setdefault(key, props.get("content") or "")

    def handle_endtag(self, tag):
        if self.hidden == tag:
            self.hidden = ""
        if tag == "title":
            self.title = False

    def handle_data(self, data):
        if not self.hidden and data.strip():
            (self.headline if self.title else self.words).append(data.strip())


def capture(url, fetch=download):
    parts = urlsplit(url)
    post = re.fullmatch(r"/(?:\w+|i/web)/status/(\d{1,22})/?", parts.path)
    embed = post and parts.hostname in ("x.com", "twitter.com", "www.x.com", "www.twitter.com", "mobile.twitter.com")
    if embed:
        target = "https://twitter.com" + parts.path
        url = "https://publish.twitter.com/oembed?" + urlencode(dict(url=target, omit_script="true"))
    final, mime, raw = fetch(url, 2 << 20)
    mime, _, charset = mime.partition("; charset=")
    if mime in ("image/png", "image/jpeg", "image/webp"):
        return {}, jpeg(raw)
    page = Page()
    title = ""
    if embed:
        doc = json.loads(raw)
        title = str(doc.get("author_name") or "")
        page.feed(doc["html"])
    elif mime == "text/html":
        page.feed(decode_page(raw, mime, charset))
    elif mime == "text/plain":
        page.words.append(decode_page(raw, mime, charset))
    else:
        raise ValueError
    meta = page.meta
    title = title or meta.get("og:title") or " ".join(page.headline)
    body = " ".join(" ".join(page.words).split())[:16000]
    description = meta.get("og:description") or meta.get("description") or body[:240]
    if not (title or description or body):
        raise ValueError
    result = dict(title=title[:240], description=description[:500], readable=body)
    image = meta.get("og:image") or meta.get("twitter:image")
    if image:
        try:
            _, _, raw = fetch(urljoin(final, image), 4 << 20)
            return result, jpeg(raw)
        except Exception:
            pass
    return result, None


def timed(url):
    def expired(*args):
        raise TimeoutError
    previous = signal.signal(signal.SIGALRM, expired)
    try:
        signal.alarm(8)
        return capture(url)
    finally:
        signal.alarm(0)
        signal.signal(signal.SIGALRM, previous)
