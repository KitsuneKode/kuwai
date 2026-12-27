import asyncio
import hashlib
import io
import json
import re
import subprocess
import sys
from pathlib import Path
from urllib.parse import urlsplit

import kuwai_buckets as b

WEB = re.compile(r"""https?://[^\s<>"'\x00-\x1f]+""", re.I)


def link(word):
    if len(word) > 4096:
        return ""
    url = word.rstrip(".,;!?，。")
    for left, right in ("()", "[]", "{}"):
        extra = min(len(url) - len(url.rstrip(right)), url.count(right) - url.count(left))
        if extra > 0:
            url = url[:-extra]
    try:
        host = urlsplit(url)
        return url if host.hostname and host.username is None else ""
    except ValueError:
        return ""


def split(text):
    if len(text.encode()) > b.TEXT_LIMIT:
        raise b.Told("That text is too long to save.")
    urls = [u for u in map(link, WEB.findall(text)) if u]
    if len(urls) > 200:
        raise b.Told("Save up to 200 links at a time.")
    rows = [dict(url=u) for u in dict.fromkeys(urls)] or [{}]
    words = WEB.sub(lambda m: "" if link(m[0]) else m[0], text)
    if not urls or words.strip(" \t\r\n,;-*•·"):
        rows[0]["text"] = text
    return rows


def shared_links(text):
    if len(text.encode()) > b.TEXT_LIMIT:
        raise b.Told("That text is too long to save.")
    rows = []
    more = False
    for line in text.splitlines():
        if not line.strip():
            continue
        links = split(line)
        if not links[0].get("url"):
            more = True
            continue
        if len(rows) + len(links) > 200:
            raise b.Told("Save up to 200 links at a time.")
        if links[0].get("text"):
            for row in links:
                row["text"] = line
        rows.extend(links)
    return rows, more


def jpeg(content, pixels=16000000):
    from PIL import Image, ImageOps
    with Image.open(io.BytesIO(content), formats=("PNG", "JPEG", "WEBP")) as image:
        if image.width * image.height > pixels or max(image.size) > 16384:
            raise ValueError
        image.thumbnail((1600, 1600))
        out = io.BytesIO()
        image = ImageOps.exif_transpose(image)
        if image.has_transparency_data:
            image = Image.alpha_composite(Image.new("RGBA", image.size, "white"), image.convert("RGBA"))
        image.convert("RGB").save(out, format="JPEG", quality=82)
        return out.getvalue()


def photo(path):
    try:
        content = b.bounded(Path(path), 24 << 20)
        if content[4:8] == b"ftyp" and (Path(path).suffix.lower() in (".heic", ".heif")
                                       or content[8:12] in (b"heic", b"heix", b"mif1", b"hevc", b"hevx")):
            from kuwai_bucket_heif import convert
            return convert(content)
        return jpeg(content, 50000000)
    except (ImportError, b.Told):
        raise
    except Exception:
        raise b.Told("Choose a JPEG, PNG, WebP, HEIC or HEIF picture up to 24 MiB.") from None


def pending(s, rows):
    return [i["id"] for i in rows if i["url"] and not i["status"]] if s["fetch"] else []


def preview(store, uid, explicit=False, key=None):
    from kuwai_bucket_preview import timed
    initial = store.read()
    item = next((i for i in initial["items"] if i["id"] == uid), None)
    if not item or (key and item["bucket"] != key):
        return {}
    if not initial["fetch"]:
        return dict(off=True)
    if not item["url"] or item["status"] == "saved" or (item["status"] and not explicit):
        return {}
    try:
        fields, image = timed(item["url"])
        fields["status"] = "saved"
    except Exception:
        fields, image = dict(status="failed"), None
    with store.edit() as s:
        current = next((i for i in s["items"] if i["id"] == uid), None)
        if current and (not key or current["bucket"] == key) and s["fetch"] and current["status"] != "saved":
            if image:
                try:
                    fields["preview"] = store.save_picture(image)
                except (ValueError, OSError):
                    pass
            if store.path.stat().st_size > b.LIMIT // 2:
                fields.pop("readable", None)
            current.update(fields)
    return {}


def receipt(s, key, rows):
    n = len(rows)
    kind = "link" if all(i["url"] for i in rows) else "picture" if all(i["picture"] for i in rows) else "note" if all(not i["url"] and not i["picture"] for i in rows) else "item"
    return dict(pending=pending(s, rows), key=key, names=s["names"], label=f"{n} {kind}{'s' if n != 1 else ''} → {s['names'][key]}",
                ids={i["id"]: i["when"] for i in rows})


