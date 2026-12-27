#!/usr/bin/env python3
"""kuwai in a real virtual machine: install it, break it, cut its power, take it back.

  tests/vm/lab.py list                 the scenarios, and what the last run of each said
  tests/vm/lab.py run NAME… | all      run them (what they build on is made first, once)
  tests/vm/lab.py shell STAGE          start a copy of a stage and print how to reach it; Ctrl+C ends it
  tests/vm/lab.py image                one file with kuwai installed, to try in GNOME Boxes or virt-manager
  tests/vm/lab.py clean                delete the machine's disks and downloads (evidence stays)

A run can be stopped and started again: finished stages (base, ready, installed) are kept as disks,
and `all` skips scenarios that already passed on this commit (--again runs them anyway).
Everything lives in KUWAI_VM_LAB (default ~/.cache/kuwai-vm; about 15 GB). One machine at a time,
4 cores, 3 GB. It needs /dev/kvm, qemu, edk2-ovmf, mtools and Arch's keyring, and no root.
"""
import argparse
import fcntl
import json
import os
import re
import shutil
import subprocess
import sys
import time
import traceback
from pathlib import Path

HERE = Path(__file__).resolve().parent
REPO = HERE.parent.parent
sys.path.insert(0, str(HERE))
sys.dont_write_bytecode = True

import machine  # noqa: E402
from machine import LabError, Machine  # noqa: E402

LAB = Path(os.environ.get("KUWAI_VM_LAB") or Path.home() / ".cache" / "kuwai-vm")
PORT = int(os.environ.get("KUWAI_VM_PORT", "22541"))
ISO_URL = "https://geo.mirror.pkgbuild.com/iso/latest/archlinux-x86_64.iso"
ISO_KEY = "3E80CA1A8B89F69CBA57D98A76A5EF9054449A5C"
PASSWORD = "lantern-7"
RESULTS = LAB / "results.json"


def say(text):
    print(f"{time.strftime('%H:%M:%S')}  {text}", flush=True)


def sh(*cmd, **kw):
    r = subprocess.run([str(c) for c in cmd], capture_output=True, text=True, **kw)
    if r.returncode:
        raise LabError(f"{' '.join(map(str, cmd))[:200]}: {(r.stdout + r.stderr)[-1000:]}")
    return r.stdout


def revision():
    head = sh("git", "-C", REPO, "rev-parse", "--short=12", "HEAD").strip()
    return head


