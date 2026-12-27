import asyncio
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
        url = word.rstrip(".,;!?，。")
        for left, right in ("()", "[]", "{}"):
            while url.endswith(right) and url.count(right) > url.count(left):
                url = url[:-1]
        try:
            host = urlsplit(url)
            if host.hostname and host.username is None and len(url) <= 4096:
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


def receipt(s, key, rows):
    n = len(rows)
    kind = "link" if all(i["url"] for i in rows) else "picture" if all(i["picture"] for i in rows) else "item"
    return dict(key=key, names=s["names"], label=f"{n} {kind}{'s' if n != 1 else ''} → {s['names'][key]}",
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


def run(job, store):
    op = job["op"]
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
        result = run(json.loads(sys.stdin.buffer.readline(1 << 20)), b.Store())
    except Exception:
        result = dict(error=True, label="Couldn’t save. Check the item and free space.")
    print(json.dumps(result))
