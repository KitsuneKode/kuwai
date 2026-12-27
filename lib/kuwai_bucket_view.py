from urllib.parse import urlsplit

import kuwai_buckets as b

PAGE = 60


def summary(store, i):
    image = i["picture"] or i["preview"]
    return dict(id=i["id"], url=i["url"], site=urlsplit(i["url"]).hostname or i["source"],
                title=(i["title"] or i["text"] or i["url"] or "Picture")[:240].replace("\n", " ").replace("\r", " "),
                note=i["note"], done=i["done"], status=i["status"],
                image=store.picture(image).as_uri() if image else "")


def page(store, job):
    s = store.read()
    key = job.get("key") or s["last"]
    if key not in s["names"]:
        key = "inbox"
    q = job.get("query", "").strip().casefold()
    rows = [i for i in s["items"] if i["bucket"] == key and
            (not q or any(q in i[k].casefold() for k in ("title", "url", "text", "description", "note", "readable")))]
    start = max(0, min(job.get("start", 0), (len(rows) - 1) // PAGE * PAGE))
    return dict(key=key, names=s["names"], grants=s["grants"], fetch=s["fetch"], undo=bool(s.get("trash")),
                total=len(rows), start=start, rows=[summary(store, i) for i in rows[start:start + PAGE]])


def change(store, job):
    op = job["action"]
    key = job["key"]
    uid = job.get("id", "")
    with store.edit() as s:
        if key not in s["names"]:
            raise ValueError
        if op == "select":
            s["last"] = key
        elif op in ("create", "rename"):
            key = b.rename(s, "" if op == "create" else key, job["value"])
            s["last"] = key
        elif op == "delete":
            b.delete(s, key, uid)
            if not uid:
                key = "inbox"
        elif op == "undo":
            key = b.undo(s)
        elif op == "fetch":
            s["fetch"] = job["value"] is True
        elif op == "grant":
            grants = set(s["grants"])
            if job["value"] == "all":
                grants = {"*"}
            elif job["value"] == "none":
                grants = set()
            elif job["value"] == "allow":
                grants.add(key)
            elif job["value"] == "remove":
                grants.discard(key)
            else:
                raise ValueError
            s["grants"] = sorted(grants)
        elif op == "note":
            b.get(s, key, uid)["note"] = job["value"][:512]
        elif op == "done":
            b.get(s, key, uid)["done"] = job["value"] is True
        else:
            raise ValueError
    return dict(key=key)
