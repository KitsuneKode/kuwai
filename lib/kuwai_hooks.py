"""Run user hooks in ~/.config/kuwai/custom/hooks/<event>.d safely."""
import os
import re
import shutil
import subprocess
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
HOOK_EVENTS = ("look-changed", "post-update", "battery-low", "post-login")
ENV_KEY_RE = re.compile(r"^KUWAI_[A-Z0-9_]{1,40}$")


def config_home():
    return Path(os.environ.get("XDG_CONFIG_HOME") or Path.home() / ".config")


def hooks_root():
    return config_home() / "kuwai/custom/hooks"


def hooks_dir(event):
    if event not in HOOK_EVENTS:
        raise ValueError(f"unknown hook event: {event}")
    return hooks_root() / f"{event}.d"


def run_hooks(event, env_extra=None, timeout=10):
    folder = hooks_dir(event)
    if not folder.is_dir():
        return []
    env = dict(os.environ)
    env["KUWAI_HOOK_EVENT"] = event
    if env_extra:
        for k, v in env_extra.items():
            if isinstance(k, str) and ENV_KEY_RE.fullmatch(k):
                env[k] = str(v)
    errors = []
    for name in sorted(os.listdir(folder)):
        if name.startswith(".") or name.endswith(".sample"):
            continue
        path = folder / name
        if path.is_symlink() or not path.is_file() or not os.access(path, os.X_OK):
            continue
        try:
            r = subprocess.run([str(path)], env=env, stdin=subprocess.DEVNULL, capture_output=True, timeout=timeout)
            if r.returncode != 0:
                errors.append(f"hook:{name}:{r.returncode}")
        except (OSError, subprocess.TimeoutExpired):
            errors.append(f"hook:{name}:err")
    return errors


def ensure_samples(src_root=None):
    base = Path(src_root) if src_root else ROOT
    src_hooks = base / "home/.config/kuwai/custom/hooks"
    created = []
    for event in HOOK_EVENTS:
        dst_dir = hooks_dir(event)
        dst_dir.mkdir(parents=True, exist_ok=True)
        src_sample = src_hooks / f"{event}.d/00-example.sample"
        dst_sample = dst_dir / "00-example.sample"
        if src_sample.is_file() and not dst_sample.exists() and not dst_sample.is_symlink():
            shutil.copyfile(src_sample, dst_sample)
            dst_sample.chmod(0o644)
            created.append(str(dst_sample))
    return created


def list_hooks():
    out = {}
    for event in HOOK_EVENTS:
        folder = hooks_dir(event)
        active = []
        if folder.is_dir():
            for name in sorted(os.listdir(folder)):
                if name.startswith(".") or name.endswith(".sample"):
                    continue
                p = folder / name
                if not p.is_symlink() and p.is_file() and os.access(p, os.X_OK):
                    active.append(name)
        out[event] = {"dir": str(folder), "hooks": active}
    return out
