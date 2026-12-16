import json
import os
import re
import secrets
import shutil
import stat
import sys
import tempfile
import time


def valid(name):
    return bool(name and not name.startswith(".") and ".." not in name
                and not re.search(r"[/\\\x00-\x1f\x7f]", name))


def enter(folder):
    fd = os.open(folder, os.O_DIRECTORY | os.O_NOFOLLOW)
    try:
        os.fchdir(fd)
    finally:
        os.close(fd)


def regular(name):
    info = os.lstat(name)
    if not stat.S_ISREG(info.st_mode) or info.st_nlink != 1:
        raise ValueError
    return info


def listing(query):
    rows = []
    folders = []
    for name in os.listdir():
        if not valid(name):
            continue
        try:
            if stat.S_ISDIR(os.lstat(name).st_mode):
                folders.append(name)
            elif name.lower().endswith(".md"):
                info = regular(name)
                match = False
                if query:
                    with os.fdopen(os.open(name, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK),
                                   encoding="utf-8", errors="replace") as src:
                        match = any(query in line.casefold() for line in src)
                rows.append([info.st_mtime, name, match])
        except (OSError, ValueError):
            continue
    print(json.dumps({"folders": sorted(folders, key=str.casefold), "rows": rows}))


def run(action, root, target, *args):
    if not root.startswith("/") or root == "/" or ".." in root.split("/"):
        raise ValueError
    os.makedirs(root, mode=0o700, exist_ok=True)
    enter(root)
    if target != root and not target.startswith(root + "/"):
        raise ValueError
    parts = target[len(root) + 1:].split("/") if target != root else []
    if not all(map(valid, parts)):
        raise ValueError
    if action == "list":
        for folder in parts:
            enter(folder)
        listing(sys.stdin.read().strip().casefold())
        return
    if not parts:
        raise ValueError
    name = parts.pop()
    for folder in parts:
        enter(folder)
    if action == "mkdir":
        os.mkdir(name, mode=0o700)
        return
    if not name.lower().endswith(".md"):
        raise ValueError
    if action == "create":
        with open(name, "x", encoding="utf-8") as out:
            out.write("# " + sys.stdin.read() + "\n\n")
        return
    if action == "restore":
        token, = args
        if not re.fullmatch(r"[a-f0-9]{32}", token):
            raise ValueError
        parent = os.open(".", os.O_DIRECTORY)
        try:
            enter(".kuwai-trash")
            enter(token)
            regular(name)
            os.link(name, name, dst_dir_fd=parent, follow_symlinks=False)
            os.unlink(name)
            os.fchdir(parent)
            enter(".kuwai-trash")
            os.rmdir(token)
        finally:
            os.close(parent)
        return
    try:
        regular(name)
    except FileNotFoundError:
        if action == "read" and not parts and re.fullmatch(r"inbox\.md|\d{4}-\d{2}-\d{2}\.md", name):
            return
        if action not in ("write", "append", "editor", "ensure"):
            raise
    if action == "read":
        with os.fdopen(os.open(name, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK), "rb") as src:
            shutil.copyfileobj(src, sys.stdout.buffer)
    elif action == "write":
        with tempfile.NamedTemporaryFile(dir=".", delete=False) as out:
            try:
                shutil.copyfileobj(sys.stdin.buffer, out)
                out.flush()
                os.fsync(out.fileno())
                os.replace(out.name, name)
            finally:
                if os.path.lexists(out.name):
                    os.unlink(out.name)
    elif action == "delete":
        if not parts and name == "inbox.md":
            raise ValueError
        token = secrets.token_hex(16)
        parent = os.open(".", os.O_DIRECTORY)
        try:
            os.makedirs(".kuwai-trash", mode=0o700, exist_ok=True)
            enter(".kuwai-trash")
            cutoff = time.time() - 30 * 86400
            for entry in os.scandir("."):
                try:
                    if entry.is_dir(follow_symlinks=False) and entry.stat(follow_symlinks=False).st_mtime < cutoff:
                        shutil.rmtree(entry.name)
                except OSError:
                    pass
            os.mkdir(token, mode=0o700)
            enter(token)
            os.rename(name, name, src_dir_fd=parent)
        finally:
            os.close(parent)
        print(token)
    elif action in ("append", "ensure", "editor"):
        with os.fdopen(os.open(name, os.O_WRONLY | os.O_APPEND | os.O_CREAT | os.O_NOFOLLOW | os.O_NONBLOCK, 0o600), "ab") as out:
            if action == "append":
                shutil.copyfileobj(sys.stdin.buffer, out)
        if action == "editor":
            editor = shutil.which("nvim") or shutil.which("vi")
            if not editor:
                raise ValueError
            os.execl(editor, editor, "--", name)
    else:
        raise ValueError


if __name__ == "__main__":
    os.umask(0o077)
    try:
        run(*sys.argv[1:])
    except (OSError, ValueError):
        sys.exit(1)
