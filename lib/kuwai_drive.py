from __future__ import annotations

import json
import os
import subprocess
import sys

COLUMNS = "NAME,PATH,TYPE,TRAN,HOTPLUG,RM,SIZE,LABEL,MODEL,VENDOR,FSTYPE,MOUNTPOINTS"
OURS = {"/", "/boot", "/boot/efi", "/efi", "/home", "/usr", "/var", "[SWAP]"}
CALM = {"LC_ALL": "C.UTF-8"}


class Refused(Exception):
    def __init__(self, why, apps=()):
        super().__init__(why)
        self.why, self.apps = why, list(apps)


def run(*argv):
    return subprocess.run(argv, capture_output=True, text=True, stdin=subprocess.DEVNULL, env={**os.environ, **CALM})


def tree():
    done = run("lsblk", "-J", "-b", "-o", COLUMNS)
    try:
        return json.loads(done.stdout)["blockdevices"]
    except (ValueError, KeyError) as e:
        raise Refused("unreadable") from e


def below(block):
    for child in block.get("children") or []:
        yield from below(child)
        yield child


def mounts(block):
    return [m for m in block.get("mountpoints") or [] if m]


def title(disk):
    label = next((b["label"] for b in [disk, *below(disk)] if b.get("label")), "")
    name = " ".join(x.strip() for x in (disk.get("vendor"), disk.get("model")) if x and x.strip())
    return label or name or "USB Drive"


def external(blocks):
    return [d for d in blocks if d.get("type") == "disk" and d.get("tran") in ("usb", "mmc") and d.get("hotplug")]


def find(name):
    drives = external(tree())
    if not name and len(drives) == 1:
        return drives[0]
    for disk in drives:
        if name in {disk["path"], disk["name"], *(b["path"] for b in below(disk))} or name and name.casefold() == title(disk).casefold():
            return disk
    raise Refused("missing")


def holders(points, proc="/proc"):
    names = []
    for pid in (p for p in os.listdir(proc) if p.isdigit() and int(p) != os.getpid()):
        base = f"{proc}/{pid}"
        links = [f"{base}/cwd", f"{base}/root", f"{base}/exe"]
        try:
            links += [f"{base}/fd/{fd}" for fd in os.listdir(f"{base}/fd")]
        except OSError:
            pass
        for link in links:
            try:
                at = os.readlink(link)
            except OSError:
                continue
            if any(at == p or at.startswith(p.rstrip("/") + "/") for p in points):
                try:
                    with open(f"{base}/comm", encoding="utf-8", errors="replace") as f:
                        names.append(f.read().strip())
                except OSError:
                    pass
                break
    return sorted(set(n for n in names if n), key=str.casefold)


def eject(name):
    disk = find(name)
    parts = [*below(disk), disk]
    points = [m for p in parts for m in mounts(p)]
    if OURS & set(points):
        raise Refused("system")
    for part in parts:
        if not mounts(part):
            continue
        done = run("udisksctl", "unmount", "--no-user-interaction", "-b", part["path"])
        if done.returncode and "NotMounted" not in done.stderr:
            who = holders(mounts(part))
            raise Refused("busy" if who or "busy" in done.stderr.lower() else "unmount", who)
    for part in parts:
        if part.get("fstype") == "crypto_LUKS" and part.get("children"):
            run("udisksctl", "lock", "--no-user-interaction", "-b", part["path"])
    off = run("udisksctl", "power-off", "--no-user-interaction", "-b", disk["path"])
    return {"ok": True, "path": disk["path"], "title": title(disk), "off": off.returncode == 0}


def mount(name):
    disk = find(name)
    parts = [p for p in [*below(disk), disk] if p.get("type") != "disk" or not disk.get("children")]
    ready = next((m for p in parts for m in mounts(p)), "")
    if ready:
        return {"ok": True, "path": disk["path"], "title": title(disk), "at": ready}
    usable = sorted((p for p in parts if p.get("fstype") and p["fstype"] not in ("crypto_LUKS", "swap")), key=lambda p: -int(p.get("size") or 0))
    if not usable:
        raise Refused("locked" if any(p.get("fstype") == "crypto_LUKS" for p in parts) else "empty")
    done = run("udisksctl", "mount", "--no-user-interaction", "-b", usable[0]["path"])
    at = done.stdout.partition(" at ")[2].strip().rstrip(".")
    if done.returncode or not at:
        raise Refused("mount")
    return {"ok": True, "path": disk["path"], "title": title(disk), "at": at}


def listing():
    return [{"path": d["path"], "title": title(d), "mounted": [m for b in [*below(d), d] for m in mounts(b)]} for d in external(tree())]


SAY = {
    "missing": "no such drive is plugged in",
    "unreadable": "the list of drives could not be read",
    "system": "this drive is running your system",
    "busy": "an app is still using it",
    "unmount": "it could not be unmounted",
    "locked": "it is encrypted: open it in Files first",
    "empty": "it has nothing on it that can be opened",
    "mount": "it could not be opened",
}


def main(argv):
    as_json = "--json" in argv
    args = [a for a in argv if a != "--json"]
    what, name = (args[0] if args else "list"), (args[1] if len(args) > 1 else "")
    if what not in ("list", "open", "eject") or len(args) > 2:
        print("kuwai drive [list | open [NAME] | eject [NAME]]", file=sys.stderr)
        return 2
    try:
        said = listing() if what == "list" else mount(name) if what == "open" else eject(name)
    except Refused as e:
        if as_json:
            print(json.dumps({"ok": False, "why": e.why, "apps": e.apps}))
        else:
            print(f"kuwai drive: {SAY[e.why]}" + (f" ({', '.join(e.apps)})" if e.apps else ""), file=sys.stderr)
        return 1
    if as_json:
        print(json.dumps(said, ensure_ascii=False))
    elif what == "list":
        print("\n".join(f"{d['title']}\t{d['path']}\t{', '.join(d['mounted']) or 'not opened'}" for d in said) or "no drive is plugged in")
    elif what == "open":
        print(said["at"])
    else:
        print(f"{said['title']}: safe to unplug")
    return 0
