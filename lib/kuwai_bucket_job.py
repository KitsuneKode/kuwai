import asyncio
import hashlib
import io
import json
import os
import re
import stat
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
    kinds = {"link" if i["url"] else "picture" if i["picture"] else "note" for i in rows}
    kind = kinds.pop() if len(kinds) == 1 else "item"
    return dict(pending=pending(s, rows), key=key, names=s["names"], label=f"{n} {kind}{'s' if n != 1 else ''} → {s['names'][key]}",
                ids={i["id"]: i["when"] for i in rows})


def move(s, job):
    key = job["key"]
    rows = [b.get(s, job["from"], uid) for uid in job["ids"]]
    if key not in s["names"] or not rows or any(i["when"] != job["ids"][i["id"]] for i in rows):
        raise ValueError
    known = {i["url"]: i for i in s["items"] if i["bucket"] == key and i["url"]}
    once = job.get("once")
    if once and (len(rows) != 1 or key == job["from"]):
        raise ValueError
    moved = []
    for item in rows:
        other = known.get(item["url"])
        if once:
            undo = dict(key=item["bucket"], name="", items=[], position=s["items"].index(item),
                        destination=key, moved=item["id"])
            s["trash"] = undo
            original = other.copy() if other else None
        if other and other is not item and b.absorb(other, item):
            other.update(when=item["when"], done=False, source=item["source"])
            if once:
                undo.update(items=[item, original], moved=other["id"])
            s["items"].remove(item)
            moved.append(other)
        else:
            item["bucket"] = key
            moved.append(item)
    s["items"].sort(key=lambda i: i["when"], reverse=True)
    if not once:
        s["last"] = key
    return receipt(s, key, moved)


def remove_copies(copies):
    from kuwai_phone import copy_stamp, downloads
    directory = os.open(downloads(), os.O_DIRECTORY | os.O_NOFOLLOW)
    remaining = len(copies)
    try:
        folder = os.fstat(directory)
        if folder.st_uid != os.getuid() or folder.st_mode & 0o077:
            raise ValueError
        for copy in copies:
            name = copy["name"]
            if Path(name).name != name or Path(name).suffix.lower() != ".txt":
                continue
            try:
                info = os.stat(name, dir_fd=directory, follow_symlinks=False)
                if stat.S_ISREG(info.st_mode) and copy_stamp(info) == copy["stamp"]:
                    os.unlink(name, dir_fd=directory)
                    remaining -= 1
            except OSError:
                continue
    finally:
        os.close(directory)
    return dict(remaining=remaining, label=f"{remaining} left in Downloads" if remaining else "Copies removed")


def import_file(job, store):
    text = b.bounded(Path(job["path"]), 1 << 20).decode("utf-8-sig").replace("\r\n", "\n").strip()
    parts = re.split(r"(?im)^[ \t]*KB(\d+)[ \t]*\|([^|\n]*)\|", text)
    plain = len(parts) == 1
    records = ([("1", "", line) for line in text.splitlines() if line.strip()] if plain else
               list(zip(parts[1::3], parts[2::3], parts[3::3])))
    if (not plain and parts[0].strip()) or not 1 <= len(records) <= 1000:
        raise ValueError
    groups = {}
    skipped = 0
    with store.edit() as s:
        names = {n.casefold(): k for k, n in s["names"].items()}
        for version, name, value in records:
            if version != "1":
                raise ValueError
            name, value = name.strip().casefold(), value.strip()
            if not value:
                continue
            if len(name.encode()) > b.TEXT_LIMIT or any(len(url) > 4096 for url in WEB.findall(value)):
                skipped += 1
                continue
            if plain:
                name = s["last"]
            try:
                rows = split(value)
            except b.Told:
                skipped += 1
                continue
            if plain and not rows[0].get("url"):
                skipped += 1
                continue
            token = hashlib.sha256(json.dumps(["plain", name, value] if plain else [name, value]).encode()).hexdigest()
            if token in s["receipts"]:
                continue
            key = name if plain else names.get(name, "inbox")
            groups.setdefault(key, []).extend(rows)
            s["receipts"][token] = True
        added = []
        for key, rows in groups.items():
            added.extend(b.add(s, key, rows, job.get("source") or "Phone"))
        label = f"Imported {len(added)}" if added or skipped else "Already imported"
        if skipped:
            label += f" · {skipped} skipped"
        return dict(label=label, skipped=skipped, imported=True, pending=pending(s, added))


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
    if op == "removeCopies":
        return remove_copies(job["copies"])
    if op == "import":
        return import_file(job, store)
    if op == "move":
        with store.edit() as s:
            result = move(s, job)
        if job.get("once") and "start" in job:
            from kuwai_bucket_view import page
            result["page"] = page(store, dict(job, key=job["from"]))
        return result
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
        saved = receipt(s, key, b.add(s, key, rows, job.get("source") or "Computer"))
        if job.get("fullText"):
            saved["label"] += " · Full text saved"
        return saved


FAILED = dict.fromkeys(("page", "read", "copy"), "Couldn’t open Buckets.") | {"import": "Couldn’t import. Check the file.", "removeCopies": "Couldn’t remove the copies."}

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
