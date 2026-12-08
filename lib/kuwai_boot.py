"""Restart into another system once (Power → Restart into …), on UEFI machines.

`list` prints the systems the firmware or boot loader can start, as JSON:
`{"via": "systemd-boot"|"efibootmgr"|"", "entries": [...], "targets": [...]}`.
`targets` (the entries other than the running one) is empty on a machine
without UEFI, without either tool, or with one system: the shell shows the
rows only when there is somewhere else to go.

  systemd-boot   `bootctl list --json=short`: its entries the loader reported
                 (not the firmware-setup, shell, power-off or reboot ones).
                 Restarting is `systemctl reboot --boot-loader-entry=ID`,
                 which logind and polkit allow the seat's user with no
                 privilege of ours.
  efibootmgr     the firmware's active Boot#### entries on a disk (a device
                 path with HD(...)); the USB, DVD and network ones are not
                 systems. Setting BootNext needs root: `prepare ID` asks
                 polkit (`pkexec`) to run the root-owned efibootmgr with
                 `--bootnext ID` and nothing else, before the goodbye, so the
                 password prompt is on screen; `reboot ID` then restarts only
                 if BootNext reads back as ID.

An ID is checked against its form (four hex digits for the firmware; letters,
digits, `.`, `_`, `-` and no leading `-` for systemd-boot) and against the
list read again at the moment of use, and reaches each command as one argument.
"""
from __future__ import annotations

import json
import os
import re
import shutil
import stat
import subprocess
import sys

HEX_ID = re.compile(r"^[0-9A-Fa-f]{4}$")
LOADER_ID = re.compile(r"^[A-Za-z0-9._][A-Za-z0-9._-]{0,127}$")
BOOT_LINE = re.compile(r"^Boot([0-9A-Fa-f]{4})(\*?)\s+(.*)$")
NOT_SYSTEMS = ("auto-reboot-to-firmware-setup", "auto-efi-shell", "auto-poweroff", "auto-reboot", "auto-efi-default")
EFIBOOTMGR = ("/usr/bin/efibootmgr", "/usr/sbin/efibootmgr", "/bin/efibootmgr", "/sbin/efibootmgr")
MAX_TITLE = 64


def clean_title(text):
    text = re.sub(r"[\x00-\x1f\x7f]", " ", str(text or "")).strip()
    return text[:MAX_TITLE]


def valid_id(via, entry_id):
    if not isinstance(entry_id, str):
        return False
    if via == "efibootmgr":
        return bool(HEX_ID.match(entry_id))
    if via == "systemd-boot":
        return bool(LOADER_ID.match(entry_id))
    return False


def parse_bootctl(text):
    try:
        data = json.loads(text or "[]")
    except ValueError:
        return []
    out = []
    for e in data if isinstance(data, list) else []:
        if not isinstance(e, dict):
            continue
        eid = e.get("id")
        if not valid_id("systemd-boot", eid) or eid.startswith(NOT_SYSTEMS):
            continue
        if e.get("isReported") is False:
            continue
        out.append({
            "id": eid,
            "title": clean_title(e.get("showTitle") or e.get("title") or eid),
            "current": bool(e.get("isSelected")),
            "default": bool(e.get("isDefault")),
        })
    return out


def parse_efibootmgr(text):
    """(entries, BootCurrent, BootNext) from `efibootmgr` (paths shown, as v18 does or -v)."""
    current = nxt = ""
    order = []
    entries = []
    for line in (text or "").splitlines():
        if line.startswith("BootCurrent:"):
            current = line.split(":", 1)[1].strip().upper()
        elif line.startswith("BootNext:"):
            nxt = line.split(":", 1)[1].strip().upper()
        elif line.startswith("BootOrder:"):
            order = [o.strip().upper() for o in line.split(":", 1)[1].split(",") if HEX_ID.match(o.strip())]
        else:
            m = BOOT_LINE.match(line)
            if not m:
                continue
            num, active, rest = m.group(1).upper(), m.group(2) == "*", m.group(3)
            label, _, path = rest.partition("\t")
            if not path:
                label, path = rest, ""
            if not active or "HD(" not in path:
                continue
            entries.append({"id": num, "title": clean_title(label) or f"Boot{num}", "current": num == current,
                             "default": bool(order) and num == order[0]})
    rank = {n: i for i, n in enumerate(order)}
    entries.sort(key=lambda e: rank.get(e["id"], len(rank)))
    return entries, current, nxt


