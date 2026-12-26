"""One throwaway virtual machine: start, watch, type into it, cut its power, take pictures of it.

Everything goes to the machine's own QMP socket, serial line or SSH port on 127.0.0.1. Nothing here
reaches the desktop it runs on. The process gets its own scope: 4 cores, 3 GB, nice 10, idle I/O.
"""
import json
import os
import re
import shlex
import shutil
import signal
import socket
import subprocess
import time
from pathlib import Path

OVMF = Path("/usr/share/edk2/x64")
ENVIRONMENT = {}
GRIM = """for s in $(ls -t /run/user/*/wayland-[0-9] 2>/dev/null); do
    d=${s%/*}; u=$(stat -c %U "$s")
    runuser -u "$u" -- env XDG_RUNTIME_DIR="$d" WAYLAND_DISPLAY="${s##*/}" timeout 8 grim - 2>/dev/null && exit
done"""
KEYS = {" ": "spc", "\n": "ret", "-": "minus", ".": "dot", "/": "slash", ",": "comma", "=": "equal", ";": "semicolon"}


class LabError(Exception):
    pass


def available_gb():
    for line in Path("/proc/meminfo").read_text().splitlines():
        if line.startswith("MemAvailable:"):
            return int(line.split()[1]) / 1048576
    return 0


def wait_for_memory(gb=5, patience=1800):
    end = time.time() + patience
    while available_gb() < gb:
        if time.time() > end:
            raise LabError(f"less than {gb} GB of memory stayed free for {patience // 60} minutes")
        time.sleep(10)