def move(s, job):
    key = job["key"]
    rows = [b.get(s, job["from"], uid) for uid in job["ids"]]
    if key not in s["names"] or not rows or any(i["when"] != job["ids"][i["id"]] for i in rows):
        raise ValueError
    known = {i["url"]: i for i in s["items"] if i["bucket"] == key and i["url"]}
    moved = []
    for item in rows:
        other = known.get(item["url"])
        if other and other is not item and b.absorb(other, item):
            other.update(when=item["when"], done=False, source=item["source"])
            s["items"].remove(item)
            moved.append(other)
        else:
            item["bucket"] = key
            moved.append(item)
    s["items"].sort(key=lambda i: i["when"], reverse=True)
    if not job.get("once"):
        s["last"] = key
    return receipt(s, key, moved)


def import_file(job, store):
    text = b.bounded(Path(job["path"]), 1 << 20).decode("utf-8-sig").replace("\r\n", "\n").strip()
    parts = re.split(r"(?im)^[ \t]*KB(\d+)[ \t]*\|([^|\n]*)\|", text)
    if parts[0].strip() or not 4 <= len(parts) <= 3001:
        raise ValueError
    groups = {}
    with store.edit() as s:
        names = {n.casefold(): k for k, n in s["names"].items()}
        for version, name, value in zip(parts[1::3], parts[2::3], parts[3::3]):
            if version != "1":
                raise ValueError
            name, value = name.strip().casefold(), value.strip()
            if not value:
                continue
            token = hashlib.sha256(json.dumps([name, value]).encode()).hexdigest()
            if token in s["receipts"]:
                continue
            key = names.get(name, "inbox")
            groups.setdefault(key, []).extend(split(value))
            s["receipts"][token] = True
        added = []
        for key, rows in groups.items():
            added.extend(b.add(s, key, rows, job.get("source") or "Phone"))
        return dict(label=f"Imported {len(added)}" if added else "Already imported", imported=True, pending=pending(s, added))


def run(job, store):
    op = job["op"]
    if op == "copy":
        from kuwai_bucket_view import copy_links
        return copy_links(store.read(), job["key"])
    if op == "read":
        item = b.get(store.read(), job["key"], job["id"])
        return dict(url=item["url"], body="\n\n".join(dict.fromkeys(item[k] for k in ("title", "note", "text", "readable", "description", "url") if item[k])))
    if op in ("page", "change"):
        from kuwai_bucket_view import change, page
        return (page if op == "page" else change)(store, job)
    if op == "preview":
        return preview(store, job["id"], job.get("explicit", False), job.get("key"))
    if op == "import":
        return import_file(job, store)
    if op == "move":
        with store.edit() as s:
            return move(s, job)
    if op == "receive":
        links, more = shared_links(job["text"])
        if not links:
            return dict(label="Text not saved")
        with store.edit() as s:
            key = s["last"]
            saved = receipt(s, key, b.add(s, key, links, job.get("source") or "Phone"))
            if more:
                saved.update(moreText=True, label=saved["label"] + " · Other lines not saved")
            return saved
    if op == "clipboard":
        from kuwai_phone import clipboard_text
        text = asyncio.run(clipboard_text())
    elif op == "history":
        text = subprocess.check_output([Path(__file__).resolve().parents[1] / "bin/kuwai-clip", "text", job["ref"]],
                                       timeout=4).decode()
    elif op == "save":
        text = job.get("text", "")
    else:
        raise ValueError
    paths = job.get("paths", [])
    if len(paths) > 20:
        raise b.Told("Save up to 20 pictures at a time.")
    rows = split(text) if text else []
    pictures = [photo(p) for p in paths]
    if not rows and not pictures:
        raise ValueError
    with store.edit() as s:
        key = job.get("key") or s["last"]
        rows.extend(dict(picture=store.save_picture(content)) for content in pictures)
        return receipt(s, key, b.add(s, key, rows, job.get("source") or "Computer"))


FAILED = dict.fromkeys(("page", "read", "copy"), "Couldn’t open Buckets.") | {"import": "Couldn’t import. Check the file."}

if __name__ == "__main__":
    job = {}
    try:
        job = json.loads(sys.stdin.buffer.readline(1 << 20))
        result = run(job, b.Store())
    except b.Told as told:
        result = dict(error=True, label=str(told))
    except Exception:
        result = dict(error=True, label=FAILED.get(job.get("op"), "Couldn’t save. Check the item and free space."))
    print(json.dumps(result))
