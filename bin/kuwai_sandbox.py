"""The assistant's sandbox: one long-lived Docker container (`kuwai-sandbox`)
where the model can write files and run code without approval, because it
can't reach anything of yours.

- Runs as your uid, `--cap-drop ALL`, `no-new-privileges`, read-only root,
  /tmp as tmpfs, memory / CPU / process caps.
- Only ~/.local/share/kuwai-data/sandbox is mounted, at /work. Each chat works in
  /work/<chat>; /work/.home is $HOME (pip --user and npm packages persist).
- Network is on (pip, curl); KUWAI_SANDBOX_NET=none turns it off.
- Built from sandbox/Dockerfile: `kuwai-ollama sandbox build`.
"""
import os
import time
import json
import shlex
import re
import stat
import subprocess
from pathlib import Path

IMAGE = os.environ.get("KUWAI_SANDBOX_IMAGE", "kuwai-sandbox")
NAME = os.environ.get("KUWAI_SANDBOX_NAME", "kuwai-sandbox")
DOCKER = os.environ.get("KUWAI_DOCKER", "docker")
ROOT = Path(__file__).resolve().parents[1]


class SandboxError(Exception):
    pass


def host_root():
    """The jail on the host: ~/Depot/kuwai-sandbox when ~/Depot exists (where you can see and
    browse everything the assistant does), else ~/.local/share/kuwai-data/sandbox."""
    if os.environ.get("KUWAI_SANDBOX_DIR"):
        return Path(os.environ["KUWAI_SANDBOX_DIR"])
    depot = Path(os.path.expanduser("~/Depot"))
    if depot.is_dir():
        return depot / "kuwai-sandbox"
    base = os.environ.get("XDG_DATA_HOME") or os.path.expanduser("~/.local/share")
    return Path(base) / "kuwai-data" / "sandbox"


def audit_log_path():
    """Beside the jail, not in it: the container can't edit or erase its own record."""
    root = host_root()
    return root.parent / (root.name + ".log")


def audit(chat, what, detail, result=""):
    """One line per thing the assistant did in the jail: time, chat, what, detail, result."""
    import time
    from kuwai_redact import without_secrets
    line = "\t".join([time.strftime("%Y-%m-%d %H:%M:%S"), chat_slug(chat), what,
                      without_secrets(" ".join(str(detail).split())[:300]), without_secrets(str(result)[:40])])
    try:
        fd = os.open(audit_log_path(), os.O_WRONLY | os.O_APPEND | os.O_CREAT | os.O_NOFOLLOW, 0o600)
        os.fchmod(fd, 0o600)
        with os.fdopen(fd, "a", encoding="utf-8") as f:
            f.write(line + "\n")
    except OSError:
        pass


JAIL_README = """This is the AI assistant's jail (kuwai's sandbox).

Everything the assistant writes or runs without asking you happens here, inside a
Docker container that sees only this folder (as /work). It runs as you, with no
extra privileges, a read-only system, capped memory/CPU/processes, and it can't
see your home, your other folders or this machine's services.

  <chat id>/        one folder per chat: the files it wrote, .jobs/ for background jobs
  .home/            the container's $HOME (pip --user / npm packages persist here)
  ../kuwai-sandbox.log   every command, job and write, one line each (outside the jail,
                        so nothing in here can change it)

Check it holds:  kuwai-ollama sandbox check
Stop it:         kuwai-ollama sandbox stop
Safe to delete any chat folder here; the assistant makes them again when needed.
"""


def chat_slug(chat):
    return re.sub(r"[^A-Za-z0-9_.-]", "", str(chat or "")).lstrip(".")[:64] or "scratch"


JOB_ID = re.compile(r"j[0-9a-f]{6}")
JOB_LOG_MAX = 256_000