class Machine:
    def __init__(self, lab, disk, name, port, memory=2560, network=True, plain=False, extra=()):
        self.lab, self.disk, self.name, self.port = Path(lab), Path(disk), name, port
        self.memory, self.network, self.plain, self.extra = memory, network, plain, list(extra)
        self.evidence = self.lab / "evidence" / name
        self.evidence.mkdir(parents=True, exist_ok=True)
        self.serial = self.evidence / "serial.log"
        self.sock = self.lab / "run" / "qmp.sock"
        self.key = self.lab / "run" / "id_ed25519"
        self.proc = None

    def command(self):
        vars_file = self.disk.with_suffix(".vars.fd")
        if not vars_file.exists():
            shutil.copyfile(OVMF / "OVMF_VARS.4m.fd", vars_file)
        net = f"user,id=n0,hostfwd=tcp:127.0.0.1:{self.port}-:22" + ("" if self.network else ",restrict=on")
        cmd = ["qemu-system-x86_64", "-name", "kuwai-vm", "-machine", "q35,accel=kvm", "-cpu", "host", "-smp", "4",
               "-m", str(self.memory), "-nodefaults", "-no-user-config",
               "-drive", f"if=pflash,format=raw,readonly=on,file={OVMF}/OVMF_CODE.4m.fd",
               "-drive", f"if=pflash,format=raw,file={vars_file}",
               "-drive", f"if=none,id=d0,file={self.disk},format=qcow2,cache=none,aio=io_uring,discard=unmap",
               "-device", "virtio-blk-pci,drive=d0,bootindex=1",
               "-netdev", net, "-device", "virtio-net-pci,netdev=n0",
               "-device", "virtio-rng-pci",
               *(["-device", "virtio-vga,xres=1280,yres=800", "-display", "none"] if self.plain else
                 ["-device", "virtio-vga-gl,xres=1280,yres=800",
                  "-display", "egl-headless,rendernode=" + os.environ.get("KUWAI_VM_RENDER", "/dev/dri/renderD128")]),
               "-chardev", f"file,id=s0,path={self.serial},append=on", "-serial", "chardev:s0",
               "-qmp", f"unix:{self.sock},server=on,wait=off"]
        cache = Path("/var/cache/pacman/pkg")
        if cache.is_dir():
            cmd += ["-virtfs", f"local,path={cache},mount_tag=hostcache,security_model=none,readonly=on,multidevs=remap"]
        return cmd + self.extra

    def start(self):
        wait_for_memory()
        self.sock.unlink(missing_ok=True)
        with self.serial.open("a") as log:
            log.write(f"\n===== power on {time.strftime('%F %T')} =====\n")
        out = (self.evidence / "qemu.log").open("ab")
        self.proc = subprocess.Popen(
            ["systemd-run", "--user", "--scope", "--quiet", "--collect", "-p", "MemoryMax=3G", "-p", "MemorySwapMax=0",
             "-p", "CPUQuota=400%", "-p", "CPUWeight=20", "-p", "IOWeight=20", "--",
             "setpriv", "--pdeathsig", "KILL", "--", "nice", "-n", "10", "ionice", "-c", "3", *self.command()],
            env={**os.environ, **ENVIRONMENT}, stdin=subprocess.DEVNULL, stdout=out, stderr=out)
        out.close()
        end = time.time() + 30
        while not self.sock.exists():
            if self.proc.poll() is not None or time.time() > end:
                raise LabError(f"qemu didn't start: {(self.evidence / 'qemu.log').read_text()[-600:]}")
            time.sleep(0.1)
        return self

    def running(self):
        return self.proc is not None and self.proc.poll() is None

    def qmp(self, execute, **arguments):
        with socket.socket(socket.AF_UNIX) as s:
            s.settimeout(20)
            s.connect(str(self.sock))
            f = s.makefile("rw")
            f.readline()
            for msg in ({"execute": "qmp_capabilities"}, {"execute": execute, "arguments": arguments}):
                f.write(json.dumps(msg) + "\n")
                f.flush()
                while True:
                    line = f.readline()
                    if not line:
                        return {}
                    reply = json.loads(line)
                    if "error" in reply:
                        raise LabError(f"{execute}: {reply['error'].get('desc')}")
                    if "return" in reply:
                        break
            return reply["return"]

    def cut(self):
        """The power goes: the machine's process is killed, nothing in it gets a last word."""
        if self.running():
            for pid in self.pids():
                os.kill(pid, signal.SIGKILL)
            self.proc.wait(20)
        self.proc = None

    def pids(self):
        found = []
        for p in Path("/proc").glob("[0-9]*/cmdline"):
            try:
                if f"unix:{self.sock},server=on,wait=off".encode() in p.read_bytes().split(b"\0"):
                    found.append(int(p.parent.name))
            except OSError:
                pass
        return found

    def shutdown(self, patience=90):
        if not self.running():
            return
        self.ssh("systemctl poweroff", root=True, check=False, timeout=15)
        try:
            self.proc.wait(patience)
        except subprocess.TimeoutExpired:
            self.cut()
            raise LabError("the machine didn't switch itself off")
        self.proc = None

    def reboot(self, patience=120):
        was = self.boot_id()
        self.ssh("systemctl reboot", root=True, check=False, timeout=15)
        return self.wait_ssh(patience, other_than=was)

    def boot_id(self):
        return self.ssh("cat /proc/sys/kernel/random/boot_id", check=False, timeout=10).stdout.strip()

    def ssh_command(self, command, root=False):
        return ["ssh", "-F", "/dev/null", "-i", str(self.key), "-p", str(self.port), "-o", "StrictHostKeyChecking=no",
                "-o", f"UserKnownHostsFile={self.lab}/run/known_hosts", "-o", "LogLevel=ERROR", "-o", "ConnectTimeout=4",
                "-o", "IdentitiesOnly=yes", "-o", "IdentityAgent=none", "-o", "ServerAliveInterval=15",
                f"{'root' if root else 'ada'}@127.0.0.1", command]

    def ssh(self, command, root=False, check=True, timeout=120, stdin=None):
        try:
            r = subprocess.run(self.ssh_command(command, root), capture_output=True, timeout=timeout,
                               input=stdin, stdin=None if stdin is not None else subprocess.DEVNULL)
        except subprocess.TimeoutExpired as e:
            if check:
                raise LabError(f"no answer in {timeout} s: {command[:200]}")
            return subprocess.CompletedProcess(e.cmd, 124, "", "timeout")
        r.stdout, r.stderr = r.stdout.decode(errors="replace"), r.stderr.decode(errors="replace")
        if check and r.returncode:
            raise LabError(f"exit {r.returncode}: {command[:200]}\n{(r.stdout + r.stderr)[-1500:]}")
        return r

    def in_session(self, command):
        return ("set -a; eval \"$(systemctl --user show-environment | grep -E '^(WAYLAND_DISPLAY|HYPRLAND_INSTANCE_SIGNATURE|KUWAI_ROOT|XDG_CURRENT_DESKTOP|PATH)=')\"; "
                "set +a; export LANG=C.UTF-8; " + command)

    def session(self, command, **kw):
        """A command inside the graphical session: the environment the session's own services have."""
        return self.ssh(self.in_session(command), **kw)

    def wait_ssh(self, patience=120, other_than=None):
        end = time.time() + patience
        while time.time() < end:
            if not self.running():
                raise LabError("the machine stopped")
            b = self.boot_id()
            if b and b != other_than:
                return b
            time.sleep(1)
        self.picture("no-ssh")
        raise LabError(f"no SSH after {patience} s")

    def wait(self, what, command, patience=60, root=False, session=False, every=1.0):
        """Wait until a command in the machine succeeds; returns the seconds it took."""
        start = time.time()
        run = self.session if session else self.ssh
        while time.time() - start < patience:
            if run(command, root=root, check=False, timeout=20).returncode == 0:
                return time.time() - start
            time.sleep(every)
        raise LabError(f"{what}: not after {patience} s")

    def stream(self, command, log, cut_at=None, timeout=1800, root=False, delay=0):
        """Run a command, keeping its output in evidence. With cut_at, the power goes when that text appears."""
        path = self.evidence / log
        end = time.time() + timeout
        with path.open("ab") as out:
            p = subprocess.Popen(self.ssh_command(command, root), stdin=subprocess.DEVNULL, stdout=subprocess.PIPE,
                                 stderr=subprocess.STDOUT)
            os.set_blocking(p.stdout.fileno(), False)
            seen = ""
            while True:
                chunk = p.stdout.read()
                if chunk:
                    out.write(chunk)
                    out.flush()
                    seen = (seen + chunk.decode(errors="replace"))[-200000:]
                    if cut_at and re.search(cut_at, seen):
                        time.sleep(delay)
                        self.cut()
                        p.kill()
                        p.wait()
                        out.write(b"\n===== the power was cut here =====\n")
                        return None, seen
                elif p.poll() is not None:
                    return p.returncode, seen
                else:
                    time.sleep(0.02)
                if time.time() > end:
                    p.kill()
                    raise LabError(f"still running after {timeout} s: {command[:120]}")

    def send(self, data, dest, root=False):
        self.ssh(f"mkdir -p {shlex.quote(os.path.dirname(dest))} && cat > {shlex.quote(dest)}", root=root, stdin=data, timeout=300)

    def press(self, *names, hold=60):
        self.qmp("send-key", keys=[{"type": "qcode", "data": n} for n in names], **{"hold-time": hold})
        time.sleep(0.12)

    def type(self, text):
        for c in text:
            name = KEYS.get(c, c.lower())
            self.press(*(["shift", name] if c.isupper() else [name]))

    def picture(self, name):
        """The screen as it is: QEMU's own copy, or, while a compositor draws with the GPU, one taken inside the machine."""
        path = self.evidence / f"{name}.png"
        path.unlink(missing_ok=True)
        try:
            self.qmp("screendump", filename=str(path), format="png")
        except (OSError, LabError):
            path.unlink(missing_ok=True)
        if path.exists() and path.stat().st_size:
            return path
        shot = subprocess.run(self.ssh_command(GRIM, True), capture_output=True, stdin=subprocess.DEVNULL, timeout=30)
        if shot.stdout.startswith(b"\x89PNG"):
            path.write_bytes(shot.stdout)
            return path
        return None
