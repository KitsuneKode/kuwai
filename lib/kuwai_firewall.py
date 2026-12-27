import asyncio
from contextlib import suppress
from dataclasses import dataclass
import ipaddress
import json
import os
from pathlib import Path
import re
import stat
import subprocess

from kuwai_phone import PRIVATE, Stop, links, network, pairing, wifi

ETC = Path("/etc")
UFW = "/usr/bin/ufw"
FIREWALL = "/usr/bin/firewall-cmd"
PKEXEC = "/usr/bin/pkexec"
PROTOCOLS = ("tcp", "udp")
INTERFACE = r"[A-Za-z0-9][A-Za-z0-9_.-]{0,14}"
ZONE = r"[a-zA-Z0-9][a-zA-Z0-9_-]{0,16}"
COMMENT = "kuwai".encode().hex()
ERRORS = (OSError, ValueError, subprocess.SubprocessError, Stop)


@dataclass(frozen=True)
class Policy:
    program: str
    blocked: bool
    append: bool
    owned: tuple = ()
    zone: str = ""


def require(condition):
    if not condition:
        raise ValueError


def read(path):
    with os.fdopen(os.open(path, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK)) as file:
        require(stat.S_ISREG(os.fstat(file.fileno()).st_mode))
        text = file.read(1024 * 1024)
    require(len(text) < 1024 * 1024 and "\0" not in text)
    return text


def setting(path, key):
    values = []
    for row in read(path).splitlines():
        line = row.strip()
        if not line or line.startswith("#"):
            continue
        if key in line:
            match = re.fullmatch(key + r"""=(["']?)([A-Za-z]+)\1""", line)
            require(match)
            values.append(match[2])
    require(len(values) == 1)
    return values[0]


def ports(value, separator=":"):
    if value == "any":
        return True
    found = False
    for part in value.split(","):
        pair = part.split(separator)
        require(len(pair) <= 2 and all(re.fullmatch("[0-9]{1,5}", n) for n in pair))
        low, high = int(pair[0]), int(pair[-1])
        require(1 <= low <= high <= 65535)
        found |= low <= 53317 <= high
    return found


def tuples(path, version):
    lines = read(path).splitlines()
    start, end = "### RULES ###", "### END RULES ###"
    require(lines.count(start) == lines.count(end) == 1)
    require(lines.index("*filter") < lines.index(start) < lines.index(end) < lines.index("COMMIT"))
    inside = seen = False
    for line in lines:
        if line in (start, end):
            inside = line == start
            continue
        if not line.startswith("### tuple ### "):
            require("tuple" not in line and (not inside or not line.strip() or (seen and line.startswith("-A "))))
            continue
        require(inside)
        seen = True
        words = line.removeprefix("### tuple ### ").split()
        comment = ""
        if words and words[-1].startswith("comment="):
            comment = words.pop()[8:]
            require(re.fullmatch("(?:[0-9A-Fa-f]{2})+", comment))
        require(len(words) in (7, 9))
        action, proto, dest, address, sport, source = words[:6]
        require(action in ("allow", "deny", "reject", "limit") and proto in (*PROTOCOLS, "any"))
        require(all(re.fullmatch(r"[A-Za-z0-9_.+()-]+(?:%20[A-Za-z0-9_.+()-]+)*", app) for app in words[6:-1]))
        direction, _, device = words[-1].partition("_")
        require(direction in ("in", "out") and ("_" not in words[-1] or re.fullmatch(INTERFACE, device)))
        dst, src = ipaddress.ip_network(address), ipaddress.ip_network(source)
        require(dst.version == src.version == version)
        ports(sport)
        if ports(dest) and direction == "in":
            yield action, proto, dst, sport, src, device, words, comment