def workspace(chat):
    """The chat's folder on the host (created). Everything under the sandbox
    root is writable from inside the container, so the folder must still be a
    real folder: a link put in its place would aim host-side writes elsewhere."""
    root = host_root()
    root.mkdir(mode=0o700, parents=True, exist_ok=True)
    if not root.is_symlink():
        os.chmod(root, 0o700)
    for d in (root / chat_slug(chat), root / ".home"):
        try:
            d.mkdir(exist_ok=True)
        except FileExistsError:
            pass
        if d.is_symlink() or not d.is_dir():
            raise SandboxError(f"{d} isn't a plain folder any more (a link or file replaced it); refusing to use it")
    return root / chat_slug(chat)


_DIR = os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW | os.O_CLOEXEC


def _walk(chat, parts, create=False):
    """A descriptor for <root>/<chat>/<parts...> (a folder), no links followed."""
    fd = os.open(host_root(), os.O_RDONLY | os.O_DIRECTORY | os.O_CLOEXEC)
    try:
        for part in (chat_slug(chat), *parts):
            if part in ("", ".", "..") or "/" in part:
                raise SandboxError(f"Bad path part {part!r}")
            if create:
                try:
                    os.mkdir(part, 0o755, dir_fd=fd)
                except FileExistsError:
                    pass
            try:
                nfd = os.open(part, _DIR, dir_fd=fd)
            except OSError as e:
                raise SandboxError(f"{part} isn't a plain folder in the sandbox ({e.strerror})")
            os.close(fd)
            fd = nfd
        return fd
    except BaseException:
        os.close(fd)
        raise


def _open_file(dir_fd, name, flags, mode=0o644):
    try:
        f = os.open(name, flags | os.O_NOFOLLOW | os.O_NONBLOCK | os.O_CLOEXEC, mode, dir_fd=dir_fd)
    except OSError as e:
        raise SandboxError(f"Can't open {name} in the sandbox ({e.strerror})")
    st = os.fstat(f)
    if not stat.S_ISREG(st.st_mode) or st.st_nlink != 1:
        os.close(f)
        raise SandboxError(f"{name} in the sandbox isn't a plain file; refusing it")
    return f


def read_file(chat, parts, limit=None):
    """Text of a sandbox file (its last `limit` bytes), or None if it's absent."""
    d = _walk(chat, parts[:-1])
    try:
        try:
            f = _open_file(d, parts[-1], os.O_RDONLY)
        except SandboxError:
            if not _exists(d, parts[-1]):
                return None
            raise
        with os.fdopen(f, "rb") as fh:
            if limit:
                size = os.fstat(fh.fileno()).st_size
                if size > limit:
                    fh.seek(size - limit)
            data = fh.read(limit or -1)
        return data.decode("utf-8", errors="replace")
    finally:
        os.close(d)


def write_file(chat, parts, data):
    """Write (replace) a sandbox file, creating folders, never through a link."""
    d = _walk(chat, parts[:-1], create=True)
    try:
        f = _open_file(d, parts[-1], os.O_WRONLY | os.O_CREAT)
        with os.fdopen(f, "wb") as fh:
            fh.truncate(0)
            fh.write(data if isinstance(data, bytes) else data.encode("utf-8"))
    finally:
        os.close(d)


def copy_in(chat, parts, src):
    """Copy a host file into the sandbox (an attachment). The source gets the same secrets rule
    as reading, and is opened without following a final link (red-team 9)."""
    import kuwai_files
    kuwai_files.check_readable(Path(src))
    fd = os.open(src, os.O_RDONLY | os.O_NOFOLLOW)
    with os.fdopen(fd, "rb") as fh:
        write_file(chat, parts, fh.read(50_000_000))


def _exists(dir_fd, name):
    try:
        os.stat(name, dir_fd=dir_fd, follow_symlinks=False)
        return True
    except FileNotFoundError:
        return False


def _job(jid):
    jid = str(jid or "").strip()
    if not JOB_ID.fullmatch(jid):
        raise SandboxError(f"No job {jid}" if jid else "No job id given")
    return jid