class Lab:
    def __init__(self):
        for d in ("iso", "disks", "evidence", "run", "tmp"):
            (LAB / d).mkdir(parents=True, exist_ok=True)
        self.lock = (LAB / "run" / "lock").open("w")
        try:
            fcntl.flock(self.lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError:
            sys.exit("another run is using the machine; one at a time")
        self.key = LAB / "run" / "id_ed25519"
        if not self.key.exists():
            sh("ssh-keygen", "-q", "-t", "ed25519", "-N", "", "-C", "kuwai-vm-lab", "-f", self.key)
        self.open = []
        machine.ENVIRONMENT.update(self.modules())

    def disk(self, stage):
        return LAB / "disks" / f"{stage}.qcow2"

    def overlay(self, stage, name):
        """A disk that starts as `stage` and keeps its own changes."""
        dst = self.disk(name)
        dst.unlink(missing_ok=True)
        sh("qemu-img", "create", "-q", "-f", "qcow2", "-F", "qcow2", "-b", self.disk(stage), dst)
        shutil.copyfile(self.disk(stage).with_suffix(".vars.fd"), dst.with_suffix(".vars.fd"))
        return dst

    def machine(self, stage, name, **kw):
        m = Machine(LAB, self.overlay(stage, name), name, PORT, **kw).start()
        self.open.append(m)
        m.wait_ssh()
        return m

    def drop(self, name):
        self.disk(name).unlink(missing_ok=True)
        self.disk(name).with_suffix(".vars.fd").unlink(missing_ok=True)

    def close(self):
        for m in self.open:
            m.cut()
        self.open = []

    def need(self, stage):
        if not self.disk(stage).exists():
            STAGES[stage](self)

    def signed(self, path, sig, key="[0-9A-F]{40}"):
        """Refuse a download that isn't signed by one of Arch's own keys."""
        ring = LAB / "iso" / "arch-keys.gpg"
        if not ring.exists():
            sh("gpg", "--homedir", LAB / "tmp", "--batch", "--yes", "--dearmor", "-o", ring, "/usr/share/pacman/keyrings/archlinux.gpg")
        said = subprocess.run(["gpgv", "--status-fd", "1", "--keyring", str(ring), str(sig), str(path)], capture_output=True, text=True)
        if said.returncode or not re.search(rf"^\[GNUPG:\] VALIDSIG {key} ", said.stdout, re.M):
            path.unlink()
            raise LabError(f"{path.name} isn't signed by an Arch key, so it was deleted: {said.stderr}")
        return said.stdout + said.stderr

    def modules(self):
        """QEMU's display parts, from Arch's signed packages, when this computer doesn't have them installed."""
        there = Path("/usr/lib/qemu")
        if (there / "ui-egl-headless.so").exists() and (there / "hw-display-virtio-vga-gl.so").exists():
            return {}
        out = LAB / "iso" / "modules"
        if not (out / "done").exists():
            shutil.rmtree(out, ignore_errors=True)
            out.mkdir()
            qemu = sh("pacman", "-Q", "qemu-common").split()[1]
            virgl = re.search(r"^Version\s*: (\S+)", sh("pacman", "-Si", "virglrenderer"), re.M).group(1)
            parts = [(f"qemu-{n}", qemu) for n in ("ui-opengl", "ui-egl-headless", "hw-display-virtio-gpu", "hw-display-virtio-gpu-gl",
                                                    "hw-display-virtio-vga", "hw-display-virtio-vga-gl")] + [("virglrenderer", virgl)]
            for name, version in parts:
                file = f"{name}-{version}-x86_64.pkg.tar.zst"
                for f in (file, file + ".sig"):
                    sh("curl", "-fsSL", "-o", out / f, f"https://archive.archlinux.org/packages/{name[0]}/{name}/{f.replace(':', '%3A')}")
                self.signed(out / file, out / (file + ".sig"))
                sh("bsdtar", "-xf", out / file, "-C", out, "usr/lib")
            (out / "done").touch()
        return {"QEMU_MODULE_DIR": str(out / "usr/lib/qemu"), "LD_LIBRARY_PATH": str(out / "usr/lib")}

    def iso(self):
        iso = LAB / "iso" / "archlinux-x86_64.iso"
        sig = iso.with_name(iso.name + ".sig")
        ok = iso.with_suffix(".checked")
        if ok.exists() and iso.exists():
            return iso
        if not sig.exists():
            sh("curl", "-fsS", "-o", sig, ISO_URL + ".sig")
        sh("nice", "-n", "10", "curl", "-fsS", "-C", "-", "-o", iso, ISO_URL)
        ok_text = self.signed(iso, sig, ISO_KEY)
        ok.write_text(ok_text)
        return iso


def base(lab):
    """A plain Arch, installed from its own signed ISO: ext4, systemd-boot, a user called ada."""
    iso = lab.iso()
    boot = LAB / "iso" / "boot"
    boot.mkdir(exist_ok=True)
    names = sh("bsdtar", "-tf", iso).splitlines()
    entry = next(n for n in names if re.match(r"loader/entries/\d+-archiso-linux\.conf|loader/entries/.*linux.*\.conf", n) and "speech" not in n and "memtest" not in n)
    sh("bsdtar", "-xf", iso, "-C", boot, entry, "arch/boot/x86_64/vmlinuz-linux", "arch/boot/x86_64/initramfs-linux.img")
    options = re.search(r"^options\s+(.*)$", (boot / entry).read_text(), re.M).group(1)
    seed = LAB / "run" / "seed.img"
    seed.unlink(missing_ok=True)
    sh("truncate", "-s", "8M", seed)
    sh("mkfs.fat", "-n", "CIDATA", seed)
    mirrors = [m.group(1) for m in re.finditer(r"^Server\s*=\s*(\S+)", Path("/etc/pacman.d/mirrorlist").read_text(), re.M)][:3]
    mirrors.append("https://geo.mirror.pkgbuild.com/$repo/os/$arch")
    files = {
        "meta-data": "instance-id: kuwai-vm\nlocal-hostname: kuwai-vm\n",
        "user-data": "#!/bin/bash\nmkdir -p /run/lab && mount -o ro LABEL=CIDATA /run/lab && exec bash /run/lab/arch.sh\n",
        "seed.env": "PASSWORD='%s'\nMIRRORS=(%s)\n" % (PASSWORD, " ".join(f"'{m}'" for m in mirrors)),
        "lab.pub": lab.key.with_suffix(".pub").read_text(),
        "arch.sh": (HERE / "guest" / "arch.sh").read_text(),
    }
    for name, text in files.items():
        (LAB / "tmp" / name).write_text(text)
        sh("mcopy", "-i", seed, LAB / "tmp" / name, f"::{name}")
    disk = lab.disk("base.part")
    lab.drop("base.part")
    sh("qemu-img", "create", "-q", "-f", "qcow2", disk, "20G")
    m = Machine(LAB, disk, "base", PORT, extra=[
        "-kernel", str(boot / "arch/boot/x86_64/vmlinuz-linux"), "-initrd", str(boot / "arch/boot/x86_64/initramfs-linux.img"),
        "-append", options + " console=ttyS0,115200 systemd.mask=serial-getty@ttyS0.service", "-drive", f"file={iso},media=cdrom,readonly=on,format=raw",
        "-drive", f"if=virtio,file={seed},format=raw,readonly=on"])
    m.serial.unlink(missing_ok=True)
    started = time.time()
    lab.open.append(m.start())
    while m.running() and time.time() - started < 1500:
        text = m.serial.read_text(errors="replace")
        if "LAB-BASE-FAILED" in text:
            break
        time.sleep(2)
    text = m.serial.read_text(errors="replace")
    if "LAB-BASE-DONE" not in text or m.running():
        m.picture("stuck")
        raise LabError(f"Arch didn't install: {m.serial}")
    publish(lab, "base.part", "base")
    say(f"base: Arch installed in {time.time() - started:.0f} s")


def keep_journal(m):
    for name, args in (("journal", "-b -o short-monotonic"), ("journal-before", "-b -1 -o short-monotonic"), ("journal-errors", "-b -p err")):
        text = m.ssh(f"journalctl --no-pager {args}", root=True, check=False, timeout=30).stdout
        if text:
            (m.evidence / f"{name}.txt").write_text(text)


def publish(lab, part, name):
    lab.disk(part).rename(lab.disk(name))
    lab.disk(part).with_suffix(".vars.fd").rename(lab.disk(name).with_suffix(".vars.fd"))


WANTED = """. install/helpers/queue.sh
{ for f in packages/core.txt packages/fonts.txt; do pkg_file_names $f; done; profile_packages desktop packages/profiles
  printf '%s\\n' greetd rsync plymouth mesa python git gnupg; } | sort -u"""


def ready(lab):
    """The same Arch with kuwai's source, and the packages downloaded but not installed."""
    lab.need("base")
    m = lab.machine("base", "ready.part")
    source(m)
    started = time.time()
    m.ssh("pacman -Sy --noconfirm archlinux-keyring", root=True, timeout=300, check=False)
    names = m.ssh(f"cd ~/kuwai && {WANTED}").stdout.split()
    known = m.ssh("pacman -Ssq", timeout=60).stdout.split()
    m.stream("pacman -Suw --noconfirm " + " ".join(n for n in names if n in set(known)), "download.log", root=True)
    size = m.ssh("du -sm /var/cache/pacman/pkg | cut -f1", root=True).stdout.strip()
    say(f"ready: packages downloaded in {time.time() - started:.0f} s, {size} MB not in the host's cache")
    m.shutdown()
    publish(lab, "ready.part", "ready")


def source(m, ref="HEAD"):
    """This checkout's commit as a clone in ada's home, the way a developer would have it."""
    clone = LAB / "tmp" / "clone"
    shutil.rmtree(clone, ignore_errors=True)
    sh("git", "clone", "-q", "--depth", "3", "--no-local", "file://" + str(REPO), clone)
    sh("git", "-C", clone, "checkout", "-q", "-B", "main")
    sh("git", "-C", clone, "remote", "set-url", "origin", "/srv/kuwai.git")
    tar = subprocess.run(["tar", "-C", str(clone.parent), "--transform", "s,^clone,kuwai,", "-cf", "-", "clone"], capture_output=True, check=True)
    m.ssh("rm -rf ~/kuwai && tar -xf - -C ~", stdin=tar.stdout, timeout=300)
    m.ssh("install -d -o ada -g ada /srv/kuwai.git", root=True)
    m.ssh("rm -rf /srv/kuwai.git/* && git clone -q --bare --no-local ~/kuwai /srv/kuwai.git 2>&1 && git -C ~/kuwai log --oneline -1")
    shutil.rmtree(clone, ignore_errors=True)


def fingerprint(m, name):
    text = m.ssh("cat > /run/fp.sh && bash /run/fp.sh", root=True, timeout=240,
                 stdin=(HERE / "guest" / "fingerprint.sh").read_bytes()).stdout
    (m.evidence / f"{name}.fingerprint").write_text(text)
    return text.splitlines()


def key_of(line):
    kind, rest = line.split(" ", 1)
    return (kind, rest.split(" 0o")[0] if kind == "file" else rest.split(" ")[0])


def compare(m, name, before, after, ignore=()):
    """What is new, gone and changed between two fingerprints; written as evidence, returned as lines."""
    b, a = {key_of(x): x for x in before}, {key_of(x): x for x in after}
    lines = [f"+ {a[k]}" for k in a if k not in b] + [f"- {b[k]}" for k in b if k not in a]
    lines += [f"~ {b[k]}\n    now {a[k].split(' ', 1)[1]}" for k in a if k in b and a[k] != b[k]]
    lines = sorted((x for x in lines if not any(re.search(p, x) for p in ignore)), key=lambda x: x[2:])
    (m.evidence / f"{name}.diff").write_text("\n".join(lines) + "\n")
    return lines


def installed(lab):
    """The ready machine with kuwai on it: what the `fresh` scenario leaves."""
    if run(lab, ["fresh"], True):
        raise LabError("the first install failed, so nothing that builds on it can run")


def released(lab):
    """A machine installed from a signed release: what the `signed` scenario leaves."""
    if run(lab, ["signed"], True):
        raise LabError("the signed install failed, so nothing that builds on it can run")


STAGES = {"base": base, "ready": ready, "installed": installed, "released": released}


def record(name, **what):
    data = json.loads(RESULTS.read_text()) if RESULTS.exists() else {}
    data[name] = what
    folder = LAB / "evidence" / name
    folder.mkdir(parents=True, exist_ok=True)
    (folder / "result.json").write_text(json.dumps(what, indent=2) + "\n")
    tmp = RESULTS.with_suffix(".tmp")
    tmp.write_text(json.dumps(data, indent=1))
    tmp.replace(RESULTS)


def results():
    return json.loads(RESULTS.read_text()) if RESULTS.exists() else {}


def image(lab):
    """The installed machine without the lab's keys, logs and downloads, as one file; then a look at it on a machine with no 3D."""
    lab.need("installed")
    started = time.time()
    m = lab.machine("installed", "image.part")
    m.ssh("bash -s", root=True, stdin=(HERE / "guest" / "image.sh").read_bytes(), timeout=300)
    m.proc.wait(120)
    out = LAB / "image" / f"kuwai-{(REPO / 'VERSION').read_text().strip()}-{revision()[:8]}.qcow2"
    out.parent.mkdir(exist_ok=True)
    out.unlink(missing_ok=True)
    sh("nice", "-n", "10", "ionice", "-c", "3", "qemu-img", "convert", "-m", "4", "-c", "-O", "qcow2", "-o", "compression_type=zstd",
       lab.disk("image.part"), out)
    took = time.time() - started
    digest = sh("sha256sum", out).split()[0]
    out.with_suffix(".qcow2.sha256").write_text(f"{digest}  {out.name}\n")
    say(f"{out}: {out.stat().st_size / 1e6:.0f} MB in {took:.0f} s, sha256 {digest}")
    lab.drop("image.part")
    look = lab.disk("image-look")
    look.unlink(missing_ok=True)
    look.with_suffix(".vars.fd").unlink(missing_ok=True)
    sh("qemu-img", "create", "-q", "-f", "qcow2", "-F", "qcow2", "-b", out, look)
    m = Machine(LAB, look, "image", PORT, plain=True).start()
    lab.open.append(m)
    time.sleep(75)
    m.picture("login")
    m.type("kuwai")
    m.press("ret")
    time.sleep(60)
    m.picture("desktop")
    m.cut()
    lab.drop("image-look")
    say(f"what it looks like: {m.evidence}")


def run(lab, names, again):
    rev, failed = revision(), []
    for name in names:
        last = results().get(name, {})
        if not again and last.get("passed") and last.get("revision") == rev:
            say(f"{name}: passed already on {rev}")
            continue
        say(f"{name}: {SCENARIOS[name].__doc__.splitlines()[0]}")
        started, facts = time.time(), {}
        old = LAB / "evidence" / name
        shutil.rmtree(old.with_name(name + ".previous"), ignore_errors=True)
        if old.exists():
            old.rename(old.with_name(name + ".previous"))
        try:
            why = SCENARIOS[name](lab, facts) or ""
            passed = True
        except (LabError, OSError, subprocess.SubprocessError) as e:
            why, passed = str(e), False
            for m in lab.open:
                if m.running():
                    m.picture("failed")
                    keep_journal(m)
            (LAB / "evidence" / name).mkdir(parents=True, exist_ok=True)
            (LAB / "evidence" / name / "failure.txt").write_text(traceback.format_exc())
        finally:
            lab.close()
        if passed and name not in KEPT:
            lab.drop(name)
        record(name, passed=passed, why=why, facts=facts, revision=rev, seconds=round(time.time() - started), when=time.strftime("%F %T"))
        say(f"{name}: {'PASS' if passed else 'FAIL'} in {time.time() - started:.0f} s {why[:1500]}")
        for k, v in facts.items():
            say(f"    {k}: {v}")
        if not passed:
            failed.append(name)
    return failed


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("command", choices=["list", "run", "shell", "image", "clean"])
    ap.add_argument("names", nargs="*")
    ap.add_argument("--again", action="store_true")
    a = ap.parse_args()
    if a.command == "list":
        for name, f in SCENARIOS.items():
            r = results().get(name)
            state = "not run" if not r else f"{'PASS' if r['passed'] else 'FAIL'} {r['revision']} {r['when']} ({r['seconds']} s)"
            print(f"{name:18} {state:52} {f.__doc__.splitlines()[0]}")
        return
    if a.command == "clean":
        for d in ("disks", "iso", "tmp"):
            shutil.rmtree(LAB / d, ignore_errors=True)
        return
    lab = Lab()
    try:
        if a.command == "shell":
            stage = (a.names or ["installed"])[0]
            lab.need(stage)
            m = lab.machine(stage, "shell")
            print("ada:", " ".join(m.ssh_command("", False)), "\nroot:", " ".join(m.ssh_command("", True)), "\nQMP:", m.sock)
            while m.running():
                time.sleep(1)
            return
        if a.command == "image":
            image(lab)
            return
        names = list(SCENARIOS) if a.names == ["all"] or not a.names else a.names
        for n in names:
            if n not in SCENARIOS and n not in STAGES:
                sys.exit(f"no scenario called {n}")
        for n in [n for n in names if n in STAGES and n not in SCENARIOS]:
            lab.need(n)
        failed = run(lab, [n for n in names if n in SCENARIOS], a.again)
        sys.exit(1 if failed else 0)
    finally:
        lab.close()


if __name__ == "__main__":
    sys.modules["lab"] = sys.modules[__name__]
    from scenarios import KEPT, SCENARIOS
    if sys.argv[1:2] == ["list"] or any(name.startswith(("proof-", "shell-")) for name in sys.argv[2:]):
        import recovery
    main()
