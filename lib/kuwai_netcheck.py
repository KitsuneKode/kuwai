"""Where a bad connection breaks: Wi-Fi, router, DNS, the internet, or GitHub over https and ssh."""
from concurrent.futures import ThreadPoolExecutor
import json
import random
import re
import socket
import ssl
import struct
import subprocess
import time

GITHUB = "github.com"
OUTSIDE = ("1.1.1.1", "8.8.8.8")
TRIES = 12
WAIT_S = 1.4
RESTART = "Turn the router off for a minute. If it stays like this, tell your internet provider"
REDIAL = ('Put "Host github.com" in ~/.ssh/config with "ConnectTimeout 3" and "ConnectionAttempts 8" under it, '
          "so ssh tries again instead of waiting")
WEB_PORT = ('Preview ssh.github.com on port 443 with kuwai doctor --github-ssh')


def command(argv, timeout=3):
    try:
        done = subprocess.run(argv, stdin=subprocess.DEVNULL, capture_output=True, text=True, timeout=timeout)
    except (OSError, subprocess.SubprocessError, UnicodeError):
        return ""
    return done.stdout if done.returncode == 0 else ""


def link():
    rows = [line.split(":") for line in command(["nmcli", "-t", "-f", "TYPE,STATE", "device"]).splitlines()]
    kinds = {row[0] for row in rows if len(row) > 1 and row[1] == "connected"}
    if "wifi" in kinds:
        seen = command(["nmcli", "-t", "-f", "IN-USE,SIGNAL", "device", "wifi", "list", "--rescan", "no"])
        found = re.search(r"^\*:(\d+)$", seen, re.M)
        return {"kind": "wifi", "signal": int(found.group(1)) if found else None}
    return {"kind": "wired" if "ethernet" in kinds else "none" if rows else "unknown", "signal": None}


def gateway():
    try:
        routes = json.loads(command(["ip", "-j", "route", "show", "default"]) or "[]")
        return min((r for r in routes if r.get("gateway")), key=lambda r: r.get("metric", 0))["gateway"]
    except (ValueError, KeyError, TypeError):
        return ""


def connect(address, port, wait=WAIT_S):
    started = time.monotonic()
    try:
        with socket.create_connection((address, port), wait):
            return "open", time.monotonic() - started
    except ConnectionRefusedError:
        return "refused", time.monotonic() - started
    except OSError:
        return "lost", time.monotonic() - started


def router(address):
    if not address:
        return {"address": False, "answers": False, "ms": None}
    for port in (53, 80, 443):
        state, took = connect(address, port, 1)
        if state != "lost":
            return {"address": True, "answers": True, "ms": round(took * 1000)}
    ping = command(["ping", "-n", "-c", "2", "-i", "0.2", "-W", "1", address])
    return {"address": True, "answers": bool(ping), "ms": None}


def ask_directly(server, name=GITHUB, wait=2):
    question = b"".join(bytes([len(part)]) + part.encode() for part in name.split(".")) + b"\0"
    packet = struct.pack(">HHHHHH", random.randrange(65536), 0x100, 1, 0, 0, 0) + question + struct.pack(">HH", 1, 1)
    with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as client:
        client.settimeout(wait)
        try:
            client.sendto(packet, (server, 53))
            return client.recv(2048)[:2] == packet[:2]
        except OSError:
            return False


def look_up(name=GITHUB):
    started = time.monotonic()
    try:
        found = socket.getaddrinfo(name, 443, socket.AF_INET, socket.SOCK_STREAM)
        return {"addresses": [row[4][0] for row in found], "ms": round((time.monotonic() - started) * 1000)}
    except OSError:
        return {"addresses": [], "ms": None}


def speaks(address, port):
    try:
        with socket.create_connection((address, port), WAIT_S) as client:
            client.settimeout(4)
            if port == 443:
                with ssl.create_default_context().wrap_socket(client, server_hostname=GITHUB):
                    return True
            client.sendall(b"SSH-2.0-kuwai\r\n")
            return client.recv(64).startswith(b"SSH-")
    except OSError:
        return False