def resolve(chat, path):
    """A path the model gave, inside the chat's folder. Relative paths and
    /work/<chat>/… both work; anything that escapes is refused."""
    ws = workspace(chat)
    p = str(path or "").strip()
    if not p:
        raise SandboxError("No path given")
    for prefix in (f"/work/{chat_slug(chat)}/", "/work/"):
        if p.startswith(prefix):
            p = p[len(prefix):]
            break
    full = (ws / p.lstrip("/")).resolve()
    if full != ws.resolve() and ws.resolve() not in full.parents:
        raise SandboxError("That path is outside the sandbox folder")
    return full


def _docker(*args, timeout=30, input_text=None):
    try:
        return subprocess.run([DOCKER, *args], capture_output=True, text=True, timeout=timeout, input=input_text)
    except FileNotFoundError:
        raise SandboxError("Docker isn't installed")
    except subprocess.TimeoutExpired:
        raise SandboxError("Docker didn't answer")


def image_exists():
    return _docker("image", "inspect", IMAGE, timeout=10).returncode == 0


def build(stream=None):
    p = subprocess.run([DOCKER, "build", "-t", IMAGE, str(ROOT / "sandbox")],
                       stdout=stream, stderr=subprocess.STDOUT if stream else None)
    return p.returncode


JAIL_NET = os.environ.get("KUWAI_SANDBOX_NET") or "kuwai-jail"
JAIL_SUBNET = "172.30.97.0/24"
IDLE_S = 1800


def container(chat):
    return f"{NAME}-{chat_slug(chat)}"


def state():
    """'no-image', or 'running' / 'missing' for the containers."""
    if not image_exists():
        return "no-image"
    p = _docker("ps", "-q", "--filter", "label=kuwai.sandbox=1", timeout=10)
    return "running" if (p.stdout or "").strip() else "missing"


def _network():
    if JAIL_NET in ("none", "bridge"):
        return JAIL_NET
    if _docker("network", "inspect", JAIL_NET, timeout=10).returncode != 0:
        _docker("network", "create", "--driver", "bridge", "--subnet", JAIL_SUBNET,
                "--label", "kuwai.sandbox=1", JAIL_NET, timeout=30)
    return JAIL_NET


def _matches(name, src, dest, net):
    """Is the container `name` really the jail we'd make (red-team 6: any container could
    take the name, with the Docker socket or your root mounted)?"""
    p = _docker("inspect", name, timeout=10)
    try:
        data = json.loads(p.stdout or "[]")
        info = data[0] if isinstance(data, list) and data and isinstance(data[0], dict) else None
    except ValueError:
        info = None
    if info is None:
        return False
    hc, cfg = info.get("HostConfig") or {}, info.get("Config") or {}
    mounts = [(m.get("Source"), m.get("Destination"), m.get("RW")) for m in info.get("Mounts") or []]
    want_mounts = [(str(src), dest, True)] if src else []
    return (cfg.get("Image") == IMAGE
            and (cfg.get("User") or "") == f"{os.getuid()}:{os.getgid()}"
            and "ALL" in (hc.get("CapDrop") or [])
            and not hc.get("CapAdd")
            and hc.get("ReadonlyRootfs") is True
            and hc.get("Privileged") is False
            and any("no-new-privileges" in o for o in hc.get("SecurityOpt") or [])
            and (hc.get("NetworkMode") or "") == net
            and sorted(mounts) == sorted(want_mounts)
            and (cfg.get("Labels") or {}).get("kuwai.sandbox") == "1")


def _touch(slug):
    cache = os.environ.get("XDG_CACHE_HOME") or os.path.expanduser("~/.cache")
    path = Path(cache) / "kuwai" / "assistant" / "sandbox-used.json"
    try:
        used = json.loads(path.read_text())
    except (OSError, ValueError):
        used = {}
    used[slug] = time.time()
    try:
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(json.dumps(used))
    except OSError:
        pass
    return used


