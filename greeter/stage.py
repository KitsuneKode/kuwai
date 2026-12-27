from contextlib import ExitStack
import ctypes
import fcntl
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import stat
import subprocess
import sys
import tempfile


SCRIPTS = ("start", "session-start", "compositor-start", "keys", "wait-drm", "login-recover")
MODULES = ("brightness-client.py", "brightness.py")
CODE = (*SCRIPTS, "hyprland.lua", "shell", "lib", "code-revision")
STAMP = "code-manifest.json"


def secure(path, top, uid):
    if not path.is_absolute() or ".." in path.parts or not path.is_relative_to(top):
        raise RuntimeError(f"Invalid destination: {path}")
    current = top
    for part in ("", *path.relative_to(top).parts):
        current /= part
        try:
            st = current.lstat()
        except FileNotFoundError:
            break
        if st.st_uid != uid or st.st_mode & 0o022 or stat.S_ISLNK(st.st_mode):
            raise RuntimeError(f"{current} isn't root's alone")
        if not stat.S_ISDIR(st.st_mode) and not (
            current == path and stat.S_ISREG(st.st_mode) and st.st_nlink == 1
        ):
            raise RuntimeError(f"Unsafe installation path: {current}")


def inventory(base, names, uid=None, *, verify_paths_only=False):
    hashes = {}

    def visit(path):
        st = path.lstat()
        if uid is not None and (st.st_uid != uid or st.st_mode & 0o022):
            raise RuntimeError(f"Unsafe owner or permissions: {path}")
        if stat.S_ISDIR(st.st_mode):
            for child in path.iterdir():
                visit(child)
        elif stat.S_ISREG(st.st_mode) and st.st_nlink == 1:
            if verify_paths_only:
                return
            with path.open("rb") as stream:
                hashes[str(path.relative_to(base))] = hashlib.file_digest(stream, "sha256").hexdigest()
        else:
            raise RuntimeError(f"Unsafe entry: {path}")

    for name in names:
        visit(base / name)
    return hashes


def encode(hashes):
    return json.dumps(hashes, sort_keys=True, separators=(",", ":")).encode()


def digest(base, names):
    return hashlib.sha256(encode(inventory(base, names))).hexdigest()


def prepare(src, dst):
    dst.mkdir()
    if not any((src / "shell" / name).is_file() for name in ("shell.qml", "greeter.qml")):
        raise RuntimeError("Missing greeter shell")
    shutil.copytree(src / "shell", dst / "shell", symlinks=True)
    for name in (*SCRIPTS, "hyprland.lua"):
        shutil.copyfile(src / "greeter" / name, dst / name, follow_symlinks=False)
    shutil.copyfile(src / "code-revision", dst / "code-revision", follow_symlinks=False)
    modules = dst / "lib/brightness"
    modules.mkdir(parents=True)
    if (src / "lib/brightness").exists():
        for name in MODULES:
            shutil.copyfile(src / "lib/brightness" / name, modules / name, follow_symlinks=False)
    (dst / STAMP).write_bytes(encode(inventory(dst, CODE)))
    return digest(dst, (*CODE, STAMP))


KEYS_LAUNCHER = b'#!/bin/sh\nexec "$(readlink -f -- "$(dirname -- "$0")/current/keys")" "$@"\n'
ENTRIES = (*CODE, STAMP)


def generation_dir(dest, top, uid):
    secure(dest, top, uid)
    secure(dest / "generations", top, uid)
    link = dest / "current"
    if not os.path.lexists(link):
        return dest
    if not link.is_symlink() or link.lstat().st_uid != uid:
        raise RuntimeError("Unsafe greeter generation link")
    target = os.readlink(link)
    if not re.fullmatch(r"generations/[0-9a-f]{64}", target):
        raise RuntimeError("Invalid greeter generation")
    base = dest / target
    secure(base, top, uid)
    if not base.is_dir():
        raise RuntimeError("Missing greeter generation")
    return base


