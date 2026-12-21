from contextlib import contextmanager
import fcntl
import json
import os
import re
import secrets
import shlex
import shutil
import stat
import sys
import tempfile
import time


MAX_DEPTH = 3


def resolve_editor():
    for env_var in ("VISUAL", "EDITOR"):
        raw = os.environ.get(env_var, "").strip()
        if not raw:
            continue
        try:
            parts = shlex.split(raw)
        except ValueError:
            continue
        if not parts:
            continue
        prog = shutil.which(parts[0])
        if prog:
            return prog, parts[1:]
    prog = shutil.which("nvim") or shutil.which("vi")
    return (prog, []) if prog else (None, [])


def valid(name):
    return bool(name and not name.startswith(".") and ".." not in name
                and not re.search(r"[/\\\x00-\x1f\x7f]", name))


def enter(folder):
    fd = os.open(folder, os.O_DIRECTORY | os.O_NOFOLLOW)
    try:
        os.fchdir(fd)
    finally:
        os.close(fd)


def regular(name, fd=None):
    info = os.lstat(name, dir_fd=fd)
    if not stat.S_ISREG(info.st_mode) or info.st_nlink != 1:
        raise ValueError
    return info


@contextmanager
def folder_lock():
    fd = os.open(".", os.O_DIRECTORY)
    try:
        fcntl.flock(fd, fcntl.LOCK_EX)
        yield
    finally:
        os.close(fd)


def listing(query):
    rows = []
    folders = []
    snippets = {}
    for folder, dirs, files, fd in os.fwalk(".", follow_symlinks=False):
        depth = 0 if folder == "." else len(folder.split(os.sep)) - 1
        dirs[:] = [d for d in dirs if valid(d) and not os.path.islink(os.path.join(folder, d))]
        if folder == ".":
            folders = dirs.copy()
        if not query or depth >= MAX_DEPTH:
            dirs.clear()
        for name in files:
            if not valid(name) or not name.lower().endswith(".md"):
                continue
            try:
                info = regular(name, fd)
                rel = os.path.join(folder, name).removeprefix("./")
                match = False
                if query:
                    flags = os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK
                    with os.fdopen(os.open(name, flags, dir_fd=fd), encoding="utf-8", errors="replace") as src:
                        for line in src:
                            if query in line.casefold():
                                match = True
                                snippet = " ".join(line.strip().split())
                                if snippet:
                                    snippets[rel] = snippet[:120]
                                break
                rows.append([info.st_mtime, rel, match])
            except (OSError, ValueError):
                continue
    out = {"folders": sorted(folders, key=str.casefold), "rows": rows}
    if snippets:
        out["snippets"] = snippets
    print(json.dumps(out))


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
            print(json.dumps({"text": "", "mtime_ns": "missing"}))
            return
        if action not in ("write", "append", "editor", "ensure"):
            raise
    if action == "read":
        with os.fdopen(os.open(name, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK), "rb") as src:
            stamp = os.fstat(src.fileno()).st_mtime_ns
            text = src.read().decode("utf-8")
            if os.fstat(src.fileno()).st_mtime_ns != stamp:
                raise ValueError
            print(json.dumps({"text": text, "mtime_ns": str(stamp)}))
    elif action == "write":
        with tempfile.NamedTemporaryFile(dir=".", delete=False) as out:
            try:
                shutil.copyfileobj(sys.stdin.buffer, out)
                out.flush()
                os.fsync(out.fileno())
                stamp = os.fstat(out.fileno()).st_mtime_ns
                with folder_lock():
                    try:
                        current = str(regular(name).st_mtime_ns)
                    except FileNotFoundError:
                        current = "missing"
                    if args and args != (current,):
                        print(json.dumps({"conflict": True}))
                        sys.exit(2)
                    os.replace(out.name, name)
                print(json.dumps({"mtime_ns": str(stamp)}))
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
        with folder_lock(), os.fdopen(os.open(name, os.O_WRONLY | os.O_APPEND | os.O_CREAT | os.O_NOFOLLOW | os.O_NONBLOCK, 0o600), "ab") as out:
            if action == "append":
                shutil.copyfileobj(sys.stdin.buffer, out)
        if action == "editor":
            editor, extra = resolve_editor()
            if not editor:
                raise ValueError
            if extra:
                os.execv(editor, [editor, *extra, "--", name])
            os.execl(editor, editor, "--", name)
    else:
        raise ValueError


if __name__ == "__main__":
    os.umask(0o077)
    try:
        run(*sys.argv[1:])
    except (OSError, ValueError):
        sys.exit(1)