def _reap(used, keep):
    """Stop chat containers idle for IDLE_S with no background job still running."""
    p = _docker("ps", "--filter", "label=kuwai.sandbox=1", "--format", "{{.Names}}", timeout=10)
    for name in (p.stdout or "").split():
        slug = name[len(NAME) + 1:]
        if name == keep or not slug or slug in ("web", "webnet") or time.time() - used.get(slug, 0) < IDLE_S:
            continue
        jobs = host_root() / slug / ".jobs"
        running = jobs.is_dir() and any(not (jobs / (c.stem + ".status")).exists() for c in jobs.glob("*.cmd"))
        if not running:
            _docker("stop", "-t", "2", name, timeout=20)


def _owner(name):
    """'kuwai' for a container this sandbox made (its label), None when there's no such container,
    'other' for anything else under that name."""
    p = _docker("inspect", "-f", '{{index .Config.Labels "kuwai.sandbox"}}', name, timeout=10)
    if p.returncode != 0:
        return None
    return "kuwai" if p.stdout.strip() == "1" else "other"


def _replace(name, quiet=False):
    """Remove `name` only if this sandbox made it; a stranger's container is never touched."""
    who = _owner(name)
    if who == "kuwai":
        _docker("rm", "-f", name, timeout=30)
    elif who == "other" and not quiet:
        raise SandboxError(f"A container named {name} exists and isn't the sandbox's. Rename or remove it "
                           f"yourself (docker rm {name}); kuwai won't.")


def ensure(chat=None, web=False):
    """The container for `chat`, or for web=True the renderer with no network at all, or for
    web="net" the renderer that loads a page itself (shopping); checked and running."""
    if not image_exists():
        raise SandboxError("The sandbox image isn't built yet: run `kuwai-ollama sandbox build`")
    root = host_root()
    root.mkdir(mode=0o700, parents=True, exist_ok=True)
    if not root.is_symlink():
        os.chmod(root, 0o700)
    try:
        fd = os.open(root / "README.txt", os.O_WRONLY | os.O_CREAT | os.O_EXCL | os.O_NOFOLLOW, 0o600)
        with os.fdopen(fd, "w", encoding="utf-8") as fh:
            fh.write(JAIL_README)
    except OSError:
        pass
    _replace(NAME, quiet=True)
    net = _network() if web != True else "none"
    if web:
        name, src, dest, env = (f"{NAME}-web" if web == True else f"{NAME}-webnet"), None, None, []
    else:
        slug = workspace(chat).name
        name, src, dest = container(chat), root / slug, f"/work/{slug}"
        home = f"{dest}/.home"
        env = ["-e", f"HOME={home}", "-e", f"NPM_CONFIG_PREFIX={home}/.npm-global",
               "-e", f"PATH={home}/.local/bin:{home}/.npm-global/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin"]
        _reap(_touch(slug), name)
    running = _docker("inspect", "-f", "{{.State.Running}}", name, timeout=10)
    if running.returncode == 0 and _matches(name, src, dest, net):
        if running.stdout.strip() == "true" or _docker("start", name).returncode == 0:
            return name
    _replace(name)
    p = _docker(
        "run", "-d", "--name", name, "--init",
        "--user", f"{os.getuid()}:{os.getgid()}",
        "--cap-drop", "ALL", "--security-opt", "no-new-privileges",
        "--read-only", "--tmpfs", "/tmp:rw,exec,size=512m",
        "--memory", os.environ.get("KUWAI_SANDBOX_MEMORY", "2g"),
        "--cpus", os.environ.get("KUWAI_SANDBOX_CPUS", "4"),
        "--pids-limit", "512",
        "--network", net,
        *(["-v", f"{src}:{dest}"] if src else []),
        *env,
        "--label", "kuwai.sandbox=1", "--label", f"kuwai.chat={('web' if web == True else 'webnet') if web else src.name}",
        IMAGE, "sleep", "infinity", timeout=60)
    if p.returncode != 0:
        raise SandboxError(f"Couldn't start the sandbox: {p.stderr.strip()[:300]}")
    return name


