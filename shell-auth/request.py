import ipaddress
import os
from pathlib import Path
import re
import stat

HELPER = "/usr/local/lib/kuwai/kuwai-update-root"
OPS = "/usr/local/lib/kuwai/ops/"
EXEC = "org.freedesktop.policykit.exec"
UPDATE = "org.kuwai.update."
SERVICES = "org.freedesktop.systemd1.manage-units"
ROLES = {
    "upgrade": {"upgrade", "deps", "install", "add", "remove", "clean-cache"},
    "cache": {"clean-cache"}, "pacnew": {"pacnew"}, "repo": {"repo"}, "undo": {"undo"},
}
PATTERNS = {
    "upgrade": r"[0-9]{1,4}:[a-f0-9]{64}", "undo": r"[0-9]{1,4}:[a-f0-9]{64}",
    "fetch": r"[1-9][0-9]{0,3}", "steady": r"[0-9]{4}/[0-9]{2}/[0-9]{2}",
    "repo": r"[a-z0-9][a-z0-9_-]{0,39}", "key": r"[A-F0-9]{40}",
    "server": r"https://[A-Za-z0-9.-]+(?::[0-9]{1,5})?(?:/(?:[A-Za-z0-9._~%+-]|\$repo|\$arch)*)*",
    "clean-cache": r"[0-5]",
}


def protected(path):
    p = Path(path)
    try:
        for part in (*reversed(p.parents), p):
            st = part.lstat()
            if st.st_uid or st.st_mode & 0o022 or stat.S_ISLNK(st.st_mode):
                return False
        return stat.S_ISREG(st.st_mode) and bool(st.st_mode & 0o111)
    except OSError:
        return False


def update(action, program, args):
    role = action.removeprefix(UPDATE)
    if action == EXEC and program == HELPER:
        allowed = set.union(*ROLES.values())
    elif action.startswith(UPDATE) and role in ROLES and program == OPS + role:
        allowed = ROLES[role]
    else:
        return {}
    if not protected(program) or not protected(HELPER):
        return {}
    terms = {}
    for arg in args:
        key, eq, value = arg.partition("=")
        if key in terms:
            return {}
        if key in PATTERNS:
            if not re.fullmatch(PATTERNS[key], value):
                return {}
        elif key in ("hold", "security", "install", "add", "remove", "deps", "aurdeps"):
            if not all(re.fullmatch(r"[a-z0-9@_+][a-z0-9@._+-]*", n) for n in value.split(",")):
                return {}
        elif key != "pacnew" or eq:
            return {}
        terms[key] = value
    ops = terms.keys() & set.union(*ROLES.values())
    if not ops or not ops <= allowed:
        return {}
    if ("repo" in terms) != ("key" in terms) or ("repo" in terms) != ("server" in terms):
        return {}
    if "security" in terms and not {"upgrade", "steady"} <= terms.keys():
        return {}
    if "aurdeps" in terms and not set(terms["aurdeps"].split(",")) <= set(terms.get("install", "").split(",")):
        return {}
    if ("undo" in ops and terms.keys() - {"undo", "fetch"}) or ("fetch" in terms and "undo" not in ops):
        return {}
    if len(ops) != 1:
        return {"operation": "multiple"}
    op = ops.pop()
    count = len(terms[op].split(",")) if op in ("install", "add", "remove", "deps") else 0
    return {"operation": op, "count": count}


def identity(p):
    fields = (p / "stat").read_bytes().rsplit(b") ", 1)[1].split()
    if fields[0] in (b"Z", b"X"):
        raise ValueError
    return int(fields[1]), int(fields[19])


def executable(p):
    try:
        return os.readlink(p / "exe")
    except OSError:
        return ""


def known(p, path):
    try:
        return protected(path) and os.path.samefile(p / "exe", path)
    except OSError:
        return False


def arguments(p):
    raw = (p / "cmdline").read_bytes()
    if not raw.endswith(b"\0"):
        return []
    return [os.fsdecode(a) for a in raw[:-1].split(b"\0")]