def ufw(device, local):
    policy = setting(ETC / "default/ufw", "DEFAULT_INPUT_POLICY")
    require(policy in ("DROP", "REJECT", "ACCEPT"))
    list(tuples(ETC / "ufw/user6.rules", 6))
    results = {}
    own = ["allow", "any", "53317", "0.0.0.0/0", "any", str(local.network), "in_" + device]
    owned = False
    for action, proto, dst, sport, src, interface, words, comment in tuples(ETC / "ufw/user.rules", 4):
        if (interface and device != interface) or local.ip not in dst or not src.overlaps(local.network):
            continue
        if words == own and comment == COMMENT:
            require(not owned)
            owned = True
        for kind in PROTOCOLS:
            if proto in ("any", kind) and kind not in results:
                require(local.network.subnet_of(src) and sport == "any")
                results[kind] = action
    missing = len(results) < 2 and policy != "ACCEPT"
    denied = any(v in ("deny", "reject") for v in results.values())
    return Policy(UFW, missing or denied, missing and not denied and not owned, PROTOCOLS if owned else ())


def query(*args):
    return subprocess.run(args, check=True, text=True, capture_output=True, stdin=subprocess.DEVNULL,
                          timeout=3, env={"PATH": "/usr/bin", "LC_ALL": "C"}).stdout.strip()


def rich(subnet, proto):
    return (f'rule priority="27511" family="ipv4" source address="{subnet}" '
            f'port port="53317" protocol="{proto}" accept')


def receipt(zone, subnet):
    return pairing().parent / f"kuwai-firewalld-{zone}-{subnet.network_address}-{subnet.prefixlen}.json"


def stamp(zone, subnet):
    return ["kuwai", read(Path("/proc/sys/kernel/random/boot_id")), zone, str(subnet)]


def fields(text):
    result = {}
    for line in text.splitlines()[1:]:
        key, colon, value = line.strip().partition(":")
        require(colon and key not in result)
        result[key] = value.strip()
    return result


def firewalld(device, local):
    require(query(FIREWALL, "--state") == "running")
    zone = query(FIREWALL, "--get-zone-of-interface=" + device)
    require(re.fullmatch(ZONE, zone))
    option = "--zone=" + zone
    subnet = local.network
    rules = query(FIREWALL, option, "--list-rich-rules").splitlines()
    ours = tuple(kind for kind in PROTOCOLS if rich(subnet, kind) in rules)
    owned = ()
    if ours:
        with suppress(OSError, ValueError):
            if read(receipt(zone, subnet)) == json.dumps(stamp(zone, subnet)):
                owned = ours
    unknown = Policy(FIREWALL, False, False, owned, zone)
    if len(ours) != len(rules) or len(ours) == 2:
        return unknown
    for entry in query(FIREWALL, "--list-all-policies").splitlines():
        if entry.strip() and entry[0].isalpha() and entry.split()[0] != "allow-host-ipv6":
            return unknown
    if "sources:" in query(FIREWALL, "--get-active-zones"):
        return unknown
    details = query(FIREWALL, option, "--list-all")
    info = fields(details.split("rich rules:", 1)[0].rstrip())
    if info.get("target") not in ("default", "DROP", "%%REJECT%%", "REJECT") or info.get("sources"):
        return unknown
    allowed = set(ours)
    for service in info["services"].split():
        require(re.fullmatch(r"[a-zA-Z0-9_.-]+", service))
        spec = fields(query(FIREWALL, "--info-service=" + service))
        if spec.get("includes") or spec.get("source-ports") or spec.get("protocols"):
            return unknown
        info["ports"] += " " + spec["ports"]
    if info.get("source-ports") or info.get("protocols") or info.get("forward-ports"):
        return unknown
    for item in info["ports"].split():
        value, kind = item.split("/")
        require(kind in ("tcp", "udp", "sctp", "dccp") and value != "any")
        if ports(value, "-"):
            allowed.add(kind)
    missing = not allowed.issuperset(PROTOCOLS)
    return Policy(FIREWALL, missing, missing and len(ours) == len(owned), owned, zone)


def inspect(device, local):
    try:
        require(re.fullmatch(INTERFACE, device) and isinstance(local, ipaddress.IPv4Interface))
        conf = ETC / "ufw/ufw.conf"
        if conf.exists():
            enabled = setting(conf, "ENABLED")
            require(enabled in ("yes", "no"))
            if enabled == "yes":
                require(query("/usr/bin/systemctl", "is-active", "ufw.service") == "active")
                return ufw(device, local)
        if Path(FIREWALL).exists():
            require(query("/usr/bin/systemctl", "is-active", "firewalld.service") == "active")
            return firewalld(device, local)
    except (*ERRORS, KeyError):
        pass
    return None