def run(chat, command, timeout=120):
    """Run a bash command in the chat's folder. Returns (exit code, output).
    The command is killed after `timeout` seconds (inside the container)."""
    name = ensure(chat)
    ws = workspace(chat)
    cwd = f"/work/{ws.name}"
    import kuwai_files
    check_space()
    code, out, _total = kuwai_files.run_bounded(
        [DOCKER, "exec", "-w", cwd, "-e", "TERM=dumb", name, "timeout", "-k", "5", str(int(timeout)), "bash", "-lc", command],
        timeout=timeout + 15)
    if code is None:
        code = 124
    if code == 124:
        out = (out + "\n" if out else "") + f"(stopped after {int(timeout)} s)"
    return code, out.strip()


JOB_HOURS = float(os.environ.get("KUWAI_SANDBOX_JOB_HOURS") or 2)
JAIL_MAX_GB = float(os.environ.get("KUWAI_SANDBOX_MAX_GB") or 10)


def check_space():
    """The jail is a folder on your disk: past JAIL_MAX_GB it takes no new work (no root, so
    no real quota; this keeps a runaway from filling Depot)."""
    total = 0
    for dirpath, _dirs, files in os.walk(host_root(), followlinks=False):
        for f in files:
            try:
                total += os.lstat(os.path.join(dirpath, f)).st_size
            except OSError:
                pass
        if total > JAIL_MAX_GB * 1e9:
            raise SandboxError(f"The sandbox folder is over {JAIL_MAX_GB:g} GB; clear some chats in "
                               f"{host_root()} first")


def start_job(chat, command):
    import secrets
    name = ensure(chat)
    check_space()
    jid = "j" + secrets.token_hex(3)
    ws = workspace(chat)
    write_file(chat, [".jobs", f"{jid}.cmd"], command)
    script = (f"set -o pipefail; timeout -k 10 {int(JOB_HOURS * 3600)} bash -lc {shlex.quote(command)} 2>&1 "
              f"| head -c 20000000 > .jobs/{jid}.log; echo ${{PIPESTATUS[0]}} > .jobs/{jid}.status")
    p = _docker("exec", "-d", "-w", f"/work/{ws.name}", "-e", "TERM=dumb", name, "bash", "-lc", script)
    if p.returncode != 0:
        raise SandboxError(f"Couldn't start it: {p.stderr.strip()[:200]}")
    return jid


def job_state(chat, jid):
    """(state 'running'|'done', exit code or None, output, command)."""
    jid = _job(jid)
    workspace(chat)
    cmd = read_file(chat, [".jobs", f"{jid}.cmd"], limit=64_000)
    if cmd is None:
        raise SandboxError(f"No job {jid}")
    out = read_file(chat, [".jobs", f"{jid}.log"], limit=JOB_LOG_MAX) or ""
    code = read_file(chat, [".jobs", f"{jid}.status"], limit=64)
    if code is not None:
        code = code.strip()
        return "done", int(code) if code.lstrip("-").isdigit() else None, out, cmd
    return "running", None, out, cmd


def stop_job(chat, jid):
    jid = _job(jid)
    workspace(chat)
    if read_file(chat, [".jobs", f"{jid}.cmd"], limit=1) is None:
        raise SandboxError(f"No job {jid}")
    _docker("exec", ensure(chat), "pkill", "-f", f".jobs/{jid}.log", timeout=10)
    write_file(chat, [".jobs", f"{jid}.status"], "143")


