import os
import re
import shlex
from pathlib import Path


FAMILIES = {
    "arch": ("arch", "cachyos", "endeavouros", "manjaro"),
    "nixos": ("nixos",),
    "fedora": ("fedora",),
    "debian": ("debian", "ubuntu", "pop"),
}
INSTALL = {
    "arch": "sudo pacman -S --needed",
    "nixos": "nix profile install",
    "fedora": "sudo dnf install",
    "debian": "sudo apt install",
}
COMPANIONS = {"reaper-studio": "reaper", "reaper-overlay": "reaper", "kirx": "kirx", "kirx-mcp": "kirx",
              "shuush": "shuush", "shiori-finder": "shiori", "shiori": "shiori", "kura": "shiori"}
PACKAGES = {
    "nixos": {"python-jsonschema": "python3Packages.jsonschema"},
    "debian": {"python-jsonschema": "python3-jsonschema", "tesseract": "tesseract-ocr",
               "libnotify": "libnotify-bin"},
    "fedora": {"python-jsonschema": "python3-jsonschema"},
}


def platform(release: dict[str, str]) -> str:
    return release.get("ID", "").lower()


def detect_distro() -> str:
    path = Path(os.environ.get("KUWAI_OS_RELEASE", "/etc/os-release"))
    try:
        lines = path.read_text(encoding="utf-8").splitlines()
    except (OSError, UnicodeError):
        return "other"
    release = {}
    for line in lines:
        key, sep, value = line.partition("=")
        if sep and key.strip() in ("ID", "ID_LIKE"):
            try:
                release[key.strip()] = " ".join(shlex.split(value, comments=True))
            except ValueError:
                continue
    if platform(release) == "omarchy":
        return "arch"
    for name in [platform(release), *release.get("ID_LIKE", "").lower().split()]:
        for family, aliases in FAMILIES.items():
            if name in aliases:
                return family
    return "other"


def package_manager() -> str:
    return {"arch": "pacman", "nixos": "nix", "fedora": "dnf", "debian": "apt"}.get(detect_distro(), "unknown")


def supports_pacman() -> bool:
    return detect_distro() == "arch"


def install_hint(pkg: str) -> str:
    if not re.fullmatch(r"[a-zA-Z0-9][a-zA-Z0-9.+_-]*", pkg):
        raise ValueError("Invalid package name")
    if pkg in COMPANIONS:
        return f"Follow the upstream installation guide at https://github.com/KitsuneKode/{COMPANIONS[pkg]}"
    family = detect_distro()
    if family == "debian":
        if pkg == "hyprland":
            return "Build Hyprland >= 0.57 using https://wiki.hypr.land/Getting-Started/Installation/"
        if pkg == "quickshell":
            return "Follow the installation guide at https://quickshell.org/docs/guide/install-setup/"
    name = PACKAGES.get(family, {}).get(pkg, pkg)
    if family == "nixos":
        name = "nixpkgs#" + name
    if family not in INSTALL:
        return f"Install {name} with your distribution's package manager"
    return f"{INSTALL[family]} {name}"


if __name__ == "__main__":
    print(detect_distro())
