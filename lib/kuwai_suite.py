"""kuwai-suite: the desktop suite kuwai recommends, what of it is here, and the two things it sets up.

  kuwai-suite status               the suite as JSON: [{id, name, summary, pkg, repo, installed,
                                   version, detail, actions}, ...]
  kuwai-suite status --json        five tools, paths, versions, capabilities and contract checks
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
import re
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
     "pkg": "shiori-finder", "repo": "suite", "bins": ("shiori", "kura")},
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
        return subprocess.run(argv, stdin=subprocess.DEVNULL, capture_output=True, text=True, errors="replace", timeout=timeout)
    except (OSError, subprocess.SubprocessError):
        return None


TOOLS = {
    "kuwai": ("kuwai",),
    "reaper": ("reaper-overlay", "reaper-studio", "reaper"),
    "kirx": ("kittymux", "kirx", "kirx-mcp"),
    "shuush": ("shuush",),
}


def version_number(text: str) -> str:
    match = re.search(
        r"(?im)^\s*(?:linked with libpipewire |[a-z][a-z0-9_-]*[ \t]+)?"
        r"(?:version[ \t]+)?v?(\d{1,6}(?:\.\d{1,6}){1,3})(?=\s|[-+,]|$)", text)
    return match[1] if match else ""


def version_banner(binary: str) -> str | None:
    result = run([binary, "--version"], timeout=2)
    if not result or result.returncode:
        return None
    return result.stdout + "\n" + result.stderr


def binary_version(binary: str) -> str:
    return version_number(version_banner(binary) or "")


def finder_banner(banner: str) -> bool:
    return bool(re.search(r"(?im)^\s*(?:usage:\s*)?(?:shiori-finder|kura)(?=[:\s]|$)", banner)
                and "go-shiori" not in banner.lower())


def finder_candidates():
    override = os.environ.get("SHIORI_BIN")
    if override and os.path.isfile(override) and os.access(override, os.X_OK):
        yield "override", os.path.abspath(override)
    for name in ("shiori", "kura"):
        local = Path.home() / ".local/bin" / name
        if local.is_file() and os.access(local, os.X_OK):
            yield name, str(local.absolute())
        path = shutil.which(name)
        if path and os.path.abspath(path) != str(local.absolute()):
            yield name, os.path.abspath(path)


def resolve_finder() -> tuple[str, str | None, str | None]:
    rejected = None
    for name, path in finder_candidates():
        if name != "shiori":
            return name, path, None
        banner = version_banner(path)
        if banner and finder_banner(banner):
            return name, path, banner
        rejected = rejected or banner
    return "", None, rejected


def finder_status() -> dict:
    name, path, banner = resolve_finder()
    if path and banner is None:
        banner = version_banner(path)
    foreign = "go-shiori" in (banner or "").lower()
    if foreign:
        path = None
    version = version_number(banner or "") if path else ""
    compatible = bool(path and (version or finder_banner(banner or "")))
    binary = "kura" if name == "kura" else "shiori"
    return {"installed": bool(path), "available": compatible, "runnable": banner is not None,
            "compatible": compatible, "path": path, "binaries": {binary: path} if path else {},
            "version": version, "capabilities": {}}


def finish_trash(path: str, op: str) -> int:
    if not os.path.isabs(path) or op not in ("forget", "trash"):
        return 2
    result = run(["gio", "trash", "--", path], timeout=30)
    if not result or result.returncode:
        return 1
    _, binary, _ = resolve_finder()
    if binary:
        try:
            subprocess.run([binary, "serve", "--stdio"], input=json.dumps({"op": op, "path": path}) + "\n",
                           text=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=5)
        except (OSError, subprocess.SubprocessError):
            return 1
    return 0


def ecosystem() -> dict:
    tools = {}
    for name, aliases in TOOLS.items():
        paths = {alias: path for alias in aliases if (path := shutil.which(alias))}
        if name == "kuwai" and not paths and os.access(ROOT / "bin/kuwai", os.X_OK):
            paths[name] = str(ROOT / "bin/kuwai")
        path = next((p for alias, p in paths.items() if alias != "kirx-mcp"), None)
        capabilities = {}
        if name == "kuwai" and path and Path(path).resolve() == ROOT / "bin/kuwai":
            try:
                version = version_number((ROOT / "VERSION").read_text())
            except (OSError, UnicodeError):
                version = ""
            runnable = bool(version)
        else:
            banner = version_banner(path) if path else None
            runnable = banner is not None
            version = version_number(banner or "")
        if name == "reaper":
            overlay = paths.get("reaper-overlay")
            help_text = run([overlay, "--help"], timeout=2) if overlay else None
            usage = help_text.stdout + "\n" + help_text.stderr if help_text and not help_text.returncode else ""
            capabilities["ocr_select"] = bool(re.search(r"(?<![\w-])--ocr-select(?![\w-])", usage))
        compatible = bool(version) and (name != "reaper" or capabilities["ocr_select"])
        tools[name] = {"installed": bool(paths), "available": runnable, "path": path, "binaries": paths,
                       "runnable": runnable, "compatible": compatible,
                       "version": version, "capabilities": capabilities}
    tools["shiori"] = tools["kura"] = finder_status()
    return tools


def reject_constant(value):
    raise ValueError("Invalid JSON number")


CONTRACTS = ("actions", "agent-cost", "desk", "palette", "plan", "result", "session")


def contract_status() -> dict:
    directory = ROOT / "contracts"
    files = {f"{name}.v1.schema.json": False for name in CONTRACTS}
    try:
        from jsonschema import Draft202012Validator, SchemaError, ValidationError
        from referencing import Registry, Resource
        from referencing.exceptions import Unresolvable
    except ImportError:
        return {"ok": False, "files": files, "error": "Install jsonschema with Draft 2020-12 and referencing support"}

    def load(path):
        return json.loads(path.read_text(encoding="utf-8"), parse_constant=reject_constant)

    registry = Registry()
    schemas = {}
    for name in files:
        try:
            schema = load(directory / name)
            if not isinstance(schema, dict) or schema.get("$schema") != Draft202012Validator.META_SCHEMA["$id"]:
                continue
            if schema.get("$id") != "https://kuwai.kitsunekode.in/contracts/" + name:
                continue
            Draft202012Validator.check_schema(schema)
            registry = registry.with_resource(schema["$id"], Resource.from_contents(schema))
            schemas[name] = schema
        except (OSError, ValueError, RecursionError, SchemaError):
            continue
    for name, schema in schemas.items():
        try:
            validator = Draft202012Validator(schema, registry=registry)
            validator.validate(load(directory / "fixtures" / name.replace(".schema.json", ".json")))
            files[name] = True
        except (OSError, ValueError, RecursionError, ValidationError, Unresolvable):
            continue
    return {"ok": all(files.values()), "files": files}


def pacman_versions(names: list[str]) -> dict[str, str]:
    if not shutil.which("pacman"):
        return {}
    r = run(["pacman", "-Q", "--", *names])
    out: dict[str, str] = {}
    for line in (r.stdout if r else "").splitlines():
        parts = line.split()
        if len(parts) == 2 and parts[0] in names and re.fullmatch(r"[0-9][a-zA-Z0-9.:+_~-]*", parts[1]):
            out[parts[0]] = parts[1]
    return out


def desktop_file(name: str) -> Path | None:
    for d in data_dirs():
        p = d / "applications" / name
        if p.is_file():
            return p
    return None


def default_handler(mime: str) -> str:
    if not shutil.which("xdg-mime"):
        return ""
    r = run(["xdg-mime", "query", "default", mime])
    return (r.stdout.strip().splitlines() or [""])[0] if r and r.returncode == 0 else ""


def folder_handler() -> str:
    return default_handler(FOLDER_MIME)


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
    installed = bool(version) or (bool(resolve_finder()[1]) if item["id"] == "kura"
                                  else any(shutil.which(b) for b in item["bins"]))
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
    if len(args) == 3 and args[0] == "finish-trash":
        return finish_trash(args[1], args[2])
    if args in (["serve-shiori"], ["has-shiori"]):
        _, path, _ = resolve_finder()
        if not path:
            return 127
        if args == ["serve-shiori"]:
            os.execv(path, [path, "serve", "--stdio"])
        return 0
    if args == ["status", "--json"]:
        contracts = contract_status()
        print(json.dumps({"tools": ecosystem(), "contracts": contracts}))
        return 0 if contracts["ok"] else 1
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