def active_code(dest, top, uid):
    base = generation_dir(dest, top, uid)
    if base == dest:
        return dest
    for name in ENTRIES:
        path = dest / name
        if name == "keys":
            secure(path, top, uid)
            if path.read_bytes() != KEYS_LAUNCHER or not path.stat().st_mode & 0o111:
                raise RuntimeError("Invalid greeter keys launcher")
        elif not path.is_symlink() or path.lstat().st_uid != uid or os.readlink(path) != "current/" + name:
            raise RuntimeError(f"Invalid greeter entry: {path}")
    return base


def check_dest(dest, top, uid):
    marker = dest / ".migrating"
    secure(marker, top, uid)
    if marker.is_file():
        base = generation_dir(dest, top, uid)
        for name in ENTRIES:
            path = dest / name
            if not os.path.lexists(path):
                continue
            if name != "keys" and path.is_symlink() and path.lstat().st_uid == uid and os.readlink(path) == "current/" + name:
                continue
            secure(path, top, uid)
            if path.is_dir():
                inventory(path, ["."], uid, verify_paths_only=True)
    else:
        base = active_code(dest, top, uid)
    for name in ENTRIES:
        path = base / name
        if os.path.lexists(path) and not (base == dest and marker.is_file() and path.is_symlink()):
            secure(path, top, uid)
            if path.is_dir() != (name in ("lib", "shell")):
                raise RuntimeError(f"Unexpected type: {path}")
            if path.is_dir():
                inventory(base, [name], uid, verify_paths_only=True)
    home = dest / "home"
    if home.is_symlink() or (home.exists() and not home.is_dir()):
        raise RuntimeError("Refusing unsafe greeter home")
    return base


def copy_checked(src, dst, expected, executable=()):
    dst.mkdir(mode=0o755)
    for root, dirs, files, fd in os.fwalk(src, follow_symlinks=False):
        rel = Path(root).relative_to(src)
        folder = dst / rel
        for name in dirs:
            if not stat.S_ISDIR(os.stat(name, dir_fd=fd, follow_symlinks=False).st_mode):
                raise RuntimeError(f"Linked stage folder: {name}")
            (folder / name).mkdir(mode=0o755)
        for name in files:
            handle = os.open(name, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK, dir_fd=fd)
            with os.fdopen(handle, "rb") as stream:
                if not stat.S_ISREG(os.fstat(handle).st_mode):
                    raise RuntimeError(f"Invalid staged file: {name}")
                with (folder / name).open("xb") as out:
                    shutil.copyfileobj(stream, out)
                    os.fchmod(out.fileno(), 0o755 if str(rel / name) in executable else 0o644)
    if digest(dst, ["."]) != expected:
        raise RuntimeError("Stage changed after check")


def swap(src, dest):
    if not os.path.lexists(dest):
        src.rename(dest)
        return
    libc = ctypes.CDLL(None, use_errno=True)
    at_fdcwd, rename_exchange = -100, 2
    if libc.renameat2(at_fdcwd, os.fsencode(src), at_fdcwd, os.fsencode(dest), rename_exchange):
        error = ctypes.get_errno()
        raise OSError(error, os.strerror(error), dest)


def preserve_legacy(dest, top, uid, work, rollback):
    old = work / "previous"
    old.mkdir()
    for name in ENTRIES:
        path = dest / name
        if path.is_symlink() or (name == "keys" and path.is_file() and path.read_bytes() == KEYS_LAUNCHER):
            continue
        if path.is_dir():
            shutil.copytree(path, old / name)
        elif path.exists():
            shutil.copy2(path, old / name)
    if any(old.iterdir()):
        previous = dest / "generations" / digest(old, ["."])
        secure(previous, top, uid)
        if not previous.exists():
            old.rename(previous)
            rollback.callback(previous.rename, old)
        else:
            inventory(previous, ["."], uid, verify_paths_only=True)
            if digest(previous, ["."]) != previous.name:
                raise RuntimeError("Invalid previous greeter generation")
        (dest / "current").symlink_to(previous.relative_to(dest))
        rollback.callback((dest / "current").unlink)