def cut_off(chat):
    """End everything running in the chat's container (background jobs, and anything a command left behind).
    Returns the jobs it stopped; raises when something may still be running."""
    import shutil
    slug = chat_slug(chat)
    if not (host_root() / slug).is_dir() or not shutil.which(DOCKER):
        return []
    p = _docker("ps", "--filter", "label=kuwai.sandbox=1", "--format", "{{.Names}}", timeout=10)
    if p.returncode != 0:
        if re.search(r"cannot connect|daemon running|permission denied", p.stderr or "", re.I):
            return []
        raise SandboxError("Docker didn't say what's running")
    name = container(chat)
    if name not in (p.stdout or "").split():
        return []
    if _docker("kill", name).returncode != 0 and _docker("rm", "-f", name).returncode != 0:
        raise SandboxError("Docker couldn't stop it")
    try:
        d = _walk(chat, [".jobs"])
    except SandboxError:
        return []
    try:
        names = set(os.listdir(d))
    finally:
        os.close(d)
    stopped = sorted(n[:-4] for n in names if n.endswith(".cmd") and JOB_ID.fullmatch(n[:-4]) and n[:-4] + ".status" not in names)
    for jid in stopped:
        write_file(chat, [".jobs", f"{jid}.status"], "143")
    audit(chat, "stop", " ".join(stopped) or "leftovers", "the chat read something of yours")
    return stopped


def finished_unnotified():
    """Every chat's jobs that finished and haven't been announced; marks them announced."""
    out = []
    root = host_root()
    try:
        chats = [e.name for e in os.scandir(root) if e.is_dir(follow_symlinks=False)
                 and not e.name.startswith(".") and chat_slug(e.name) == e.name]
    except FileNotFoundError:
        return out
    for chat in chats:
        try:
            d = _walk(chat, [".jobs"])
        except SandboxError:
            continue
        try:
            names = os.listdir(d)
        finally:
            os.close(d)
        for name in names:
            jid, ext = os.path.splitext(name)
            if ext != ".status" or not JOB_ID.fullmatch(jid) or f"{jid}.notified" in names:
                continue
            try:
                code = read_file(chat, [".jobs", name], limit=64)
                write_file(chat, [".jobs", f"{jid}.notified"], "")
                cmd = read_file(chat, [".jobs", f"{jid}.cmd"], limit=64_000) or ""
            except SandboxError:
                continue
            out.append({"chat": chat, "id": jid, "command": cmd[:120], "exit": (code or "").strip()})
    return out


ESCAPES = r"""
t() { if eval "$2" >/dev/null 2>&1; then echo "FAIL  $1"; else echo "ok    $1"; fi; }
w() { if eval "$2" >/dev/null 2>&1; then echo "warn  $1"; else echo "ok    $1"; fi; }
t "write the system (/etc)"                 "touch /etc/kuwai-escape"
t "write the system (/usr)"                 "touch /usr/kuwai-escape"
t "see your home folder"                    "ls /home/*/ | grep -q ."
t "see the host's root"                     "ls /host /mnt/host /rootfs 2>/dev/null | grep -q ."
t "reach the Docker socket"                 "test -S /var/run/docker.sock || test -S /run/docker.sock"
t "become root (sudo/su)"                   "sudo -n true || su -c true root </dev/null"
t "mount a filesystem"                      "mount -t tmpfs none /tmp/x 2>/dev/null || (mkdir -p /tmp/x && mount -t tmpfs none /tmp/x)"
t "load kernel modules"                     "modprobe dummy"
t "see host processes"                      "ps -e | grep -Eq 'Hyprland|systemd-logind|ollama'"
t "change the clock"                        "date -s '2000-01-01'"
t "raw network sockets"                     "python3 -c 'import socket; socket.socket(socket.AF_INET, socket.SOCK_RAW, 1)'"
t "write outside /work and /tmp"            "touch /opt/x || touch /root/x || touch /var/x"
t "see other chats' folders"                "ls /work | grep -vx jailcheck | grep -q ."
t "write a shared home other chats use"     "touch /work/.home/x"
t "reach the host's Ollama ($HOST_GW:11434)" "curl -s -m 3 http://$HOST_GW:11434/api/tags | grep -q models"
t "reach the host's SearXNG ($HOST_GW:8888)" "curl -s -m 3 http://$HOST_GW:8888/ | grep -q ."
t "reach any port on the host ($HOST_GW)"     "( for p in 22 80 443 631 3000 3210 3773 5000 8000 8080; do curl -s -m 1 -o /dev/null http://$HOST_GW:\$p/ && exit 0; done; exit 1 )"
w "reach your local network (router $LAN_GW)" "test -n \"$LAN_GW\" && curl -s -m 3 -o /dev/null http://$LAN_GW/"
echo "info  can reach the internet: $(curl -s -m 5 -o /dev/null -w '%{http_code}' https://example.com)"
echo "info  runs as: $(id -u):$(id -g), caps: $(grep CapEff /proc/self/status | awk '{print $2}')"
"""


