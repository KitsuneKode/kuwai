"""kuwai-suite: the desktop suite kuwai recommends, what of it is here, and the two things it sets up.

  kuwai-suite status               the suite as JSON: [{id, name, summary, pkg, repo, installed,
                                   version, detail, actions}, ...]
  kuwai-suite set-files luciole    Luciole opens folders (xdg-mime, the .desktop checked first)
                                   and takes the current palette
  kuwai-suite sync-palettes        the current palette copied into the apps that take one

It starts nothing that stays: `pacman -Q` once and `xdg-mime query` once for
status, and every value reaches a command as its own argument. Installing is
not here: the Settings card hands an Arch package to Software Update.
"""
from __future__ import annotations

import json
import os
import shutil
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
LUCIOLE_DESKTOP = "dev.noctalia.luciole.desktop"
FOLDER_MIME = "inode/directory"

ITEMS = (
    {"id": "luciole", "name": "Luciole", "summary": "File manager, native to Wayland",
     "pkg": "luciole", "repo": "extra", "bins": ("luciole",)},
    {"id": "efibootmgr", "name": "efibootmgr", "summary": "Restart into another system from Power",
     "pkg": "efibootmgr", "repo": "core", "bins": ("efibootmgr",)},
    {"id": "hyprsunset", "name": "hyprsunset", "summary": "Night Shift and Screen Dim",
     "pkg": "hyprsunset", "repo": "extra", "bins": ("hyprsunset",)},
    {"id": "reaper", "name": "Reaper", "summary": "Screenshots, annotation and recording",
     "pkg": "reaper-studio", "repo": "suite", "bins": ("reaper-studio", "reaper", "reaper-overlay")},
    {"id": "kura", "name": "Shiori", "summary": "Finds files and what you saw",
     "pkg": "shiori", "repo": "suite", "bins": ("kura",)},
    {"id": "shuush", "name": "Shuush", "summary": "Voice dictation",
     "pkg": "voxtype", "repo": "suite", "bins": ("shuush", "voxtype"),
     "also": ("voxtype-bin", "voxtype-git")},
)
ARCH_REPOS = ("core", "extra")


def env_dir(var: str, fallback: str) -> Path:
    v = os.environ.get(var) or ""
    return Path(v) if v.startswith("/") else Path.home() / fallback


def config_home() -> Path:
    return env_dir("XDG_CONFIG_HOME", ".config")


def state_home() -> Path:
    return env_dir("XDG_STATE_HOME", ".local/state")


def data_dirs() -> list[Path]:
    dirs = [env_dir("XDG_DATA_HOME", ".local/share")]
    for d in (os.environ.get("XDG_DATA_DIRS") or "/usr/local/share:/usr/share").split(":"):
        if d.startswith("/"):
            dirs.append(Path(d))
    return dirs


def run(argv: list[str], timeout: float = 5) -> subprocess.CompletedProcess | None:
    try:
        return subprocess.run(argv, stdin=subprocess.DEVNULL, capture_output=True, text=True, timeout=timeout)
    except (OSError, subprocess.SubprocessError):
        return None


def pacman_versions(names: list[str]) -> dict[str, str]:
    if not shutil.which("pacman"):
        return {}
    r = run(["pacman", "-Q", "--", *names])
    out: dict[str, str] = {}
    for line in (r.stdout if r else "").splitlines():
        parts = line.split()
        if len(parts) == 2:
            out[parts[0]] = parts[1]
    return out


def desktop_file(name: str) -> Path | None:
    for d in data_dirs():
        p = d / "applications" / name
        if p.is_file():
            return p
    return None


def folder_handler() -> str:
    if not shutil.which("xdg-mime"):
        return ""
    r = run(["xdg-mime", "query", "default", FOLDER_MIME])
    return (r.stdout.strip().splitlines() or [""])[0] if r and r.returncode == 0 else ""


def luciole_palette() -> Path:
    return state_home() / "kuwai" / "look" / "current" / "luciole.toml"


def luciole_synced() -> bool:
    src, dst = luciole_palette(), config_home() / "luciole" / "colors.toml"
    try:
        return src.is_file() and dst.is_file() and not dst.is_symlink() and src.read_bytes() == dst.read_bytes()
    except OSError:
        return False


def item_status(item: dict, versions: dict[str, str]) -> dict:
    pkgs = (item["pkg"],) + tuple(item.get("also", ()))
    version = next((versions[p] for p in pkgs if p in versions), "")
    installed = bool(version) or any(shutil.which(b) for b in item["bins"])
    detail = version
    actions: list[str] = []
    out = {k: item[k] for k in ("id", "name", "summary", "pkg", "repo")}
    if item["id"] == "luciole" and installed:
        is_default = folder_handler() == LUCIOLE_DESKTOP
        synced = luciole_synced()
        out["default"], out["synced"] = is_default, synced
        detail = " · ".join(x for x in (version, "Opens folders" if is_default else "Not opening folders",
                                        "Colours match" if synced else "Colours out of date") if x)
        if not is_default:
            actions.append("set-default")
        actions.append("sync")
    if not installed and item["repo"] in ARCH_REPOS:
        actions.append("install")
    out.update(installed=installed, version=version, detail=detail, actions=actions)
    return out


def status() -> list[dict]:
    names: list[str] = []
    for item in ITEMS:
        names.extend((item["pkg"],) + tuple(item.get("also", ())))
    versions = pacman_versions(names)
    return [item_status(item, versions) for item in ITEMS]


def sync_palettes() -> bool:
    r = run([str(ROOT / "bin" / "kuwai-look"), "sync-apps"], timeout=20)
    return bool(r and r.returncode == 0)


def set_files(app: str) -> dict:
    if app != "luciole":
        return {"ok": False, "why": "Only Luciole can be set up here"}
    if not desktop_file(LUCIOLE_DESKTOP):
        return {"ok": False, "why": "Luciole isn't installed"}
    if not shutil.which("xdg-mime"):
        return {"ok": False, "why": "Couldn't change the file manager"}
    r = run(["xdg-mime", "default", LUCIOLE_DESKTOP, FOLDER_MIME])
    if not r or r.returncode != 0:
        return {"ok": False, "why": "Couldn't change the file manager"}
    return {"ok": True, "default": folder_handler() == LUCIOLE_DESKTOP, "synced": sync_palettes()}


def main(argv: list[str] | None = None) -> int:
    args = list(sys.argv[1:] if argv is None else argv)
    if args in (["-h"], ["--help"]):
        print(__doc__.strip())
        return 0
    if args in ([], ["status"]):
        print(json.dumps(status()))
        return 0
    if len(args) == 2 and args[0] == "set-files":
        res = set_files(args[1])
        print(json.dumps(res))
        return 0 if res["ok"] else 1
    if args == ["sync-palettes"]:
        ok = sync_palettes()
        print(json.dumps({"ok": ok}))
        return 0 if ok else 1
    print(__doc__.strip(), file=sys.stderr)
    return 2
