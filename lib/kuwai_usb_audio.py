"""On-demand USB audio diagnosis from local read-only sources."""
import hashlib
import json
import os
import re
import subprocess
import time
from pathlib import Path

USB = Path("/sys/bus/usb/devices")
SOUND = Path("/sys/class/sound")
PORT = re.compile(r"^usb (\d+-\d+(?:\.\d+)*)(?:-port(\d+))?: (.*)$")
FAILURE = re.compile(r"unable to enumerate|device not accepting address|device descriptor read.*error|cannot enable|cannot reset|can't read configurations", re.I)


def read(path):
    try:
        return path.read_text(errors="replace").strip()
    except OSError:
        return ""


def capture(command, timeout=3):
    try:
        out = subprocess.run(["setpriv", "--pdeathsig", "KILL", "--", *command],
                             stdin=subprocess.DEVNULL, capture_output=True, text=True, errors="replace", timeout=timeout)
        return out.stdout if out.returncode == 0 else None
    except (OSError, subprocess.TimeoutExpired):
        return None


def history(text):
    ports = {}
    for sequence, line in enumerate(text.splitlines()):
        line = re.sub(r"^usb usb(\d+)-port(\d+):", r"usb \1-\2:", line)
        match = PORT.match(line)
        if not match:
            continue
        port, child, message = match.groups()
        if child:
            port += "." + child
        record = ports.setdefault(port, {})
        if message.startswith("USB disconnect"):
            record["disconnects"] = record.get("disconnects", 0) + 1
        elif message.startswith("Product: "):
            record["product"] = message[9:].strip()
            record["seen"] = sequence
            record.pop("failed", None)
        elif FAILURE.search(message):
            record["failed"] = True
        elif message.startswith("New USB device found"):
            record.pop("failed", None)
    return ports


def hardware(usb=USB, sound=SOUND):
    cards = {}
    if sound.is_dir():
        for card in sound.glob("card[0-9]*"):
            try:
                device = (card / "device").resolve(strict=True)
            except (OSError, RuntimeError):
                continue
            for p in (device, *device.parents):
                if re.fullmatch(r"\d+-\d+(?:\.\d+)*", p.name):
                    cards[p.name] = card.name[4:]
                    break
    devices = {}
    for node in usb.glob("*-*"):
        if not re.fullmatch(r"\d+-\d+(?:\.\d+)*", node.name):
            continue
        product = read(node / "product")
        if product:
            devices[node.name] = {"product": product, "card": cards.get(node.name),
                                  "authorized": read(node / "authorized") != "0"}
    for interface in usb.glob("*:*/bInterfaceClass"):
        port = interface.parent.name.partition(":")[0]
        if port in devices and read(interface) == "03":
            devices[port]["hid"] = True
    return devices


def matches(product, name):
    words = re.findall(r"[a-z0-9]+", product.lower())
    target = re.findall(r"[a-z0-9]+", name.lower())
    if not words or len("".join(words)) < 4:
        return False
    return any(target[i:i+len(words)] == words for i in range(len(target)))


def base(name):
    return re.split(r"\.(?:analog|iec958|digital|pro-output|hdmi)[.-]", name, maxsplit=1)[0]