def targets(entries):
    """Where else this machine can restart into; nothing when there is one system."""
    if len(entries) < 2:
        return []
    return [e for e in entries if not e["current"]]


def run(cmd, timeout=5):
    try:
        r = subprocess.run(cmd, capture_output=True, text=True, timeout=timeout)
    except (OSError, subprocess.TimeoutExpired):
        return None
    return r


def uefi(root="/"):
    return os.path.isdir(os.path.join(root, "sys/firmware/efi"))


def efibootmgr_path(candidates=EFIBOOTMGR):
    """The system's efibootmgr, only if root owns it and nobody else can change it."""
    for p in candidates:
        try:
            st = os.stat(p)
        except OSError:
            continue
        if stat.S_ISREG(st.st_mode) and st.st_uid == 0 and not st.st_mode & 0o022:
            return p
    return None


def discover(root="/"):
    if not uefi(root):
        return {"via": "", "entries": [], "targets": []}
    if shutil.which("bootctl"):
        r = run(["bootctl", "list", "--json=short", "--no-pager"])
        if r is not None and r.returncode == 0:
            entries = parse_bootctl(r.stdout)
            if entries:
                return {"via": "systemd-boot", "entries": entries, "targets": targets(entries)}
    efi = efibootmgr_path()
    if efi:
        r = run([efi, "-v"])
        if r is not None and r.returncode == 0:
            entries, _cur, nxt = parse_efibootmgr(r.stdout)
            return {"via": "efibootmgr", "entries": entries, "targets": targets(entries), "next": nxt}
    return {"via": "", "entries": [], "targets": []}


def allowed(found, entry_id):
    return valid_id(found["via"], entry_id) and any(t["id"].upper() == entry_id.upper() for t in found["targets"])


def prepare(entry_id, found=None):
    """Make ID the next start (firmware only; systemd-boot needs nothing). Returns an exit code."""
    found = found or discover()
    if not allowed(found, entry_id):
        print("That system isn’t one this machine can restart into.", file=sys.stderr)
        return 2
    if found["via"] == "systemd-boot":
        return 0
    efi = efibootmgr_path()
    pkexec = shutil.which("pkexec")
    if not efi or not pkexec:
        print("Restarting into another system needs polkit.", file=sys.stderr)
        return 3
    r = run([pkexec, efi, "--bootnext", entry_id.upper()], timeout=120)
    if r is None or r.returncode != 0:
        print("The next start wasn’t changed.", file=sys.stderr)
        return 4
    return 0


def reboot_argv(entry_id, found):
    if not allowed(found, entry_id):
        return None
    if found["via"] == "systemd-boot":
        return ["systemctl", "reboot", f"--boot-loader-entry={entry_id}"]
    if found["via"] == "efibootmgr" and found.get("next", "").upper() == entry_id.upper():
        return ["systemctl", "reboot"]
    return None


def main(argv=None, execvp=os.execvp):
    argv = sys.argv[1:] if argv is None else argv
    if argv == ["list"]:
        print(json.dumps(discover()))
        return 0
    if len(argv) == 2 and argv[0] == "prepare":
        return prepare(argv[1])
    if len(argv) == 2 and argv[0] == "reboot":
        cmd = reboot_argv(argv[1], discover())
        if not cmd:
            print("The next start isn’t set to that system.", file=sys.stderr)
            return 2
        execvp(cmd[0], cmd)
        return 1
    print("usage: kuwai-boot list | prepare ID | reboot ID", file=sys.stderr)
    return 64


if __name__ == "__main__":
    sys.exit(main())
