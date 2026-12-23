"""What each coding agent leaves on disk: superseded versions, and caches and logs it makes again."""
import os
import re
import shutil
from pathlib import Path

from kuwai_agent_registry import AGENTS

SHARED_REFERENCES = (".t3/userdata/settings.json",)
MAX_REFERENCE = 8 << 20


def _numbers(text):
    return tuple(map(int, re.findall(r"\d+", text)))


def _entry_of(path, root):
    try:
        real, base = Path(path).resolve(strict=True), root.resolve(strict=True)
        return base / real.relative_to(base).parts[0]
    except (OSError, ValueError, IndexError, RuntimeError):
        return None


def current_version(agent, home):
    """The entry in use, or None when nothing on disk says which it is."""
    layout = agent["versions"]
    root, how = Path(home) / layout["root"], layout["current"]
    if "link" in how:
        link = Path(home) / how["link"]
        return _entry_of(link, root) if link.is_symlink() else None
    if "pointer" in how:
        try:
            name = (Path(home) / how["pointer"]).read_text(encoding="utf-8")[:200].strip()
        except (OSError, UnicodeError):
            return None
        found = [p for p in _entries(root, layout) if re.match(layout["match"], p.name).group(1) == name]
        return found[0].resolve() if len(found) == 1 else None
    command = shutil.which(how["command"])
    return _entry_of(command, root) if command else None


def _entries(root, layout):
    try:
        return [p for p in root.iterdir() if re.match(layout["match"], p.name) and not p.is_symlink()
                and (p.is_dir() if layout["kind"] == "dir" else p.is_file())]
    except OSError:
        return []


def referenced(agent, home, entries):
    """Entries a launcher, a link or a settings file still names."""
    home, root = Path(home), Path(home) / agent["versions"]["root"]
    found = set()
    for folder in {home / ".local/bin", home / "bin", home / ".bun/bin", root, root.parent}:
        try:
            links = [p for p in folder.iterdir() if p.is_symlink()]
        except OSError:
            continue
        found.update(filter(None, (_entry_of(p, root) for p in links)))
    for name in (*agent["versions"].get("references", ()), *SHARED_REFERENCES):
        path = home / name
        try:
            if path.stat().st_size > MAX_REFERENCE:
                return {p.resolve() for p in entries}
            text = path.read_text(encoding="utf-8", errors="replace")
        except FileNotFoundError:
            continue
        except OSError:
            return {p.resolve() for p in entries}
        found.update(p.resolve() for p in entries if p.name in text)
    return found


def old_versions(agent, home):
    """(entries that can go, what stays), or None when there's nothing to offer or no telling what's in use."""
    layout = agent.get("versions")
    if not layout:
        return None
    root = Path(home) / layout["root"]
    entries = _entries(root, layout) if root.is_dir() else []
    current = current_version(agent, home) if entries else None
    if not current:
        return None

    def order(p):
        return _numbers(re.match(layout["match"], p.name).group(1))

    if layout["current"].get("beside"):
        older = entries
        now = None
    else:
        named = re.match(layout["match"], current.name)
        if not named:
            return None
        now = _numbers(named.group(1))
        older = [p for p in entries if order(p) < now]
    pinned = referenced(agent, home, older)
    old = sorted((p for p in older if p.resolve() != current and p.resolve() not in pinned), key=order)
    if len(old) < 2 or order(old[-1]) == order(old[-2]):
        return None
    kept = "the one in use and the newest older one" if now is None else \
        f"{named.group(1)} and {re.match(layout['match'], old[-1].name).group(1)}"
    return old[:-1], f"Keep {kept} for rollback"


def cache_paths(agent, home):
    home, seen, out = Path(home), set(), []
    for pattern in agent.get("caches", ()):
        for p in sorted(home.glob(pattern)) if "*" in pattern else [home / pattern]:
            real = os.path.realpath(p)
            if p.is_dir() and not p.is_symlink() and real not in seen:
                seen.add(real)
                out.append(p)
    return out


def running_agents(proc=Path("/proc")):
    """Ids of the agents with a process of yours, or None when that can't be read."""
    names = {name.lower(): a["id"] for a in AGENTS for name in (*a["commands"], *a["processes"])}
    try:
        pids = [p for p in proc.iterdir() if p.name.isdigit()]
    except OSError:
        return None
    found = set()
    for pid in pids:
        try:
            if pid.stat().st_uid != os.getuid():
                continue
            words = [(pid / "comm").read_text(errors="replace").strip()]
            args = (pid / "cmdline").read_bytes().split(b"\0")[:2]
        except OSError:
            continue
        words += [os.path.basename(os.fsdecode(a)) for a in args if a]
        found.update(names[w.lower()] for w in words if w.lower() in names)
    return found
