"""Listening TCP ports, from /proc: which port, on which address, held by which process."""
import ipaddress
import os

EPHEMERAL = 32768


def address(hexaddr, family):
    try:
        raw = bytes.fromhex(hexaddr)
        if family == "tcp":
            return str(ipaddress.IPv4Address(raw[::-1]))
        return str(ipaddress.IPv6Address(b"".join(raw[i:i + 4][::-1] for i in range(0, 32, 4))))
    except (ValueError, TypeError):
        return ""


def reach(host):
    """Who can connect: "here" (this computer only), "all" (every network it is on) or "one" (one address of it)."""
    try:
        ip = ipaddress.ip_address(host)
    except ValueError:
        return "all"
    ip = getattr(ip, "ipv4_mapped", None) or ip
    return "here" if ip.is_loopback else "all" if ip.is_unspecified else "one"


def listeners(root="/proc"):
    """{socket inode: {port, host, uid}} of everything that listens."""
    out = {}
    for family in ("tcp", "tcp6"):
        try:
            with open(os.path.join(root, "net", family)) as stream:
                next(stream, None)
                for line in stream:
                    f = line.split()
                    if len(f) < 10 or f[3] != "0A" or not f[9].isdigit() or f[9] == "0":
                        continue
                    hexaddr, _, hexport = f[1].rpartition(":")
                    try:
                        port, uid = int(hexport, 16), int(f[7])
                    except ValueError:
                        continue
                    if 0 < port < 65536:
                        out[f[9]] = {"port": port, "host": address(hexaddr, family), "uid": uid}
        except OSError:
            continue
    return out


def owners(inodes, pids, root="/proc"):
    """{socket inode: [pids holding it]} for the processes whose open files can be read."""
    out = {}
    if not inodes:
        return out
    for pid in pids:
        folder = "%s/%d/fd" % (root, pid)
        try:
            with os.scandir(folder) as fds:
                for fd in fds:
                    try:
                        target = os.readlink(fd.path)
                    except OSError:
                        continue
                    if target.startswith("socket:[") and target[8:-1] in inodes:
                        held = out.setdefault(target[8:-1], [])
                        if pid not in held:
                            held.append(pid)
        except OSError:
            continue
    return out


class Watch:
    """The ports now. Who holds them is only looked up again when the set of sockets changed, or a holder went away."""

    def __init__(self, root="/proc"):
        self.root = root
        self.key = None
        self.held = {}

    def read(self, procs, mine):
        """[{port, host, uid, pids}], one per port and address."""
        now = listeners(self.root)
        gone = any(p not in procs for pids in self.held.values() for p in pids)
        key = frozenset(now)
        if key != self.key or gone:
            self.key = key
            self.held = owners(set(now), mine, self.root)
        return [dict(s, pids=self.held.get(inode, [])) for inode, s in now.items()]


def merge(entries):
    """One entry per port: reachable as widely as its widest address says."""
    rank = {"here": 0, "one": 1, "all": 2}
    by = {}
    for e in entries:
        wide = reach(e["host"])
        was = by.get(e["port"])
        if was is None or rank[wide] > rank[was["reach"]]:
            by[e["port"]] = {"port": e["port"], "host": e["host"], "reach": wide}
    return sorted(by.values(), key=lambda p: (p["port"] >= EPHEMERAL, p["port"]))
