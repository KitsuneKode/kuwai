import fcntl
import hashlib
import json
import os
import re
import secrets
import stat
import tempfile
import time
from contextlib import contextmanager
from pathlib import Path
from urllib.parse import urlsplit

LIMIT = 32 << 20
MEDIA_LIMIT = 256 << 20
TEXT_LIMIT = 64 << 10
DEFAULTS = ("Inbox", "Inspiration", "Replicate", "Templates")
PREVIEW = ("title", "description", "preview", "readable", "status")
PICTURE = re.compile(r"[a-f0-9]{64}\.jpg")


class Told(ValueError):
    pass


def private(path):
    path.mkdir(mode=0o700, parents=True, exist_ok=True)
    if path.is_symlink() or path.stat().st_uid != os.getuid():
        raise ValueError
    path.chmod(0o700)


def atomic(path, content):
    f = tempfile.NamedTemporaryFile(dir=path.parent, prefix=".tmp", delete=False)
    try:
        with f:
            f.write(content)
            f.flush()
            os.fsync(f.fileno())
        os.replace(f.name, path)
        fd = os.open(path.parent, os.O_RDONLY | os.O_DIRECTORY)
        try:
            os.fsync(fd)
        finally:
            os.close(fd)
    finally:
        Path(f.name).unlink(missing_ok=True)


def bounded(path, size):
    fd = os.open(path, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK)
    with os.fdopen(fd, "rb") as f:
        if not stat.S_ISREG(os.fstat(fd).st_mode):
            raise ValueError
        content = f.read(size + 1)
        if len(content) > size:
            raise ValueError
        return content


def media_names(state):
    for group in (state, state.get("trash", {})):
        for item in group["items"] if group else ():
            for key in ("picture", "preview"):
                if item[key]:
                    yield item[key]


class Store:
    def __init__(self):
        base = os.environ.get("XDG_DATA_HOME") or Path.home() / ".local/share"
        self.root = Path(base) / "kuwai/buckets"
        self.path = self.root / "buckets.json"
        self.media = self.root / "media"

    def read(self):
        try:
            state = json.loads(bounded(self.path, LIMIT))
        except FileNotFoundError:
            return dict(version=1, names={n.lower(): n for n in DEFAULTS}, items=[], last="inbox",
                        grants=[], fetch=False, receipts={})
        if state["version"] != 1:
            raise ValueError
        return state

    def picture(self, name):
        if not PICTURE.fullmatch(name):
            raise ValueError
        return self.media / name

    def save_picture(self, content):
        if not 0 < len(content) <= 2 << 20:
            raise ValueError
        name = hashlib.sha256(content).hexdigest() + ".jpg"
        path = self.picture(name)
        if not path.exists():
            if sum(p.stat().st_size for p in self.media.iterdir()) + len(content) > MEDIA_LIMIT:
                raise Told("There’s no room for more pictures. Remove some first.")
            self.mark(name)
            atomic(path, content)
        return name

    def mark(self, name):
        (self.media / f".new-{name}").touch(mode=0o600)

    def settle(self):
        for folder in (self.root, self.media):
            for leftover in folder.glob(".tmp*"):
                leftover.unlink()
        marks = [p for p in self.media.glob(".new-*") if PICTURE.fullmatch(p.name[5:])]
        if marks:
            keep = set(media_names(self.read()))
            for mark in marks:
                if mark.name[5:] not in keep:
                    self.picture(mark.name[5:]).unlink(missing_ok=True)
                mark.unlink()

    @contextmanager
    def edit(self):
        private(self.root)
        private(self.media)
        with os.fdopen(os.open(self.root / "lock", os.O_CREAT | os.O_RDWR | os.O_NOFOLLOW, 0o600), "r+") as lock:
            fcntl.flock(lock, fcntl.LOCK_EX)
            self.settle()
            state = self.read()
            before = set(media_names(state))
            try:
                yield state
                if len(state["items"]) > 20000 or len(state["receipts"]) > 50000:
                    raise Told("Buckets is full. Remove some items first.")
                encoded = json.dumps(state, ensure_ascii=False, separators=(",", ":")).encode()
                if len(encoded) > LIMIT:
                    raise Told("Buckets is full. Remove some items first.")
                for name in before - set(media_names(state)):
                    self.mark(name)
                atomic(self.path, encoded)
            finally:
                self.settle()


