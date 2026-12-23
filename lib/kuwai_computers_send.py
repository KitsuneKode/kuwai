"""Send files to a computer over its SSH connection, into Downloads/kuwai there, never over a file it already has.

The far side needs only sh and tar. Its script is fixed; names travel inside the archive."""
import os
import shlex
import stat
import subprocess
import tarfile
import tempfile
import threading
from pathlib import Path

import kuwai_computers as computers

ITEMS_MAX = 20
ENTRIES_MAX = 20000
WHOLE = ".kuwai-complete"
RECEIVE = """set -eu
umask 077
d=$HOME/Downloads/kuwai
mkdir -p "$d"
t=$(mktemp -d "$d/.incoming.XXXXXX")
gone() { rm -rf "$t"; }
stop() { exit 1; }
trap gone EXIT
trap stop HUP INT TERM
tar -xf - -C "$t"
[ -f "$t/.kuwai-complete" ]
rm -f "$t/.kuwai-complete"
c=0
for f in "$t"/* "$t"/.[!.]* "$t"/..?*; do
  [ -e "$f" ] || continue
  b=${f##*/}
  s=$b
  x=
  case $b in ?*.*) s=${b%.*}; x=.${b##*.} ;; esac
  n=$b
  i=1
  while [ -e "$d/$n" ] || [ -L "$d/$n" ]; do i=$((i+1)); n="$s ($i)$x"; done
  mv -n "$f" "$d/$n"
  [ ! -e "$f" ]
  c=$((c+1))
done
printf "kuwai-sent %s\\n" "$c"
"""


class Refused(Exception):
    pass


def numbered(name, taken):
    stem, ext = os.path.splitext(name)
    out, n = name, 1
    while out in taken:
        n += 1
        out = f"{stem} ({n}){ext}"
    taken.add(out)
    return out


def gather(paths):
    """[(path, name in the archive, stat)] for plain files and folders. Links and special files inside a folder are left out."""
    if not paths or len(paths) > ITEMS_MAX:
        raise Refused("files")
    out, taken, total = [], {WHOLE}, 0
    for given in paths:
        path = Path(os.path.abspath(given))
        try:
            info = path.lstat()
        except OSError as err:
            raise Refused("files") from err
        if not path.name or not (stat.S_ISREG(info.st_mode) or stat.S_ISDIR(info.st_mode)):
            raise Refused("files")
        top = numbered(path.name, taken)
        out.append((path, top, info))
        if stat.S_ISDIR(info.st_mode):
            for folder, dirs, files in os.walk(path):
                inside = Path(folder)
                for name in sorted(dirs) + sorted(files):
                    child = inside / name
                    seen = child.lstat()
                    if stat.S_ISREG(seen.st_mode) or stat.S_ISDIR(seen.st_mode):
                        out.append((child, f"{top}/{child.relative_to(path)}", seen))
                    if len(out) > ENTRIES_MAX:
                        raise Refused("many")
    total = sum(info.st_size for _, _, info in out if stat.S_ISREG(info.st_mode))
    return out, total


class Counted:
    def __init__(self, file, total, tell):
        self.file, self.total, self.tell = file, total, tell
        self.count = self.told = 0

    def read(self, size=-1):
        data = self.file.read(size)
        self.count += len(data)
        if self.count - self.told >= max(262144, self.total // 100):
            self.told = self.count
            self.tell({"state": "sending", "count": min(self.count, self.total), "total": self.total})
        return data


def pack(entries, total, out, tell):
    count = 0
    with tarfile.open(fileobj=out, mode="w|", format=tarfile.PAX_FORMAT) as tar:
        for path, name, info in entries:
            member = tarfile.TarInfo(name)
            member.mtime = int(info.st_mtime)
            if stat.S_ISDIR(info.st_mode):
                member.type, member.mode = tarfile.DIRTYPE, 0o700
                tar.addfile(member)
                continue
            fd = os.open(path, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK | os.O_CLOEXEC)
            with os.fdopen(fd, "rb") as f:
                now = os.fstat(f.fileno())
                if not stat.S_ISREG(now.st_mode) or now.st_size != info.st_size:
                    raise Refused("changed")
                member.size, member.mode = info.st_size, 0o700 if info.st_mode & 0o100 else 0o600
                reader = Counted(f, total, tell)
                reader.count = reader.told = count
                tar.addfile(member, reader)
                count = reader.count
        tar.addfile(tarfile.TarInfo(WHOLE))


def send(name, paths, tell):
    """Tells each step as a dict; the last is done, or failed with a reason. True when it all arrived."""
    try:
        computers.find(name)
        entries, total = gather(paths)
    except LookupError:
        tell({"state": "failed", "reason": "unknown"})
        return False
    except Refused as err:
        tell({"state": "failed", "reason": str(err)})
        return False
    tell({"state": "sending", "count": 0, "total": total})
    said = tempfile.TemporaryFile()
    run = computers.through(name, *computers.OURS, *computers.QUIET, remote=("exec sh -c " + shlex.quote(RECEIVE),))
    far = subprocess.Popen(run, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=said)
    answer = []
    listen = threading.Thread(target=lambda: answer.append(far.stdout.read(4096)), daemon=True)
    listen.start()
    why = ""
    try:
        pack(entries, total, far.stdin, tell)
        far.stdin.close()
    except Refused as err:
        why = str(err)
    except (tarfile.TarError, OSError) as err:
        why = "" if computers.unreachable(err) else "changed"
    if why:
        far.kill()
    try:
        far.stdin.close()
    except OSError:
        pass
    code = far.wait()
    listen.join(5)
    top = sum(1 for _, at, _ in entries if "/" not in at)
    if not why and code == 0 and answer and f"kuwai-sent {top}\n".encode() in answer[0]:
        tell({"state": "done", "count": top, "total": total})
        return True
    said.seek(0)
    tell({"state": "failed", "reason": why or computers.reason(said.read(8192).decode("utf-8", "replace"))})
    return False
