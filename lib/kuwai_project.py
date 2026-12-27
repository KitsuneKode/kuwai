import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import stat
import subprocess
import tomllib

AGENTS = {"codex": "launch /usr/bin/env codex", "claude": "launch /usr/bin/env claude",
          "opencode": "launch /usr/bin/env opencode"}
CUES = {
    "mise.toml": "mise", ".mise.toml": "mise", "mise.local.toml": "mise", ".mise.local.toml": "mise",
    ".tool-versions": "Tool versions", ".node-version": "Node", ".nvmrc": "Node",
    ".python-version": "Python", ".ruby-version": "Ruby", "package.json": "JavaScript",
    "bun.lock": "Bun", "bun.lockb": "Bun", "pnpm-lock.yaml": "pnpm", "yarn.lock": "Yarn",
    "package-lock.json": "npm", "Cargo.toml": "Rust · Cargo", "Cargo.lock": "Rust · Cargo",
    "rust-toolchain.toml": "Rust", "rust-toolchain": "Rust",
    "pyproject.toml": "Python", "uv.lock": "Python · uv", "uv.toml": "Python · uv",
    "poetry.lock": "Python · Poetry", "go.mod": "Go", "Gemfile": "Ruby · Bundler",
    ".envrc": "direnv", ".env": "Local environment", ".nvim.lua": "Editor settings",
    ".nvimrc": "Editor settings", ".exrc": "Editor settings", "AGENTS.md": "Agent instructions",
    "CLAUDE.md": "Claude instructions", "opencode.json": "opencode settings",
    "opencode.jsonc": "opencode settings", ".codex/config.toml": "Codex settings",
    ".claude/settings.json": "Claude settings", ".claude/settings.local.json": "Claude settings",
    ".config/mise.toml": "mise", ".config/mise/config.toml": "mise", ".mise/config.toml": "mise",
}
NAMES = {"node": "Node", "nodejs": "Node", "python": "Python", "ruby": "Ruby", "go": "Go",
         "rust": "Rust", "bun": "Bun", "npm": "npm", "pnpm": "pnpm", "yarn": "Yarn"}


def version(tool, value):
    if tool in NAMES and isinstance(value, str) and len(value) <= 16 and re.fullmatch(r"v?[0-9]+(?:\.[0-9]+){0,3}", value):
        return NAMES[tool] + " " + value
    return ""


def describe_file(name, raw):
    cue = CUES[name]
    try:
        if name == "package.json":
            doc = json.loads(raw)
            value = doc.get("packageManager") if isinstance(doc, dict) else None
            if isinstance(value, str):
                tool, _, v = value.partition("@")
                if tool in ("bun", "npm", "yarn", "pnpm"):
                    return version(tool, v.split("+")[0]) or NAMES[tool]
        if cue == "mise":
            tools = tomllib.loads(raw.decode()).get("tools", {})
            if isinstance(tools, dict):
                values = [version(k, v) for k, v in tools.items()]
                versions = [v for v in values if v][:3]
                return "mise selects " + " · ".join(versions) if versions else cue
        if name == ".tool-versions":
            values = []
            for line in raw.decode().splitlines():
                parts = line.split()
                if len(parts) >= 2 and (v := version(*parts[:2])):
                    values.append(v)
                if len(values) == 3:
                    break
            return " · ".join(values) or cue
        if name.endswith("-version") or name == ".nvmrc":
            return version(cue.lower(), raw.decode().strip()) or cue
    except (ValueError, RecursionError):
        return cue + " · Check format"
    return cue


def read_file(root, name):
    parts = name.split("/")
    fd = os.dup(root)
    try:
        for part in parts[:-1]:
            child = os.open(part, os.O_DIRECTORY | os.O_NOFOLLOW | os.O_RDONLY, dir_fd=fd)
            os.close(fd)
            fd = child
        info = os.stat(parts[-1], dir_fd=fd, follow_symlinks=False)
        limit = 8 << 20 if name.endswith((".lock", ".lockb", "-lock.json", "-lock.yaml")) else 1 << 20
        if not stat.S_ISREG(info.st_mode) or info.st_size > limit:
            raise ValueError("Unsupported setup file")
        file = os.open(parts[-1], os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK, dir_fd=fd)
        with os.fdopen(file, "rb") as stream:
            if not stat.S_ISREG(os.fstat(file).st_mode):
                raise ValueError("Unsupported setup file")
            raw = stream.read(limit + 1)
            if len(raw) > limit:
                raise ValueError("Large setup file")
            return raw
    except FileNotFoundError:
        return None
    finally:
        os.close(fd)


def inspect(path, branch, head):
    root = os.open(path, os.O_DIRECTORY | os.O_NOFOLLOW | os.O_RDONLY)
    try:
        info = os.fstat(root)
        fingerprint = [path, info.st_dev, info.st_ino, branch, head]
        tools = []
        for name in CUES:
            raw = read_file(root, name)
            if raw is None:
                continue
            fingerprint.append([name, hashlib.sha256(raw).hexdigest()])
            label = describe_file(name, raw)
            if label not in tools:
                tools.append(label)
    finally:
        os.close(root)
    agents = [name for name in AGENTS if shutil.which(name)]
    digest = hashlib.sha256(json.dumps(fingerprint).encode()).hexdigest()
    return dict(tools=tools, digest=digest, agents=agents, ready=bool(shutil.which("kitty") and shutil.which("nvim")))


def start(path, ident, review, approved, agent, hypr, read):
    plan = review(path)
    if not plan["ready"] or approved != plan["digest"] or (agent and agent not in plan["agents"]):
        raise ValueError("Review the project again.")
    clients = hypr("clients", list)
    if clients is None:
        raise ValueError("Couldn’t check open projects.")
    for win in clients:
        if not isinstance(win, dict) or (win.get("initialClass") or win.get("class")) != ident or not win.get("mapped"):
            continue
        addr = win.get("address")
        if not isinstance(addr, str) or not re.fullmatch(r"0x[0-9a-fA-F]+", addr):
            raise ValueError("Couldn’t find the project window.")
        if (read("hyprctl", "dispatch", "hl.dsp.focus({window = 'address:" + addr + "'})") or b"").strip() != b"ok":
            raise ValueError("Couldn’t focus the project.")
        return
    session = ["launch --cwd=.", "new_tab Editor", "launch /usr/bin/env nvim -- ."]
    if agent:
        session.extend(["new_tab Agent", AGENTS[agent], "focus"])
    if (read("hyprctl", "dispatch", "kuwai.run('a:SUPER+CTRL+DOWN')") or b"").strip() != b"ok":
        raise ValueError("Couldn’t switch workspace.")
    if review(path)["digest"] != approved:
        raise ValueError("The project changed. Review it again.")
    env = dict(os.environ, PATH=os.pathsep.join(d for d in os.get_exec_path() if os.path.isabs(d)))
    child = subprocess.Popen(["kitty", "--class", ident, "--directory", ".", "--session", "-"],
                             cwd=path, env=env, stdin=subprocess.PIPE, stdout=subprocess.DEVNULL,
                             stderr=subprocess.DEVNULL, start_new_session=True)
    with child.stdin:
        child.stdin.write(("\n".join(session) + "\n").encode())
    try:
        if child.wait(timeout=0.3):
            raise ValueError("The project window didn’t open.")
    except subprocess.TimeoutExpired:
        pass
