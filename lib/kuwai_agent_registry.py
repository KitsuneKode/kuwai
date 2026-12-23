"""The coding agents kuwai knows, read from the same file the shell reads."""
import json
import os
import re
import shutil
from pathlib import Path

DATA = Path(__file__).resolve().parents[1] / "shell/config/agentRegistryData.mjs"
_HEAD = "export const AGENTS = "


def load(path=DATA):
    text = Path(path).read_text(encoding="utf-8")
    if not text.startswith(_HEAD) or not text.rstrip().endswith("];"):
        raise ValueError("the agent registry isn't in its expected form")
    return json.loads(text[len(_HEAD):].rstrip()[:-1])


AGENTS = load()
_INDEX = {key.lower(): a for a in AGENTS for key in (a["id"], *a["aliases"], *a["drivers"])}


def base_name(name):
    raw = re.sub(r"^(provider-instance:)?(acpregistry[_-])?", "", str(name or "").strip(), flags=re.I)
    return raw, re.sub(r"[_-](\d+|\d+nd|personal|work|main|local|agent)$", "", raw, flags=re.I)


def agent_for(name):
    raw, base = base_name(name)
    dashed = re.sub(r"\s+", "-", raw.lower())
    for key in (dashed, base_name(dashed)[1], *re.split(r"[\s_-]+", base.lower())):
        if key in _INDEX:
            return _INDEX[key]
    return None


PROCESSES = {p.lower(): a for a in AGENTS for p in (*a["commands"], *a["processes"])}


def process_agent(name):
    stem = re.sub(r"\.(js|mjs|cjs|exe)$", "", os.path.basename(str(name or "")).lower())
    if stem in PROCESSES or stem in _INDEX:
        return PROCESSES.get(stem) or _INDEX[stem]
    parts = re.split(r"[^a-z0-9]+", stem)
    for n, part in enumerate(parts):
        if part in _INDEX and len(part) > (2 if n == 0 else 5):
            return _INDEX[part]
    return None


def agent_id(name):
    found = agent_for(name)
    return found["id"] if found else base_name(name)[1].lower()


def homes(agent, home):
    return sorted({p for g in agent["homes"] for p in Path(home).glob(g) if p.is_dir()})


def bin_dirs(home):
    return [Path(home) / d for d in (".local/bin", ".bun/bin", ".npm-global/bin", ".cargo/bin")]


def command_path(names, home):
    for name in names:
        found = shutil.which(name)
        if found:
            return found
        for d in bin_dirs(home):
            if os.access(d / name, os.X_OK) and (d / name).is_file():
                return str(d / name)
    return None


def installed(home):
    return [a["id"] for a in AGENTS if command_path(a["commands"], home)]
