#!/usr/bin/env python3
"""Fetches Orca and what it needs, unpacked in a folder of its own: nothing is installed.

    python -I tests/reader/fetch.py DIR

Each package comes from a mirror in /etc/pacman.d/mirrorlist and must match the SHA-256 in the package list
pacman already has (`pacman -Sy` keeps it fresh). The result, DIR/root, is what `kuwai-sandbox-session start
--reader DIR` shows the sandbox. Arch only.
"""
import hashlib
import os
import re
import shutil
import subprocess
import sys
import tarfile
import urllib.error
import urllib.request
from pathlib import Path

WANTED = ("orca", "liblouis", "libxres", "libwnck3", "brltty", "python-brltty", "python-dasbus", "python-setproctitle",
          "xorg-xmodmap", "xorg-xkbcomp", "speech-dispatcher", "libspeechd", "dotconf")
SYNC = Path("/var/lib/pacman/sync")
MIRRORS = Path("/etc/pacman.d/mirrorlist")
REPOS = ("core", "extra")


def fields(desc):
    out = {}
    for block in desc.split("\n\n"):
        head, _, body = block.strip().partition("\n")
        out[head.strip("%")] = body.strip()
    return out


def listed(names):
    found = {}
    for repo in REPOS:
        with tarfile.open(SYNC / f"{repo}.db") as tar:
            for m in tar:
                if not m.name.endswith("/desc") or m.name.rsplit("-", 2)[0] not in names:
                    continue
                d = fields(tar.extractfile(m).read().decode())
                found.setdefault(d["NAME"], {"repo": repo, "file": d["FILENAME"], "sha256": d["SHA256SUM"], "size": int(d["CSIZE"])})
    return found


def mirrors(text):
    return [u for u in re.findall(r"^\s*Server\s*=\s*(\S+)", text, re.M) if u.startswith(("https://", "http://"))]


def sha256(path):
    with open(path, "rb") as f:
        return hashlib.file_digest(f, "sha256").hexdigest()


def fetch(pkg, folder, servers):
    if "/" in pkg["file"] or not re.fullmatch(r"[0-9a-f]{64}", pkg["sha256"]):
        raise SystemExit(f"the package list has a strange entry: {pkg['file']}")
    dest = folder / pkg["file"]
    if dest.is_file() and sha256(dest) == pkg["sha256"]:
        return dest
    for server in servers:
        url = server.replace("$repo", pkg["repo"]).replace("$arch", os.uname().machine) + "/" + pkg["file"]
        part = dest.with_suffix(".part")
        try:
            with urllib.request.urlopen(urllib.request.Request(url, headers={"User-Agent": "pacman"}), timeout=30) as got, open(part, "wb") as f:
                shutil.copyfileobj(got, f)
        except (OSError, urllib.error.URLError) as e:
            print(f"  {server}: {e}", file=sys.stderr)
            continue
        if sha256(part) == pkg["sha256"]:
            part.replace(dest)
            return dest
        part.unlink()
        print(f"  {server}: {pkg['file']} does not match its checksum", file=sys.stderr)
    raise SystemExit(f"no mirror has {pkg['file']}; `pacman -Sy` may be due")


def main(argv):
    if len(argv) != 1:
        raise SystemExit(__doc__)
    base = Path(argv[0]).resolve()
    (base / "packages").mkdir(parents=True, exist_ok=True)
    have = listed(set(WANTED))
    missing = [n for n in WANTED if n not in have]
    if missing:
        raise SystemExit("not in the package list: " + ", ".join(missing))
    servers = mirrors(MIRRORS.read_text())
    fresh = base / "root.new"
    shutil.rmtree(fresh, ignore_errors=True)
    fresh.mkdir()
    for name in WANTED:
        got = fetch(have[name], base / "packages", servers)
        print(f"{name}: {got.name}")
        subprocess.run(["bsdtar", "-xf", str(got), "-C", str(fresh), "--no-same-owner", "--no-same-permissions", "usr"], check=True)
    subprocess.run(["glib-compile-schemas", str(fresh / "usr/share/glib-2.0/schemas")], check=True)
    shutil.rmtree(base / "root", ignore_errors=True)
    fresh.rename(base / "root")
    print(f"ready: {base}")


if __name__ == "__main__":
    main(sys.argv[1:])