def dial(pool, targets, port, tries=TRIES):
    if not targets:
        return {"tried": 0, "opened": 0}
    states = list(pool.map(lambda i: connect(targets[i % len(targets)], port)[0], range(tries)))
    return {"tried": tries, "opened": states.count("open")}


def service(pool, targets, port):
    seen = dial(pool, targets, port)
    seen["works"] = bool(seen["opened"]) and any(speaks(targets[0], port) for _ in range(5))
    return seen


def redials():
    settings = dict(line.split(" ", 1) for line in command(["ssh", "-G", GITHUB]).splitlines() if " " in line)
    timeout, attempts = settings.get("connecttimeout", ""), settings.get("connectionattempts", "")
    return timeout.isdigit() and 0 < int(timeout) <= 10 and attempts.isdigit() and int(attempts) >= 4


def measure():
    with ThreadPoolExecutor(max_workers=3 * TRIES + 8) as pool:
        near = pool.submit(link), pool.submit(lambda: router(gateway()))
        name = pool.submit(look_up)
        api = pool.submit(handshake, "api.github.com")
        direct = pool.submit(lambda: any(pool.map(ask_directly, OUTSIDE)))
        outside = pool.submit(dial, pool, OUTSIDE, 443, 8)
        try:
            names = name.result(timeout=6)
        except TimeoutError:
            names = {"addresses": [], "ms": None}
        https = pool.submit(service, pool, names["addresses"], 443)
        over_ssh = pool.submit(service, pool, names["addresses"], 22)
        return {"link": near[0].result(), "router": near[1].result(), "dns": dict(names, direct=direct.result()),
                "internet": outside.result(), "api": api.result(), "https": https.result(), "ssh": over_ssh.result(), "redials": redials()}


