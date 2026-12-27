"""Recover new, unowned package paths that match the archive or were left empty by a previous boot."""
import hashlib
import os
from pathlib import Path
import re
import stat
import subprocess
import sys
import tarfile
import tempfile


def private_parents(root, path):
    for parent in path.parents:
        if parent == root:
            return True
        st = parent.lstat()
        if not stat.S_ISDIR(st.st_mode) or st.st_uid != os.geteuid() or st.st_mode & 0o022:
            return False
    return False


def quarantine(root, protected, scratch, boot):
    local = root / "var/lib/pacman/local"
    lock = local.parent / "db.lck"
    if "/var/lib/pacman/local" not in protected or not private_parents(root, local / "desc"):
        raise SystemExit("Cannot establish the original package records")
    fd = os.open(lock, os.O_CREAT | os.O_EXCL | os.O_WRONLY, 0)
    try:
        for entry in local.iterdir():
            st = entry.lstat()
            if (not stat.S_ISDIR(st.st_mode) or st.st_ctime >= boot or st.st_mode & 0o022
                    or st.st_uid != os.geteuid() or "/" + str(entry.relative_to(root)) in protected):
                continue
            parts = list(entry.iterdir())
            if all(p.name in {"desc", "files", "mtree", "install"} and p.lstat().st_ctime < boot
                   and stat.S_ISREG(p.lstat().st_mode) and p.lstat().st_size == 0 for p in parts):
                entry.rename(Path(tempfile.mkdtemp(dir=scratch)) / entry.name)
    finally:
        os.close(fd)
        lock.unlink()


def matches(root, protected, caches, plan, boot=0):
    for line in plan:
        digest, _, filename = line.partition(" ")
        if not re.fullmatch("[0-9a-f]{64}", digest) or not re.fullmatch(r"[-A-Za-z0-9_+@.:]+", filename):
            continue
        for cache in caches:
            pkg = cache / filename
            if pkg.is_symlink() or not pkg.is_file() or not private_parents(root, pkg):
                continue
            with pkg.open("rb") as stream:
                if hashlib.file_digest(stream, "sha256").hexdigest() != digest:
                    continue
                stream.seek(0)
                with tarfile.open(fileobj=stream, mode="r|*") as archive:
                    for member in archive:
                        name = member.name
                        if ("/" + name in protected or ".." in name.split("/") or
                                not re.fullmatch(r"usr/(bin|lib|lib32|include|share)/[-A-Za-z0-9_+@./]+", name)):
                            continue
                        path = root / name
                        if not os.path.lexists(path) or not private_parents(root, path):
                            continue
                        st = path.lstat()
                        if st.st_uid != os.geteuid() or st.st_nlink != 1:
                            continue
                        if member.issym() and stat.S_ISLNK(st.st_mode) and os.readlink(path) == member.linkname:
                            yield name
                        elif member.isfile() and stat.S_ISREG(st.st_mode) and not st.st_mode & 0o022:
                            if not st.st_size and st.st_ctime < boot:
                                yield name
                                continue
                            if st.st_size != member.size:
                                continue
                            with path.open("rb") as installed, archive.extractfile(member) as expected:
                                if hashlib.file_digest(installed, "sha256").digest() == hashlib.file_digest(expected, "sha256").digest():
                                    yield name
            break


if __name__ == "__main__":
    def lines(*args):
        return subprocess.check_output(args, text=True, env={"PATH": "/usr/bin", "LC_ALL": "C"}).splitlines()

    before = Path("/var/lib/kuwai/installer/queue/before")
    protected = set(os.fsdecode(before.read_bytes()).split("\0"))
    boot = next(int(line.split()[1]) for line in Path("/proc/stat").read_text().splitlines() if line.startswith("btime "))
    quarantine(Path("/"), protected, before.parent, boot)
    protected.update(lines("/usr/bin/pacman", "-Qql"))
    caches = [Path(d) for d in lines("/usr/bin/pacman-conf", "CacheDir") if d.startswith("/")]
    plan = lines("/usr/bin/pacman", "-Sup", "--needed", "--noconfirm", "--print-format", "%h %f", "--", *sys.argv[1:])
    for path in matches(Path("/"), protected, caches, plan, boot):
        print(path)
