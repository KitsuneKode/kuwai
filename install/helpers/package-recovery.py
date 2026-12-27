"""List only unowned files left by a cut that still match the package pacman plans to install."""
import hashlib
import os
from pathlib import Path
import re
import stat
import subprocess
import sys
import tarfile


def private_parents(root, path):
    for parent in path.parents:
        if parent == root:
            return True
        st = parent.lstat()
        if not stat.S_ISDIR(st.st_mode) or st.st_uid != os.geteuid() or st.st_mode & 0o022:
            return False
    return False


def matches(root, protected, caches, plan):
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
                        elif (member.isfile() and stat.S_ISREG(st.st_mode) and st.st_size == member.size
                              and not st.st_mode & 0o022):
                            with path.open("rb") as installed, archive.extractfile(member) as expected:
                                if hashlib.file_digest(installed, "sha256").digest() == hashlib.file_digest(expected, "sha256").digest():
                                    yield name
            break


if __name__ == "__main__":
    def lines(*args):
        return subprocess.check_output(args, text=True, env={"PATH": "/usr/bin", "LC_ALL": "C"}).splitlines()

    before = Path("/var/lib/kuwai/installer/queue/before")
    protected = set(os.fsdecode(before.read_bytes()).split("\0"))
    protected.update(lines("/usr/bin/pacman", "-Qql"))
    caches = [Path(d) for d in lines("/usr/bin/pacman-conf", "CacheDir") if d.startswith("/")]
    plan = lines("/usr/bin/pacman", "-Sup", "--needed", "--noconfirm", "--print-format", "%h %f", "--", *sys.argv[1:])
    for path in matches(Path("/"), protected, caches, plan):
        print(path)