def migrate_entries(dest, work, rollback):
    for name in ENTRIES:
        path = dest / name
        entry = work / name
        if name == "keys":
            entry.write_bytes(KEYS_LAUNCHER)
            entry.chmod(0o755)
        else:
            entry.symlink_to("current/" + name)
        swap(entry, path)
        rollback.callback(swap, path, entry)


def on_disk(top):
    if top == Path("/"):
        os.sync()


def publish(src, dest, top, expected):
    uid = os.geteuid()
    secure(dest, top, uid)
    with ExitStack() as stack:
        lock = os.open(dest, os.O_DIRECTORY | os.O_NOFOLLOW)
        stack.callback(os.close, lock)
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        base = check_dest(dest, top, uid)
        with tempfile.TemporaryDirectory(dir=dest) as tmp, ExitStack() as rollback:
            work = Path(tmp)
            fresh = work / "code"
            copy_checked(src, fresh, expected, SCRIPTS)
            if (fresh / STAMP).read_bytes() != encode(inventory(fresh, CODE, uid)):
                raise RuntimeError("Invalid greeter manifest")
            generations = dest / "generations"
            generations.mkdir(mode=0o755, exist_ok=True)
            marker = dest / ".migrating"
            if base == dest:
                marker.touch(mode=0o600)
                preserve_legacy(dest, top, uid, work, rollback)
            if marker.is_file():
                on_disk(top)
                migrate_entries(dest, work, rollback)
            on_disk(top)
            generation = generations / expected
            secure(generation, top, uid)
            if generation.exists():
                inventory(generation, ["."], uid, verify_paths_only=True)
            if not generation.exists() or digest(generation, ["."]) != expected:
                swap(fresh, generation)
                rollback.callback(swap, generation, fresh)
            with ExitStack() as publication:
                directory = os.open(generations, os.O_DIRECTORY | os.O_NOFOLLOW)
                publication.callback(os.close, directory)
                os.fsync(directory)
            current = dest / "current"
            pending = work / "next"
            pending.symlink_to(generation.relative_to(dest))
            backup = work / "restore"
            if current.is_symlink():
                backup.symlink_to(os.readlink(current))
            pending.replace(current)
            if backup.is_symlink():
                rollback.callback(backup.replace, current)
            else:
                rollback.callback(current.unlink)
            if digest(active_code(dest, top, uid), ["."]) != expected:
                raise RuntimeError("Installed greeter failed verification")
            os.fsync(lock)
            rollback.pop_all()
            marker.unlink(missing_ok=True)
            os.fsync(lock)


def install_paths(top):
    dest = top / "var/lib/kuwai-greeter"
    check_dest(dest, top, os.geteuid())
    keep = dest / "original"
    secure(keep, top, os.geteuid())
    if keep.exists():
        inventory(dest, ["original"], os.geteuid(), verify_paths_only=True)
    for name in ("pam.d/greetd", "greetd/config.toml", "systemd/system/getty@tty1.service.d/override.conf",
                 "systemd/system/greetd.service.d/wait-drm.conf", "systemd/system/kuwai-login-recover.service"):
        secure(top / "etc" / name, top, os.geteuid())


def installer(args):
    os.umask(0o022)
    top = Path("/") if os.geteuid() == 0 else Path(os.environ["KUWAI_SYSROOT"])
    if args[0] == "check":
        install_paths(top)
    elif args[0] == "prepare":
        src = Path(args[1])
        secure(src, top, os.geteuid())
        if not src.is_dir() or src.stat().st_mode & 0o077:
            raise RuntimeError("Staging requires a private folder")
        print(prepare(src, src / "_greeter"))
    elif args[0] == "publish":
        publish(Path(args[1]) / "_greeter", top / "var/lib/kuwai-greeter", top, args[2])


if __name__ == "__main__":
    try:
        installer(sys.argv[1:])
    except (OSError, RuntimeError, subprocess.CalledProcessError) as exc:
        sys.exit(f"Greeter installation refused: {exc}")
