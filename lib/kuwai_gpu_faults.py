"""Graphics card faults since startup, from the kernel's log: NVIDIA's Xid lines and Intel's GPU HANG.

  python3 -I lib/kuwai_gpu_faults.py    the worst fault since startup as one line of JSON, or nothing

The journal is read as you, no root. A fault has a kind: `lost` (the card is gone until a restart), `hang`
(it stopped responding and was reset) or `error` (a program's drawing failed). Xid 45 and 154 only
accompany another fault and are left out.
"""
import json
import re
import subprocess
import sys
import time

XID = re.compile(r"NVRM: Xid \(([^)]*)\): (\d+)(.*)", re.S)
XID_APP = re.compile(r"\bname=([^,]+)")
HANG = re.compile(r"\bi915 .*GPU HANG:(.*)", re.S)
HANG_APP = re.compile(r"\bin (.+?) ?\[\d+\]")
GREP = r"NVRM: Xid|GPU HANG"
KINDS = ("error", "hang", "lost")
LOST = {79}
HUNG = {8, 61, 62, 109, 119, 120}
ASIDE = {45, 154}
BOOT_GAP_S = 600
SHOWN_LINES = 20


def app_name(raw):
    name = re.sub(r"[^\w .+-]", "", raw or "").strip()[:32]
    return "" if name in ("", "unknown") else name


def parse(message):
    m = XID.search(message)
    if m:
        code = int(m[2])
        if code in ASIDE:
            return None
        found = XID_APP.search(m[3])
        kind = "lost" if code in LOST else "hang" if code in HUNG else "error"
        return {"card": "NVIDIA", "kind": kind, "app": app_name(found[1] if found else "")}
    m = HANG.search(message)
    if m:
        found = HANG_APP.search(m[1])
        return {"card": "Intel", "kind": "hang", "app": app_name(found[1] if found else "")}
    return None


def rows(text):
    out = []
    for line in (text or "").splitlines():
        try:
            row = json.loads(line)
        except ValueError:
            continue
        if isinstance(row, dict) and isinstance(row.get("MESSAGE"), str) and row.get("_TRANSPORT", "kernel") == "kernel":
            out.append(row)
    return out


def moment(row):
    try:
        return int(row["__REALTIME_TIMESTAMP"]) / 1e6
    except (KeyError, TypeError, ValueError):
        return 0.0


def faults(text):
    out = []
    for row in rows(text):
        fault = parse(row["MESSAGE"])
        if fault:
            out.append({**fault, "at": moment(row), "boot": str(row.get("_BOOT_ID", "")), "line": row["MESSAGE"][:300]})
    return out


def worst(found):
    return max(found, key=lambda f: (KINDS.index(f["kind"]), f["at"]), default=None)


def journal(*args):
    try:
        done = subprocess.run(["journalctl", "-k", "-b", "-q", "--no-pager", "-o", "json", *args],
                              stdin=subprocess.DEVNULL, capture_output=True, text=True, errors="replace", timeout=10)
    except (OSError, subprocess.SubprocessError):
        return ""
    return done.stdout


def read():
    """(faults, when the log begins), or None when this account can't read the kernel's log."""
    first = rows(journal("--lines=+1"))
    if not first:
        return None
    return faults(journal("--grep=" + GREP)), moment(first[0])


def clock(at, now):
    return time.strftime("%H:%M" if now - at < 20 * 3600 else "%-d %b, %H:%M", time.localtime(at))


def verdict(state, booted, now):
    """(status, message, fix) for the doctor."""
    if state is None:
        return ("skipped", "unknown: this account can't read the kernel's log", "")
    found, begins = state
    whole = begins - booted <= BOOT_GAP_S
    since = "since startup" if whole else f"since {clock(begins, now)}"
    bad = worst(found)
    if not bad:
        if whole:
            return ("ok", "no graphics card faults since startup", "")
        return ("skipped", f"no graphics card faults {since}; before that is unknown, the log is gone", "")
    count = f"{len(found)} graphics card fault{'' if len(found) == 1 else 's'} {since}"
    last = max(found, key=lambda f: f["at"])
    tail = f", the last at {clock(last['at'], now)}" + (f" in {last['app']}" if last["app"] else "")
    if bad["kind"] == "lost":
        return ("bad", f"the {bad['card']} card stopped working; {count}{tail}", "Save your work and restart the computer")
    if bad["kind"] == "hang":
        return ("warn", f"the {bad['card']} card stopped responding; {count}{tail}",
                "Restart the computer if the screen stutters or freezes")
    return ("warn", count + tail, "Restart that app if it looks wrong; look for a driver update if it keeps happening: kuwai update")


def alert(found):
    bad = worst(found)
    if not bad:
        return None
    lines = [f["line"] for f in found[-SHOWN_LINES:]]
    return {"id": f"gpu-{bad['boot']}-{bad['card']}-{bad['kind']}", "exe": bad["card"], "signal": "GPU-" + bad["kind"].upper(),
            "time": str(int(bad["at"])), "brief": "Graphics card faults since startup:\n" + "\n".join(lines)}


if __name__ == "__main__":
    row = alert(faults(journal("--grep=" + GREP)))
    if row:
        print(json.dumps(row))
    sys.exit(0)