def diagnose(store, sinks, cards, devices, ports, usb_readable=True):
    rows, seen = [], set()
    saved = store.get("devices", {})
    order = store.get("order", [])
    if not isinstance(saved, dict) or not isinstance(order, list):
        return []
    for index, name in enumerate(order):
        if not isinstance(name, str) or not name.startswith("alsa_output.usb-") or base(name) in seen:
            continue
        row = saved.get(name)
        if not isinstance(row, dict):
            continue
        seen.add(base(name))
        title = str(row.get("title") or "USB audio")
        if title.startswith("alsa_output."):
            title = "USB audio"
        title = re.sub(r"[\x00-\x1f\x7f]", "", title)[:80]
        live = [p for p, d in devices.items() if matches(d["product"], name)]
        old = [p for p, d in ports.items() if matches(d.get("product", ""), name)]
        port = live[0] if len(live) == 1 else ""
        past = max(old, key=lambda p: ports[p].get("seen", -1), default="")
        usb = devices.get(port, {})
        card = usb.get("card")
        matched_cards = [c for c in cards if card is not None and
                         str((c.get("properties") or {}).get("api.alsa.card", (c.get("properties") or {}).get("alsa.card"))) == card]
        profiles = [c.get("active_profile") for c in matched_cards]
        card_name = next((str(c.get("name") or "") for c in matched_cards if c.get("name")), "")
        host = (port or past).rpartition(".")[0]
        if any(base(n) == base(name) for n in sinks or {}):
            state, hint = "ready", "Available in Sound. Choose it to switch."
        elif len(live) > 1:
            state, hint = "ambiguous", "Several matching devices are connected. Check each output in Sound."
        elif port and not usb["authorized"]:
            state, hint = "unauthorized", "USB access is disabled for this device."
        elif port and card is None:
            state, hint = "driver", "USB sees the device, but no audio card is available. Check the USB audio driver."
        elif port and sinks is None:
            state, hint = "service", "The audio service did not respond. Check PipeWire and WirePlumber."
        elif port and "off" in profiles:
            state, hint = "profile", "The audio profile is off. Enable a playback profile in the audio mixer."
        elif port:
            state, hint = "output", "An audio card is present but has no matching output. Check its profile in the audio mixer."
        elif not usb_readable:
            state, hint = "unknown", "USB devices could not be checked."
        elif host and ports.get(host, {}).get("failed"):
            state, hint = "hub", "The hub connection failed. Try connecting directly to the computer."
        elif past and ports[past].get("failed"):
            siblings = [p for p, d in ports.items() if "." in past and p.rpartition(".")[0] == past.rpartition(".")[0] and d.get("failed")]
            if len(siblings) > 1:
                state, hint = "hub", "Several ports on the same hub failed. Try connecting directly to the computer."
            else:
                state, hint = "port", "The last USB port failed to detect a device. Try another port or cable."
        else:
            state, hint = "absent", "No matching USB device detected. Reconnect it directly, then check again."
        shares_hid = bool(host) and any(d.get("hid") and p not in (past, port) and p.rpartition(".")[0] == host
                                        for p, d in devices.items())
        resets = ports.get(host, {}).get("disconnects", 0)
        key = hashlib.md5(base(name).encode(), usedforsecurity=False).hexdigest()
        rows.append({"index": index, "deviceKey": key, "title": title, "state": state, "detail": hint, "sharesHid": shares_hid,
                     "port": port, "lastPort": past, "hubDisconnects": resets, "cardName": card_name})
    return rows


def kernel_state():
    release = os.uname().release
    return {"release": release, "usbAudioLoaded": Path("/sys/module/snd_usb_audio").is_dir(),
            "modulesPresent": (Path("/usr/lib/modules") / release / "kernel").is_dir()}


def report(store, sinks, refresh=None):
    deadline = time.monotonic() + 8
    log = capture(["journalctl", "-k", "-b", "-q", "--no-pager", "--reverse", "-o", "cat", "-n", "500",
                   "--grep=^usb (usb)?[0-9.-]+(-port[0-9]+)?: (Product:|USB disconnect|New USB device found|device descriptor|device not accepting|unable to enumerate|Cannot enable|cannot reset|can't read configurations)"])
    ports = history("\n".join(reversed((log or "").splitlines())))
    kernel = kernel_state()
    attempts = 0
    rows = []
    for delay in (0, 0.25, 0.75, 1.5):
        if delay:
            remaining = deadline - time.monotonic()
            if refresh is None or remaining < delay + 0.5:
                break
            time.sleep(delay)
            sinks = refresh(min(1.5, max(0.1, deadline - time.monotonic())))
        attempts += 1
        command = ["pactl", "-f", "json", "list", "cards"]
        raw = None
        if sinks is not None:
            raw = capture(command) if not delay else capture(command, min(1.5, max(0.1, deadline - time.monotonic())))
        try:
            cards = json.loads(raw or "[]")
        except ValueError:
            cards = []
        if not isinstance(cards, list):
            cards = []
        rows = diagnose(store, sinks, [c for c in cards if isinstance(c, dict)], hardware(), ports, USB.is_dir())
        if not any(r["state"] in ("driver", "service", "output", "hub", "port") for r in rows):
            break
    for row in rows:
        if row["state"] == "driver" and not kernel["usbAudioLoaded"] and not kernel["modulesPresent"]:
            row["detail"] = "USB audio is unavailable for this running kernel. Save your work and restart when ready."
    return {"devices": rows, "journal": log is not None, "audio": sinks is not None, "kernel": kernel, "attempts": attempts}
