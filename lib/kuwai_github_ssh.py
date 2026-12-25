import os
import stat
import tempfile
from pathlib import Path

MARK = b"# kuwai GitHub SSH on port 443\n"
HOST = MARK + b"Host github.com\n    HostName ssh.github.com\n    Port 443\n"
BLOCK = HOST + b"    ConnectTimeout 4\n    ConnectionAttempts 8\n    ServerAliveInterval 15\nHost *\n\n"
BLOCKS = (BLOCK, HOST + b"Host *\n\n")


def read(path):
    folder = path.parent
    if folder.is_symlink():
        raise ValueError
    if folder.exists():
        info = folder.stat()
        if not stat.S_ISDIR(info.st_mode) or info.st_uid != os.getuid() or info.st_mode & 0o022:
            raise ValueError
    try:
        fd = os.open(path, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK)
    except FileNotFoundError:
        return None
    with os.fdopen(fd, "rb") as stream:
        info = os.fstat(fd)
        if (not stat.S_ISREG(info.st_mode) or info.st_uid != os.getuid() or info.st_nlink != 1
                or info.st_mode & 0o022 or info.st_size > 1024 * 1024):
            raise ValueError
        return stream.read(), info.st_ino, info.st_ctime_ns


def change(undo=False):
    path = Path.home() / ".ssh/config"
    try:
        before = read(path)
        original = before[0] if before else b""
        block = next((b for b in BLOCKS if original.startswith(b)), b"") if undo else BLOCK
        if not block:
            print("No unchanged kuwai preset at the top of the file. Nothing removed.")
            return 1
        if not undo and MARK.strip() in original:
            print("A kuwai preset already exists. Review it before changing it.")
            return 1
        print(("Remove from" if undo else "Add at") + " the top of ~/.ssh/config")
        print(block.decode())
        if not undo:
            print("Overrides later GitHub host, port and waiting time for SSH only. Check the host key on first use.")
            print("Undo with kuwai doctor --github-ssh --undo")
        if input("Type yes to save this change: ").strip() != "yes":
            print("Nothing changed.")
            return 0
        path.parent.mkdir(mode=0o700, exist_ok=True)
        if read(path) != before:
            raise ValueError
        with tempfile.NamedTemporaryFile(dir=path.parent, delete=False) as tmp:
            temp = Path(tmp.name)
            try:
                tmp.write(original[len(block):] if undo else block + original)
                tmp.flush()
                os.fsync(tmp.fileno())
                if read(path) != before:
                    raise ValueError
                os.replace(temp, path)
            finally:
                temp.unlink(missing_ok=True)
        print("GitHub SSH preset removed." if undo else "GitHub SSH now uses port 443 and tries again when a connection gets lost.")
        return 0
    except (OSError, ValueError, EOFError):
        print("Could not safely update the SSH settings. Check ownership, links and recent edits.")
        return 1