def rename(state, key, name):
    name = name.strip()
    names = state["names"]
    if key == "inbox" or not name.isprintable() or not 1 <= len(name) <= 48:
        raise ValueError
    if any(n.casefold() == name.casefold() for k, n in names.items() if k != key):
        raise ValueError
    if not key and len(names) < 32:
        key = secrets.token_hex(8)
    elif key not in names:
        raise ValueError
    names[key] = name
    return key


def both(old, new, gap):
    return old if new in old else new if old in new else old + gap + new


def absorb(item, extra):
    text = both(item["text"], extra["text"], "\n\n")
    note = both(item["note"], extra["note"], " · ")
    if len(text.encode()) > TEXT_LIMIT or len(note) > 512:
        return False
    if item["status"] != "saved" and extra["status"]:
        item.update({k: extra[k] for k in PREVIEW})
    item.update(text=text, note=note, picture=item["picture"] or extra["picture"])
    return True


def add(state, key, rows, source):
    if key not in state["names"]:
        raise ValueError
    items = state["items"]
    known = {i["url"]: i for i in items if i["bucket"] == key and i["url"]}
    fresh = {}
    for row in rows:
        url, text, picture = (row.get(k, "") for k in ("url", "text", "picture"))
        if not (url or text.strip() or picture) or len(text.encode()) > TEXT_LIMIT or len(url) > 4096:
            raise ValueError
        if url:
            parsed = urlsplit(url)
            if parsed.scheme not in ("http", "https") or not parsed.hostname or parsed.username is not None:
                raise ValueError
        item = dict(id=secrets.token_hex(8), bucket=key, url=url, title="", description="",
                    preview="", readable="", note="", picture=picture, text=text, status="")
        if url:
            if url in known and absorb(known[url], item):
                item = known[url]
            known[url] = item
        item.update(when=time.time_ns() // 1000000, source=source[:80], done=False)
        fresh.pop(item["id"], None)
        fresh[item["id"]] = item
    state["items"] = [*reversed(fresh.values()), *(i for i in items if i["id"] not in fresh)]
    return list(fresh.values())


def get(state, key, uid):
    for item in state["items"]:
        if item["bucket"] == key and item["id"] == uid:
            return item
    raise ValueError


def delete(state, key, uid=""):
    if uid:
        rows = [get(state, key, uid)]
    else:
        if key == "inbox":
            raise ValueError
        rows = [i for i in state["items"] if i["bucket"] == key]
    state["trash"] = dict(items=rows, key=key, name="" if uid else state["names"].pop(key))
    ids = {i["id"] for i in rows}
    state["items"] = [i for i in state["items"] if i["id"] not in ids]
    if not uid:
        state["grants"] = [k for k in state["grants"] if k != key]
        if state["last"] == key:
            state["last"] = "inbox"


def undo_move(state, trash):
    key = trash["key"]
    moved = get(state, trash["destination"], trash["moved"])
    if trash["items"]:
        source, original = trash["items"]
        expected = original.copy()
        absorb(expected, source)
        expected.update(when=source["when"], done=False, source=source["source"])
        if all(moved[k] == v for k, v in expected.items() if k not in PREVIEW):
            moved.update(original)
    else:
        state["items"].remove(moved)
        source = moved
        source["bucket"] = key
    other = next((i for i in state["items"] if source["url"] and i["bucket"] == key and i["url"] == source["url"]), None)
    if not other or not absorb(other, source):
        state["items"].insert(trash["position"], source)
    state["items"].sort(key=lambda i: i["when"], reverse=True)
    return key


def undo(state):
    trash = state.pop("trash")
    key = trash["key"]
    if "moved" in trash:
        return undo_move(state, trash)
    if trash["name"]:
        if len(state["names"]) >= 32:
            raise ValueError
        state["names"][key] = ""
        rename(state, key, trash["name"])
    known = {i["url"]: i for i in state["items"] if i["bucket"] == key and i["url"]}
    rows = [i for i in trash["items"] if i["url"] not in known or not absorb(known[i["url"]], i)]
    state["items"] = sorted(state["items"] + rows, key=lambda i: i["when"], reverse=True)
    return key
