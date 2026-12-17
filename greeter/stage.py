from contextlib import ExitStack
import fcntl
import hashlib
import json
import os
from pathlib import Path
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


def check_dest(dest, top, uid):
    secure(dest, top, uid)
    for name in (*CODE, STAMP):
        path = dest / name
        if os.path.lexists(path):
            secure(path, top, uid)
            if path.is_dir() != (name in ("lib", "shell")):
                raise RuntimeError(f"Unexpected type: {path}")
            if path.is_dir():
                inventory(dest, [name], uid, verify_paths_only=True)
    home = dest / "home"
    if home.is_symlink() or (home.exists() and not home.is_dir()):
        raise RuntimeError("Refusing unsafe greeter home")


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
    if dest.exists():
        subprocess.run(["/usr/bin/mv", "--exchange", "--no-copy", "-T", src, dest], check=True)
    else:
        src.rename(dest)


def publish(src, dest, top, expected):
    uid = os.geteuid()
    secure(dest, top, uid)
    with ExitStack() as stack:
        lock = os.open(dest, os.O_DIRECTORY | os.O_NOFOLLOW)
        stack.callback(os.close, lock)
        fcntl.flock(lock, fcntl.LOCK_EX)
        check_dest(dest, top, uid)
        with tempfile.TemporaryDirectory(dir=dest) as tmp:
            fresh = Path(tmp) / "code"
            copy_checked(src, fresh, expected, SCRIPTS)
            if (fresh / STAMP).read_bytes() != encode(inventory(fresh, CODE, uid)):
                raise RuntimeError("Invalid greeter manifest")
            replaced = []
            try:
                for name in (*CODE, STAMP):
                    swap(fresh / name, dest / name)
                    replaced.append(name)
                if digest(dest, (*CODE, STAMP)) != expected:
                    raise RuntimeError("Installed greeter failed verification")
            except BaseException:
                for name in reversed(replaced):
                    swap(dest / name, fresh / name)
                raise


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
