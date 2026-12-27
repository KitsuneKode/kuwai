"""Read official release metadata at most daily. Only an explicit apply updates one installation."""
import fcntl
import json
import os
from pathlib import Path
import re
import signal
import subprocess
import tempfile
import time

from kuwai_agent_registry import AGENTS, command_path
from kuwai_agent_storage import running_agents

VERSION = re.compile(r"(?<![\d.])v?(\d{1,6}\.\d{1,6}\.\d{1,6}(?:-R\d{1,8}\.\d{1,6})?)")
DAY = 86400
LIMIT = 180
REASONS = (
    (r"could not resolve|enotfound|eai_again|network is unreachable|econnrefused|connection (?:refused|reset|timed out)|etimedout|offline",
     "There was no connection."),
    (r"no space left|enospc|disk quota", "There wasn’t enough disk space."),
    (r"permission denied|eacces|eperm|read-only file system", "It isn’t allowed to change its own files."),
    (r"checksum|signature|integrity", "The download didn’t match its checksum."),
    (r"\b(?:403|404|429|50[0-4])\b", "The download site refused it."),
)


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


def daily(path, apps, now, availability=None):
    """Record the attempt before the first request, including on a failed or interrupted run."""
    old = {"checked": None, "latest": {}, "reached": True}
    if availability is None:
        availability = {}
    try:
        doc = json.loads(path.read_text())
        if isinstance(doc["latest"], dict):
            old = {"checked": float(doc["checked"]), "latest": doc["latest"], "reached": doc.get("reached") is not False}
    except (ValueError, TypeError, OSError, KeyError):
        pass
    if old["checked"] is not None and 0 <= now - old["checked"] < DAY:
        if isinstance(doc.get("availability"), dict):
            availability.update(doc["availability"])
        return old["latest"], old["reached"]
    availability.update({agent["id"]: False for agent, _, _ in apps})
    doc = {"checked": now, "latest": dict(old["latest"]), "reached": False, "availability": availability}
    write(path, doc)
    for agent, _, _ in apps:
        got = newest(agent["release"])
        availability[agent["id"]] = bool(got)
        doc["reached"] = doc["reached"] or bool(got)
        doc["latest"][agent["id"]] = got or doc["latest"].get(agent["id"], "")
        write(path, doc)
    return doc["latest"], doc["reached"] or not apps


def reason(said):
    return next((words for pattern, words in REASONS if re.search(pattern, said, re.I)), "")


def run_updater(argv, home):
    """The updater's exit code and the end of what it said. On a time-out everything it started stops with it."""
    with tempfile.TemporaryFile() as said:
        proc = subprocess.Popen(argv, cwd=home, stdin=subprocess.DEVNULL, stdout=said, stderr=said, start_new_session=True)
        try:
            code = proc.wait(LIMIT)
        except subprocess.TimeoutExpired:
            os.killpg(proc.pid, signal.SIGKILL)
            proc.wait()
            raise
        said.seek(max(0, said.seek(0, os.SEEK_END) - 8192))
        return code, said.read().decode(errors="replace")


def apply(agent, exe, home, ids, current, latest, argv):
    busy = running_agents()
    if busy is None or busy.intersection(ids):
        return current, "Close the agent before updating."
    try:
        code, said = run_updater(argv, home)
    except subprocess.TimeoutExpired:
        return current, "The update took too long. Check again."
    except OSError:
        return current, "The updater couldn’t start."
    actual, _, _ = installation(agent, exe, home, latest)
    if code:
        return actual, " ".join(["The updater stopped before finishing.", reason(said)]).strip()
    if not actual or numbers(actual) < numbers(latest):
        return actual, "The new version couldn’t be verified."
    return actual, "Updated."


def scan(root, home, requested="", now=None, expected=None):
    root.mkdir(mode=0o700, parents=True, exist_ok=True)
    with (root / "agents.lock").open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        apps = list(installations(home))
        availability = {}
        releases, reachable = daily(root / "agent-releases.json", apps, time.time() if now is None else now, availability)
        rows = []
        for agent, exe, ids in apps:
            name = agent["id"]
            reached = availability.get(name, reachable) is True
            latest = version(releases.get(name, ""))
            current, source, argv = installation(agent, exe, home, latest)
            note = ""
            package = ""
            if source == "Arch":
                package = read(["/usr/bin/pacman", "-Qoq", "--", str(exe)])
                note = "Managed with system packages."
                if "beta" in package:
                    note = "Beta channel · managed with system packages."
                    latest = ""
            if requested == name:
                if not reached:
                    note = "Release page unavailable. Wait for the next daily check."
                elif expected is not None and expected != latest:
                    note = "The release changed. Review it again."
                elif not current or not latest or not argv:
                    note = "Couldn’t verify the installation."
                elif numbers(current) < numbers(latest):
                    current, note = apply(agent, exe, home, ids, current, latest, argv)
            ready = bool(current and latest and numbers(current) < numbers(latest))
            rows.append(dict(id=name, ids=ids, name=agent["product"], current=current, latest=latest, source=source,
                             ready=ready, canUpdate=bool(argv and ready), note=note, reached=reached, package=package))
        busy = running_agents()
        for row in rows:
            row["busy"] = busy is None or bool(busy.intersection(row["ids"]))
        return rows
