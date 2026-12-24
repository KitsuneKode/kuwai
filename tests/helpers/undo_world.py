"""A pretend Arch machine for the undo tests: pacman's log, its database, its cache, kernels and
/boot, all in a temporary folder. Nothing here starts pacman, pacman-key, sudo or pkexec."""
import datetime
import os
from pathlib import Path
from types import SimpleNamespace

DAY = 1_798_000_000


def stamp(at):
    return datetime.datetime.fromtimestamp(at, datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%S+0000")


class World:
    def __init__(self, folder):
        self.top = Path(folder)
        self.log = self.top / "pacman.log"
        self.local = self.top / "db/local"
        self.cache = self.top / "cache"
        self.modules = self.top / "modules"
        self.boot = self.top / "boot"
        self.conf = self.top / "pacman.conf"
        for d in (self.local, self.cache, self.modules, self.boot, self.top / "staging"):
            d.mkdir(parents=True, mode=0o755)
        (self.local / "ALPM_DB_VERSION").write_text("9\n")
        self.conf.write_text("[options]\nLocalFileSigLevel = Optional\n\n[core]\nInclude = /etc/pacman.d/mirrorlist\n")
        self.log.write_bytes(b"")
        self.now = DAY
        self.ran = []
        self.said = []
        self.resolves = None
        self.archive = {}
        self.commit = 0

    def elsewhere(self):
        return {"LOG": str(self.log), "DBPATH": str(self.top / "db"), "PKG_CACHE": str(self.cache), "MODULES": str(self.modules),
                "BOOT": str(self.boot), "FSTAB": str(self.top / "fstab"), "PACMAN_CONF": str(self.conf), "ROOT_UID": os.getuid(),
                "BOOT_MIN_BYTES": 0, "cache_folder": lambda: None, "staging_dir": self.staging}

    def staging(self):
        d = self.top / "staging" / str(len(self.ran))
        d.mkdir(exist_ok=True)
        return str(d)

    def write(self, text):
        with open(self.log, "ab") as f:
            f.write(text if isinstance(text, bytes) else text.encode())

    def line(self, who, text):
        self.write(f"[{stamp(self.now)}] [{who}] {text}\n")

    def install(self, name, version, at=None, arch="x86_64", files=()):
        self.remove(name)
        d = self.local / f"{name}-{version}"
        d.mkdir()
        (d / "desc").write_text(f"%NAME%\n{name}\n\n%VERSION%\n{version}\n\n%ARCH%\n{arch}\n\n%INSTALLDATE%\n{self.now if at is None else at}\n\n")
        (d / "files").write_text("%FILES%\n" + "".join(f + "\n" for f in files))

    def remove(self, name):
        for d in self.local.iterdir():
            if d.is_dir() and d.name.rsplit("-", 2)[0] == name:
                for f in d.iterdir():
                    f.unlink()
                d.rmdir()

    def version(self, name):
        return next((d.name[len(name) + 1:] for d in self.local.iterdir() if d.name.rsplit("-", 2)[0] == name), "")

    def keep(self, name, version, sig="good", holds=None, arch="x86_64"):
        f = self.cache / f"{name}-{version}-{arch}.pkg.tar.zst"
        f.write_text(holds or f"{name} {version}")
        Path(str(f) + ".sig").write_text(sig)
        for p in (f, Path(str(f) + ".sig")):
            p.chmod(0o644)
        return f

    def transaction(self, command, changes, end="transaction completed", full=False, hooks=()):
        """changes: (verb, name, old, new) as pacman logs them; the database follows."""
        self.now += 60
        self.line("PACMAN", f"Running '{command}'")
        if full:
            self.line("PACMAN", "starting full system upgrade")
        for h in hooks:
            self.line("ALPM", f"running '{h}'...")
        self.line("ALPM", "transaction started")
        for verb, name, old, new in changes:
            self.line("ALPM", f"{verb} {name} ({old} -> {new})" if new else f"{verb} {name} ({old})")
            if verb == "removed":
                self.remove(name)
            else:
                self.install(name, new or old)
        if end:
            self.line("ALPM", end)

    def update(self, *changes, **kw):
        self.transaction("/usr/bin/pacman -Su --noconfirm --needed", changes, full=True, **kw)

    def kernel(self, name, version, release):
        for d in self.modules.iterdir():
            if (d / "pkgbase").read_text().strip() == name:
                for f in d.iterdir():
                    f.unlink()
                d.rmdir()
        d = self.modules / release
        d.mkdir()
        (d / "pkgbase").write_text(name + "\n")
        (d / "vmlinuz").write_text(f"{name} {version}")
        (d / "modules.dep").write_text("")
        (self.boot / f"vmlinuz-{name}").write_text(f"{name} {version}")

    def typical(self):
        """Two ordinary packages updated together, their older files still in the cache."""
        for name, old in (("firefox", "151.0-1"), ("mesa", "1:26.2.1-1"), ("bash", "5.3-1")):
            self.install(name, old, at=DAY - 1000)
            self.keep(name, old)
        self.update(("upgraded", "firefox", "151.0-1", "151.0.1-1"), ("upgraded", "mesa", "1:26.2.1-1", "1:26.2.2-1"))
        return self

    def fake(self, ur, monkeypatch):
        """bin/kuwai-update-root's module on this machine: pacman and pacman-key are these functions."""
        for name, value in self.elsewhere().items():
            monkeypatch.setattr(ur, name, value)

        def run(cmd, **_):
            self.ran.append(cmd)
            if cmd[0] == ur.PACMAN_KEY:
                return SimpleNamespace(returncode=0 if Path(cmd[2]).read_text() == "good" else 1, stdout="", stderr="")
            if cmd[:2] == [ur.PACMAN, "-U"] and "--print" in cmd:
                assert "LocalFileSigLevel = Required TrustedOnly" in Path(cmd[cmd.index("--config") + 1]).read_text()
                names = [Path(f).read_text() for f in cmd[cmd.index("--") + 1:]]
                return SimpleNamespace(returncode=0, stdout="\n".join(self.resolves or names) + "\n", stderr="")
            raise AssertionError(f"not faked: {cmd}")

        def pacman(args, conf=None):
            self.ran.append(["pacman", *args])
            targets = args[args.index("--") + 1:]
            if "-w" in args:
                for url in targets:
                    if url not in self.archive:
                        return 1
                    name, version = self.archive[url]
                    self.keep(name, version)
                return 0
            if self.commit:
                return self.commit
            moved = [Path(f).read_text().split() for f in targets]
            self.transaction("/usr/bin/pacman -U", [("downgraded", n, self.version(n), v) for n, v in moved])
            return 0
        monkeypatch.setattr(ur.subprocess, "run", run)
        monkeypatch.setattr(ur, "pacman", pacman)
        monkeypatch.setattr(ur, "run_tool", lambda cmd: self.ran.append(cmd) or 0)
        monkeypatch.setattr(ur, "say", lambda **m: self.said.append(m))
        return ur

    def changed(self):
        """The pacman runs that can have changed a package."""
        return [c for c in self.ran if c[0] == "pacman" and "-w" not in c]