def patchy(seen):
    return seen["tried"] - seen["opened"] >= max(2, seen["tried"] // 6)


def dropped(seen):
    return f"{seen['tried'] - seen['opened']} of {seen['tried']} new connections got no answer"


def judge(seen):
    """(id, status, message, fix) for each step out from this computer; a step past a broken one is skipped."""
    wifi, near, dns, outside = seen["link"], seen["router"], seen["dns"], seen["internet"]
    reached = outside["opened"] > 0
    signal = wifi["signal"]
    if wifi["kind"] == "none" and not near["answers"] and not reached:
        yield "wifi", "warn", "Not connected", "Pick a network in Controls, or plug in a cable"
    elif wifi["kind"] == "wifi" and signal is not None and signal < 35:
        yield "wifi", "warn", f"Weak signal, {signal}%", "Move closer to the router, or use a cable"
    else:
        name = {"wifi": "Connected", "wired": "Wired"}.get(wifi["kind"], "Connected another way")
        yield "wifi", "ok", name + (f", signal {signal}%" if signal is not None else ""), ""

    if near["answers"]:
        yield "router", "ok", "Answers" + (f" in {near['ms']} ms" if near["ms"] is not None else ""), ""
    elif reached:
        yield "router", "ok", "Doesn't answer checks, but passes traffic on", ""
    else:
        yield ("router", "warn", "No answer" if near["address"] else "Gave this computer no address",
               "Turn the router off and on, then connect again")
        for name in ("dns", "internet", "github-https", "github-ssh"):
            yield name, "skipped", "Needs the router first", ""
        return

    if dns["addresses"]:
        slow = dns["ms"] > 1500
        yield ("dns", "warn" if slow else "ok", f"Finds addresses in {dns['ms']} ms",
               "Check again on another network before changing DNS" if slow else "")
    elif dns["direct"]:
        yield "dns", "warn", "Your DNS server doesn't answer, though the internet is up", "Check again on another network before changing DNS"
    else:
        yield "dns", "warn", "No answer", RESTART

    if not reached:
        yield "internet", "warn", "Nothing past the router answers", RESTART
    elif patchy(outside):
        yield "internet", "warn", dropped(outside), RESTART
    else:
        yield "internet", "ok", "New connections open", ""

    https, over_ssh = seen["https"], seen["ssh"]
    if not dns["addresses"] or not reached:
        for name in ("github-https", "github-ssh"):
            yield name, "skipped", "Needs DNS and the internet first", ""
        return
    if not https["opened"] and not over_ssh["opened"]:
        for name in ("github-https", "github-ssh"):
            yield name, "warn", "GitHub doesn't answer, though the internet does", "Look at githubstatus.com, then try again later"
        return
    if not https["works"]:
        yield "github-https", "warn", "No secure connection to GitHub", "Look for a sign-in page, a proxy or a VPN on this network"
    elif patchy(https):
        yield "github-https", "warn", dropped(https) + "; the ones that open work", "Try again when one hangs. " + RESTART
    else:
        yield "github-https", "ok", "Connects", ""
    if "api" in seen:
        ms, state = seen["api"]
        if state == "ok":
            yield "github-api", "ok", f"Connected securely. DNS took {ms} ms", ""
        else:
            yield "github-api", "warn", failure("GitHub API", state), "Compare with another network"
    if not over_ssh["works"]:
        yield "github-ssh", "warn", "GitHub SSH did not answer. Some networks block port 22", WEB_PORT
    elif patchy(over_ssh):
        yield ("github-ssh", "ok" if seen["redials"] else "warn", dropped(over_ssh)
               + ("; ssh tries again by itself" if seen["redials"] else "; the ones that open work"), REDIAL)
    else:
        yield "github-ssh", "ok", "Connects", ""


def handshake(host, ssh_port=None):
    names = look_up(host)
    if not names["addresses"]:
        return None, "dns"
    state = "tcp"
    for attempt in range(2):
        address = names["addresses"][attempt % len(names["addresses"])]
        try:
            with socket.create_connection((address, ssh_port or 443), WAIT_S) as client:
                client.settimeout(4)
                if ssh_port:
                    state = "ssh"
                    with client.makefile("rb") as banner:
                        if banner.read(4) == b"SSH-":
                            return names["ms"], "ok"
                else:
                    state = "tls"
                    with ssl.create_default_context().wrap_socket(client, server_hostname=host):
                        return names["ms"], "ok"
        except OSError:
            continue
    return names["ms"], state


def failure(name, state):
    if state == "dns":
        return f"DNS could not find {name}"
    if state == "tcp":
        return f"{name} did not accept a connection"
    return f"{name} could not start a secure connection"


def diagnosis(near, portal, web, api, ssh, alternate):
    if portal:
        return "This network needs a sign-in", "Open the sign-in page in your browser.", False
    if not near["address"] and all(r[1] in ("dns", "tcp") for r in (web, api, ssh, alternate)):
        return "No IPv4 reply from GitHub", "Check the connection in Controls.", False
    timing = f"Router replied in {near['ms']} ms." if near["ms"] is not None else "Router timing unavailable."
    for name, (_, state) in (("GitHub", web), ("GitHub API", api)):
        if state != "ok":
            return failure(name, state), timing + " Compare with another network.", False
    slow = max(web[0], api[0])
    if slow >= 500:
        return f"DNS took {slow} ms", timing + " Check again to see if the delay lasts.", False
    if ssh[1] != "ok" and alternate[1] == "ok":
        return "GitHub SSH answered only on port 443", "Review the SSH change before saving it.", True
    if ssh[1] != "ok":
        return "Neither GitHub SSH port answered", "Web access works. Try another network.", False
    return "GitHub web, API and SSH answered", f"DNS took up to {slow} ms. " + timing, False


def diagnose():
    with ThreadPoolExecutor(max_workers=6) as pool:
        near = pool.submit(lambda: router(gateway()))
        portal = pool.submit(command, ["nmcli", "-t", "-f", "CONNECTIVITY", "general"])
        probes = [pool.submit(handshake, *args) for args in ((GITHUB,), ("api.github.com",), (GITHUB, 22), ("ssh.github.com", 443))]
        title, detail, offer = diagnosis(near.result(), portal.result().strip() == "portal", *(p.result() for p in probes))
        return {"title": title, "detail": detail, "offer": offer}