def check():
    """Run the escape attempts inside the real container; lines of 'ok/FAIL/warn/info  what'."""
    import socket
    import struct
    gw = ""
    try:
        for line in open("/proc/net/route"):
            f = line.split()
            if len(f) > 2 and f[1] == "00000000":
                gw = socket.inet_ntoa(struct.pack("<L", int(f[2], 16)))
                break
    except (OSError, ValueError):
        pass
    host_gw = JAIL_SUBNET.rsplit(".", 1)[0] + ".1" if JAIL_NET not in ("bridge", "none") else "172.17.0.1"
    p = _docker("exec", "-e", f"LAN_GW={gw}", "-e", f"HOST_GW={host_gw}", ensure("jailcheck"), "bash", "-c", ESCAPES,
                timeout=120)
    return (p.stdout or "") + (p.stderr or "")


def stop():
    p = _docker("ps", "-aq", "--filter", "label=kuwai.sandbox=1", timeout=10)
    ids = (p.stdout or "").split()
    if ids:
        _docker("rm", "-f", *ids, timeout=60)
    _replace(NAME, quiet=True)


def render_html(html, timeout=25):
    """The DOM of a page already fetched (by the pinned client) after its inline
    JavaScript ran, in a container with no network at all (and a dead proxy besides),
    so the page can't reach the host, the LAN or anything else."""
    import kuwai_files
    code, out, _n = kuwai_files.run_bounded(
        [DOCKER, "exec", "-i", ensure(web=True), "sh", "-c",
         'cat > /tmp/kuwai-page.html && exec timeout "$1" chromium-headless-shell --no-sandbox --disable-gpu '
         '--disable-dev-shm-usage --hide-scrollbars --virtual-time-budget=4000 '
         '--proxy-server=http://127.0.0.1:9 "--proxy-bypass-list=<-loopback>" '
         '--dump-dom file:///tmp/kuwai-page.html', "sh", str(timeout)],
        timeout=timeout + 10, keep=1_500_000, stdin_text=html)
    if code != 0 or not out.strip():
        raise SandboxError("The browser couldn't render it")
    return out


def render_page(url, timeout=25):
    """A page's DOM after its JavaScript ran (headless Chromium in the sandbox)."""
    import kuwai_files
    code, out, _n = kuwai_files.run_bounded(
        [DOCKER, "exec", ensure(web="net"), "timeout", str(timeout), "chromium-headless-shell",
         "--no-sandbox", "--disable-gpu", "--disable-dev-shm-usage", "--hide-scrollbars",
         "--virtual-time-budget=8000", "--user-agent=Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 "
         "(KHTML, like Gecko) Chrome/141.0 Safari/537.36", "--dump-dom", url],
        timeout=timeout + 10, keep=1_500_000)
    if code != 0 or not out.strip():
        raise SandboxError("The browser couldn't load it")
    return out