def trusted(program):
    path = Path(program)
    for part in (path, *path.parents):
        info = part.lstat()
        if info.st_uid != 0 or info.st_mode & 0o022 or not (
                stat.S_ISREG(info.st_mode) if part == path else stat.S_ISDIR(info.st_mode)):
            return False
    return program not in (PKEXEC, UFW, FIREWALL) or os.access(path, os.X_OK)


def scope(expected, policy):
    device, local, _, _ = expected
    subnet = local.network
    require(isinstance(local, ipaddress.IPv4Interface) and 16 <= subnet.prefixlen <= 30
            and local.ip not in (subnet.network_address, subnet.broadcast_address)
            and any(subnet.subnet_of(space) for space in PRIVATE) and re.fullmatch(INTERFACE, device))
    require(policy.program in (UFW, FIREWALL) and trusted(PKEXEC) and trusted(policy.program))
    if policy.program == UFW:
        require(all(trusted(ETC / name) for name in ("ufw/ufw.conf", "default/ufw", "ufw/user.rules", "ufw/user6.rules")))
    require(network(expected[:2]) == expected and wifi(expected))
    return str(subnet)


def offer(expected, policy):
    if expected and policy and policy.append:
        with suppress(*ERRORS):
            return scope(expected, policy)
    return ""


def removals():
    items = []
    with suppress(*ERRORS):
        for link in links():
            with suppress(*ERRORS):
                policy = inspect(*link)
                if policy and policy.owned:
                    expected = network(link)
                    items.append(dict(subnet=scope(expected, policy), device=link[0], zone=policy.zone))
    return items


def command(expected, policy, remove):
    subnet = scope(expected, policy)
    require(policy.owned if remove else policy.append)
    args = [PKEXEC, "--disable-internal-agent", policy.program]
    if policy.program == UFW:
        if remove:
            args.append("delete")
        return args + ["allow", "in", "on", expected[0], "from", subnet, "to", "any", "port", "53317", "comment", "kuwai"]
    require(re.fullmatch(ZONE, policy.zone))
    args.append("--zone=" + policy.zone)
    for kind in PROTOCOLS:
        if remove == (kind in policy.owned):
            args.append(("--remove-rich-rule=" if remove else "--add-rich-rule=") + rich(subnet, kind))
    return args


async def authorize(args):
    process = await asyncio.create_subprocess_exec(*args, cwd="/", stdin=subprocess.DEVNULL,
        stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, env={"PATH": "/usr/bin", "LC_ALL": "C"})
    try:
        return await asyncio.wait_for(process.wait(), 120)
    finally:
        if process.returncode is None:
            with suppress(ProcessLookupError, PermissionError):
                process.terminate()


async def change(expected, policy, remove=False):
    try:
        require(policy and await asyncio.to_thread(inspect, *expected[:2]) == policy)
        args = await asyncio.to_thread(command, expected, policy, remove)
        zone, subnet = policy.zone, expected[1].network
        code = await authorize(args)
        if code == 126:
            return "cancelled", await asyncio.to_thread(inspect, *expected[:2])
        if zone and not remove and not code:
            from kuwai_shelf import save
            save(receipt(zone, subnet), stamp(zone, subnet))
        current = await asyncio.to_thread(inspect, *expected[:2])
        if not code and current and current.program == policy.program and current.zone == zone:
            if remove and not current.owned:
                if zone:
                    receipt(zone, subnet).unlink(missing_ok=True)
                return "removed", current
            if not remove and current.owned == PROTOCOLS and not current.blocked:
                return "allowed", current
        return "failed", current
    except ERRORS:
        return "failed", policy


async def revoke(target):
    with suppress(*ERRORS):
        require(isinstance(target, dict))
        for link in links():
            if target.get("device") == link[0] and target.get("subnet") == str(link[1].network):
                policy = inspect(*link)
                if policy and policy.owned and policy.zone == target.get("zone"):
                    outcome, _ = await change(network(link), policy, True)
                    return outcome
    return "failed"