def firewall(program, args):
    if program not in ("/usr/bin/ufw", "/usr/bin/firewall-cmd") or not protected(program):
        return ""
    if program == "/usr/bin/ufw":
        remove = args[:1] == ["delete"]
        rest = args[int(remove):]
        if len(rest) != 12 or not re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9_.-]{0,14}", rest[3]):
            return ""
        subnet = rest[5]
        if rest != ["allow", "in", "on", rest[3], "from", subnet, "to", "any", "port", "53317", "comment", "kuwai"]:
            return ""
    else:
        if len(args) not in (2, 3) or not re.fullmatch(r"--zone=[a-zA-Z0-9][a-zA-Z0-9_-]{0,16}", args[0]):
            return ""
        remove = args[1].startswith("--remove-")
        verb = "remove" if remove else "add"
        subnet = ""
        for rule in args[1:]:
            m = re.fullmatch(f'--{verb}-rich-rule=rule priority="27511" family="ipv4" source address="([0-9./]+)" port port="53317" protocol="(?:tcp|udp)" accept', rule)
            if not m or (subnet and m[1] != subnet):
                return ""
            subnet = m[1]
    try:
        net = ipaddress.IPv4Network(subnet)
    except ValueError:
        return ""
    if not 16 <= net.prefixlen <= 30 or not any(net.subnet_of(ipaddress.IPv4Network(space)) for space in ("10.0.0.0/8", "172.16.0.0/12", "192.168.0.0/16")):
        return ""
    return "remove" if remove else "allow"


def pkexec(p, action, subject):
    if action != EXEC and not action.startswith(UPDATE):
        return {}
    uid = next(line.split()[1:3] for line in (p / "status").read_bytes().splitlines() if line.startswith(b"Uid:"))
    if int(uid[0]) == 0 or int(uid[1]) != 0 or identity(p)[0] != subject:
        return {}
    exe = executable(p)
    if exe and exe != "/usr/bin/pkexec":
        return {}
    argv = arguments(p)
    result = {"argv": argv}
    i, user = 1, "root"
    while i < len(argv):
        if argv[i] in ("--user", "-u") and i + 1 < len(argv):
            user = argv[i + 1]
            i += 2
        elif argv[i] in ("--disable-internal-agent", "--keep-cwd"):
            i += 1
        else:
            break
    if i >= len(argv) or argv[i].startswith("-"):
        return result
    program = argv[i]
    result.update(program=program, user=user)
    if user == "root":
        result.update(update(action, program, argv[i + 1:]))
        if action == EXEC:
            result["firewall"] = firewall(program, argv[i + 1:])
    return result


def inspect_request(action, details, proc=Path("/proc")):
    facts = {k: details.lookup(k) or "" for k in ("program", "command_line", "user", "unit", "verb")}
    try:
        pid = int(details.lookup("polkit.subject-pid") or 0)
        if not 0 < pid <= 2**31 - 1:
            return facts
        p = proc / str(pid)
        try:
            parent, start = identity(p)
        except FileNotFoundError:
            facts["gone"] = True
            return facts
        exe = executable(p)
        snapshot = {"pid": pid, "exe": exe, "start": start}
        if exe in ("/usr/bin/kitty", "/usr/bin/konsole", "/usr/bin/alacritty", "/usr/bin/dolphin", "/usr/bin/nautilus", "/usr/bin/systemctl") and known(p, exe):
            snapshot["app"] = exe
        if parent > 1:
            try:
                pp = proc / str(parent)
                before = identity(pp)
                source = executable(pp)
                if before[1] <= start and identity(pp) == before:
                    snapshot["parent"] = source
                    if source in ("/usr/bin/kitty", "/usr/bin/konsole", "/usr/bin/alacritty") and known(pp, source):
                        snapshot["terminal"] = source
            except (OSError, ValueError, IndexError):
                pass
        caller = int(details.lookup("polkit.caller-pid") or 0)
        if caller > 0 and caller != pid and (action == EXEC or action.startswith(UPDATE)):
            cp = proc / str(caller)
            stamp = identity(cp)
            cmd = pkexec(cp, action, pid)
            if stamp != identity(cp) or stamp[1] < start:
                return facts
            if cmd:
                snapshot.update(cmd, caller=caller)
        if snapshot.get("app") == "/usr/bin/systemctl" and action == SERVICES:
            args = arguments(p)
            snapshot["argv"] = args
            if len(args) == 3 and not facts["unit"] and not facts["verb"]:
                snapshot.update(unit=args[2], verb=args[1])
        if (parent, start) == identity(p) and exe == executable(p):
            facts.update(snapshot)
        else:
            facts["gone"] = True
    except (OSError, ValueError, IndexError, StopIteration):
        pass
    return facts
