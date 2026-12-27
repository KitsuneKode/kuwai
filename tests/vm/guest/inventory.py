"""Inventory the disposable guest's persistent files without exporting their contents."""
import hashlib
import json
import os
from pathlib import Path
import stat
import subprocess

if Path("/etc/hostname").read_text().strip() != "kuwai-vm" or os.getuid():
    raise SystemExit("requires the root shell of the lab guest")

data = {}
for root, dirs, files in os.walk("/", onerror=lambda e: data.update({"error " + e.filename: e.errno})):
    if root == "/":
        dirs[:] = [d for d in dirs if d not in {"dev", "proc", "sys", "run", "tmp", "hostcache"}]
    for name in dirs + files:
        path = os.path.join(root, name)
        try:
            st = os.lstat(path)
            value = [oct(st.st_mode), st.st_uid, st.st_gid]
            if stat.S_ISREG(st.st_mode):
                with open(path, "rb") as f:
                    value.append(hashlib.file_digest(f, "sha256").hexdigest())
            elif stat.S_ISLNK(st.st_mode):
                value.append(os.readlink(path))
            attrs = os.listxattr(path, follow_symlinks=False)
            if attrs:
                value.append({a: hashlib.sha256(os.getxattr(path, a, follow_symlinks=False)).hexdigest() for a in attrs})
            data[path] = value
        except OSError as e:
            data["error " + path] = e.errno


def output(*args):
    return subprocess.check_output(args, text=True, env={"LC_ALL": "C", "PATH": "/usr/bin"}).splitlines()


for line in output("pacman", "-Q"):
    name, v = line.split()
    data["package " + name] = v
for name in output("pacman", "-Qqe"):
    data["explicit " + name] = True
user = ["runuser", "-u", "ada", "--", "env", "XDG_RUNTIME_DIR=/run/user/1000", "DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/1000/bus"]
for scope, args in (("system", ["systemctl"]), ("user", [*user, "systemctl", "--user"])):
    for line in output(*args, "list-unit-files", "--no-legend", "--no-pager"):
        name, state, *_ = line.split()
        data[scope + " unit " + name] = state
if Path("/usr/bin/dconf").exists():
    section = ""
    for line in output(*user, "dconf", "dump", "/"):
        if line.startswith("["):
            section = line
        elif "=" in line:
            name, value = line.split("=", 1)
            data["setting " + section + name] = hashlib.sha256(value.encode()).hexdigest()
print(json.dumps(data, sort_keys=True))
