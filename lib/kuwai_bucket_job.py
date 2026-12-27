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


def split(text):
    if len(text.encode()) > 65536:
        raise ValueError
    urls = []
    for word in re.findall(r"""https?://[^\s<>"'\x00-\x1f]+""", text, re.I):
        if len(word) > 4096:
            continue
        url = word.rstrip(".,;!?，。")
        for left, right in ("()", "[]", "{}"):
            extra = min(len(url) - len(url.rstrip(right)), url.count(right) - url.count(left))
            if extra > 0:
                url = url[:-extra]
        try:
            host = urlsplit(url)
            if host.hostname and host.username is None:
                urls.append(url)
        except ValueError:
            pass
    if len(urls) > 200:
        raise ValueError
    rows = [dict(url=u) for u in dict.fromkeys(urls)] or [{}]
    if text.strip() not in urls:
        rows[0]["text"] = text
    return rows


def jpeg(content):
    from PIL import Image, ImageOps
    with Image.open(io.BytesIO(content), formats=("PNG", "JPEG", "WEBP")) as image:
        if image.width * image.height > 16000000 or max(image.size) > 16384:
            raise ValueError
        image.thumbnail((1600, 1600))
        out = io.BytesIO()
        ImageOps.exif_transpose(image).convert("RGB").save(out, format="JPEG", quality=82)
        return out.getvalue()


def pending(s, rows):
    return [i["id"] for i in rows if i["url"] and not i["status"]] if s["fetch"] else []


def preview(store, uid, explicit=False, key=None):
    from kuwai_bucket_preview import timed
    initial = store.read()
    item = next((i for i in initial["items"] if i["id"] == uid), None)
    if not item or (key and item["bucket"] != key):
        return {}
    if not initial["fetch"] or not item["url"] or item["status"] == "saved" or (item["status"] and not explicit):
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
            current.update(fields)
    return {}


def receipt(s, key, rows):
    n = len(rows)
    kind = "link" if all(i["url"] for i in rows) else "picture" if all(i["picture"] for i in rows) else "item"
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
        if other and other is not item:
            other.update(when=item["when"], done=False, source=item["source"])
            s["items"].remove(item)
            moved.append(other)
        else:
            item["bucket"] = key
            moved.append(item)
    s["items"].sort(key=lambda i: i["when"], reverse=True)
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
        raise ValueError
    rows = split(text) if text else []
    pictures = [jpeg(b.bounded(Path(p), 12 << 20)) for p in paths]
    if not rows and not pictures:
        raise ValueError
    with store.edit() as s:
        key = job.get("key") or s["last"]
        rows.extend(dict(picture=store.save_picture(content)) for content in pictures)
        return receipt(s, key, b.add(s, key, rows, job.get("source") or "Computer"))


if __name__ == "__main__":
    try:
        job = json.loads(sys.stdin.buffer.readline(1 << 20))
        result = run(job, b.Store())
    except Exception:
        result = dict(error=True, label="Couldn’t save. Check the item and free space.")
    print(json.dumps(result))
