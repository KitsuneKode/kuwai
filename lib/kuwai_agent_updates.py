"""Read official release metadata at most daily. Only an explicit apply updates one installation."""
import fcntl
import json
import os
from pathlib import Path
import re
import subprocess
import tempfile
import time

from kuwai_agent_registry import AGENTS, command_path
from kuwai_agent_storage import running_agents

VERSION = re.compile(r"(?<![\d.])v?(\d{1,6}\.\d{1,6}\.\d{1,6}(?:-R\d{1,8}\.\d{1,6})?)")
DAY = 86400


def numbers(v):
    return tuple(map(int, re.findall(r"\d+", v)))


def version(text):
    match = VERSION.search(str(text))
    return match[1] if match else ""


def read(args, timeout=5):
    try:
        return subprocess.check_output(args, text=True, timeout=timeout, stdin=subprocess.DEVNULL,
                                       stderr=subprocess.DEVNULL, cwd="/").strip()
    except (OSError, subprocess.SubprocessError, UnicodeError):
        return ""


def newest(spec):
    url = spec.get("url") or "https://registry.npmjs.org/" + spec["npm"].replace("/", "%2f") + "/latest"
    raw = read(["/usr/bin/curl", "-q", "-fsS", "--proto", "=https", "--max-time", "6",
                "--max-filesize", "2097152", "--", url], 8)
    if "pattern" in spec:
        found = re.search(spec["pattern"], raw, re.M)
        return version(found[1]) if found else ""
    if url.endswith(".txt"):
        return version(raw.strip())
    try:
        data = json.loads(raw)
        return version(data.get("version") or data.get("tag_name") or data["info"]["version"])
    except (AttributeError, KeyError, TypeError, ValueError):
        return ""


def native_version(agent, exe, home):
    name = agent["id"]
    if name == "muse":
        try:
            return version((exe.parent / ".muse-version").read_text()[:80])
        except OSError:
            return ""
    if name in ("devin", "claude", "cursor"):
        for part in reversed(exe.resolve().parts):
            if VERSION.match(part):
                return version(part)
    target = "/tool/" + exe.name
    text = read(["/usr/bin/bwrap", "--die-with-parent", "--unshare-all", "--clearenv", "--ro-bind", "/usr", "/usr",
                 "--symlink", "usr/lib", "/lib", "--symlink", "usr/lib", "/lib64", "--symlink", "usr/bin", "/bin",
                 "--dev", "/dev", "--proc", "/proc", "--tmpfs", "/tmp", "--ro-bind", str(exe.resolve()), target,
                 "--setenv", "HOME", "/tmp", "--setenv", "PATH", "/usr/bin", "--chdir", "/tmp", target, "--version"])
    return version(text.partition("public ")[2] if name == "grok" and "public " in text else text)


def installation(agent, exe, home, latest):
    spec = agent["release"]
    package = read(["/usr/bin/pacman", "-Qoq", "--", str(exe)])
    if package:
        return version(read(["/usr/bin/pacman", "-Q", "--", package])), "Arch", []
    npm = spec.get("npm")
    if npm:
        for base, manager in [(home / ".bun/install/global/node_modules", "bun"),
                              (home / ".npm-global/lib/node_modules", "npm")]:
            root = (base / npm).resolve()
            if exe.resolve().is_relative_to(root):
                try:
                    meta = json.loads((root / "package.json").read_text())
                    if meta["name"] == npm:
                        args = ["add", "-g"] if manager == "bun" else ["install", "-g"]
                        return version(meta["version"]), manager, [manager, *args, npm + "@" + latest]
                except (ValueError, OSError, KeyError, TypeError):
                    pass
                return "", manager, []
    url = spec.get("url", "")
    if url.startswith("https://pypi.org/"):
        tool = url.split("/")[-2]
        if exe.resolve().is_relative_to((home / ".local/share/uv/tools" / tool).resolve()):
            listing = read(["uv", "tool", "list"])
            line = next((line for line in listing.splitlines() if line.startswith(tool + " ")), "")
            return version(line), "uv", ["uv", "tool", "upgrade", tool]
    args = []
    if exe.name == agent["commands"][0] and exe.resolve().is_relative_to(home.resolve()) and spec.get("native"):
        args = [str(exe), spec["native"]] if spec["native"] != "launcher" else ["/usr/bin/env", "MUSE_LAUNCHER_INSTALL=1", str(exe)]
    return native_version(agent, exe, home), "Official updater" if args else "Package manager", args


def installations(home):
    seen = {}
    for agent in AGENTS:
        found = command_path(agent["commands"], home)
        if not found:
            continue
        exe = Path(found)
        key = exe.resolve()
        if key in seen:
            seen[key][2].append(agent["id"])
        else:
            seen[key] = (agent, exe, [agent["id"]])
    return seen.values()


def write(path, data):
    with tempfile.NamedTemporaryFile(mode="w", dir=path.parent, delete=False) as f:
        json.dump(data, f)
    os.replace(f.name, path)


def daily(path, apps, now):
    try:
        doc = json.loads(path.read_text())
        if now - doc["checked"] < DAY and isinstance(doc["latest"], dict):
            return doc["latest"]
    except (ValueError, TypeError, OSError, KeyError):
        pass
    doc = {"checked": now, "latest": {}}
    write(path, doc)
    for agent, _, _ in apps:
        doc["latest"][agent["id"]] = newest(agent["release"])
        write(path, doc)
    return doc["latest"]


def apply(agent, exe, home, ids, current, latest, argv):
    busy = running_agents()
    if busy is None or busy.intersection(ids):
        return current, "Close the agent before updating."
    try:
        result = subprocess.run(argv, timeout=180, cwd=home, stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    except subprocess.TimeoutExpired:
        return current, "The update took too long. Check again."
    except OSError:
        return current, "The updater couldn’t start."
    actual, _, _ = installation(agent, exe, home, latest)
    if result.returncode:
        return actual, "The updater stopped before finishing."
    if not actual or numbers(actual) < numbers(latest):
        return actual, "The new version couldn’t be verified."
    return actual, "Updated."


def scan(root, home, requested="", now=None):
    root.mkdir(mode=0o700, parents=True, exist_ok=True)
    with (root / "agents.lock").open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        apps = list(installations(home))
        releases = daily(root / "agent-releases.json", apps, time.time() if now is None else now)
        rows = []
        for agent, exe, ids in apps:
            name = agent["id"]
            latest = version(releases.get(name, ""))
            current, source, argv = installation(agent, exe, home, latest)
            note = ""
            if source == "Arch":
                package = read(["/usr/bin/pacman", "-Qoq", "--", str(exe)])
                note = "Managed with system packages."
                if "beta" in package:
                    note = "Beta channel · managed with system packages."
                    latest = ""
            if requested == name and argv and current and numbers(current) < numbers(latest):
                current, note = apply(agent, exe, home, ids, current, latest, argv)
            ready = bool(current and latest and numbers(current) < numbers(latest))
            rows.append(dict(id=name, ids=ids, name=agent["product"], current=current, latest=latest, source=source,
                             ready=ready, canUpdate=bool(argv and ready), note=note))
        busy = running_agents()
        for row in rows:
            row["busy"] = busy is None or bool(busy.intersection(row["ids"]))
        return rows
