import re
import shutil
import subprocess
import sys
from pathlib import Path

import pytest

from lib import distro


ROOT = Path(__file__).resolve().parents[1]


@pytest.mark.parametrize("identity,family,manager,ocr", [
    ("arch", "arch", "pacman", "tesseract"),
    ("cachyos", "arch", "pacman", "tesseract"),
    ("endeavouros", "arch", "pacman", "tesseract"),
    ("manjaro", "arch", "pacman", "tesseract"),
    ("omarchy", "arch", "pacman", "tesseract"),
    ("nixos", "nixos", "nix", "nixpkgs#tesseract"),
    ("fedora", "fedora", "dnf", "tesseract"),
    ("debian", "debian", "apt", "tesseract-ocr"),
    ("ubuntu", "debian", "apt", "tesseract-ocr"),
    ("pop", "debian", "apt", "tesseract-ocr"),
])
def test_family_and_commands(tmp_path, monkeypatch, identity, family, manager, ocr):
    release = tmp_path / "os-release"
    release.write_text(f'ID="{identity.upper()}"\nID_LIKE="unrecognized"\n')
    monkeypatch.setenv("KUWAI_OS_RELEASE", str(release))
    assert distro.detect_distro() == family
    assert distro.package_manager() == manager
    assert distro.supports_pacman() == (family == "arch")
    assert distro.install_hint("tesseract").endswith(" " + ocr)
    for name in ("hyprland", "quickshell", "grim", "wl-clipboard", "python-jsonschema"):
        hint = distro.install_hint(name)
        if family == "debian" and name in ("hyprland", "quickshell"):
            assert "https://" in hint and "apt install" not in hint
            if name == "hyprland":
                assert ">= 0.57" in hint
        else:
            assert manager in hint.split()
    for pkg, repo in (("kirx", "kirx"), ("reaper-studio", "reaper"), ("shuush", "shuush"), ("shiori", "shiori"),
                      ("shiori-finder", "shiori")):
        assert distro.install_hint(pkg).endswith("https://github.com/KitsuneKode/" + repo)
    if family in ("debian", "fedora"):
        assert distro.install_hint("python-jsonschema").endswith(" python3-jsonschema")


def test_override_never_falls_back_to_host(tmp_path, monkeypatch):
    release = tmp_path / "os-release"
    monkeypatch.setenv("KUWAI_OS_RELEASE", str(release))
    assert distro.detect_distro() == "other"
    release.write_text("ID='malformed\nID_LIKE='unknown fedora'\n")
    assert distro.detect_distro() == "fedora"
    release.write_text("ID=archipelago\n")
    assert distro.detect_distro() == "other"
    with pytest.raises(ValueError):
        distro.install_hint("grim; exit")


@pytest.mark.parametrize("family", ["fedora", "debian", "nixos"])
def test_stack_reports_runtime_without_pacman(tmp_path, family):
    release = tmp_path / "os-release"
    release.write_text("ID=" + family)
    for tool in ("Hyprland", "qs"):
        path = tmp_path / tool
        path.write_text('#!/bin/sh\n[ "$1" = --version ] && echo "v1.2.3"\n')
        path.chmod(0o755)
    env = {"PATH": str(tmp_path), "HOME": str(tmp_path), "KUWAI_OS_RELEASE": str(release),
           "KUWAI_PROC": str(tmp_path), "KUWAI_SYS": str(tmp_path), "XDG_RUNTIME_DIR": str(tmp_path),
           "KUWAI_MANAGER_ENV": str(tmp_path / "empty")}
    cmd = [sys.executable, ROOT / "bin/kuwai-stack-health"]
    result = subprocess.run(cmd, env=env, capture_output=True, text=True, check=True)
    assert family in result.stdout and "skipped" in result.stdout
    assert "Hyprland: 1.2.3" in result.stdout and "qs: 1.2.3" in result.stdout
    assert not result.stderr
    log = tmp_path / "log"
    log.write_text("built against Qt 6.8 but running Qt 6.9")
    result = subprocess.run([*cmd, "--shell-log", log], env=env, capture_output=True, text=True)
    assert result.returncode == 1 and "bad\tQuickshell" in result.stdout
    (tmp_path / "module/nvidia").mkdir(parents=True)
    (tmp_path / "module/nvidia/version").write_text("620.1")
    (tmp_path / "nvidia-utils-620.2-1").mkdir()
    env["KUWAI_PACMAN_LOCAL"] = str(tmp_path)
    result = subprocess.run([*cmd, "--nvidia-only"], env=env, capture_output=True, text=True)
    assert result.returncode == 1 and "620.1 is loaded but 620.2" in result.stdout


def test_nix_outputs_and_payload():
    flake, package, module = [ROOT / name for name in ("flake.nix", "nix/package.nix", "nix/hm-module.nix")]
    for source in (flake, package, module):
        text = source.read_text()
        if shutil.which("nix-instantiate"):
            subprocess.run(["nix-instantiate", "--parse", source], check=True, capture_output=True)
        for left, right in ("{}", "[]", "()"):
            assert text.count(left) == text.count(right)
    assert {"packages", "checks", "homeManagerModules", "devShells"} <= set(re.findall(r"(\w+)\s*=", flake.read_text()))
    assert flake.read_text().count("default =") >= 3
    assert "makeWrapper" in package.read_text() and "$out/share/kuwai" in package.read_text()
    for path in ("shell", "hypr", "bin", "lib", "greeter", "contracts", "VERSION"):
        assert (ROOT / path).exists() and path in package.read_text().split()
    runtime = package.read_text().split("runtime = [")[1].split("in stdenvNoCC")[0].split()
    for name in ("nodejs", "bun", "hyprland", "tesseract", "playerctl", "brightnessctl", "cliphist", "libnotify",
                 "jq", "ripgrep", "fd", "wl-clipboard", "grim", "slurp", "ps.jsonschema"):
        assert name in runtime
    for option in ("programs.kuwai", "systemd.enable", "hyprland.enable", "kuwai/settings.json", "cfg.package"):
        assert option in module.read_text()


def test_fedora_smoke_uses_real_commands():
    workflow = (ROOT / ".github/workflows/shell-check.yml").read_text()
    job = re.split(r"\n  [\w-]+:", workflow.split("\n  fedora-smoke:", 1)[1])[0]
    for command in ("container: quay.io/fedora/fedora:latest", "python3 lib/distro.py", "bin/kuwai-stack-health",
                    "bin/kuwai-doctor --json", "bin/kuwai-suite status --json", "tests/test_distro_seam.py",
                    "tests/test_packaging.py"):
        assert command in job


@pytest.mark.parametrize("args,expected", [
    (["suite", "status"], "kuwai-suite status"),
    (["suite", "status", "--json"], "kuwai-suite status --json"),
    (["suite", "set-files", "luciole"], "kuwai-suite set-files luciole"),
    (["doctor", "--json"], "kuwai-doctor --json"),
    (["info"], "kuwai info"),
])
def test_packaged_dispatch_preserves_arguments(tmp_path, args, expected):
    tools = tmp_path / "bin"
    tools.mkdir()
    for name in ("kuwai", "kuwai-suite", "kuwai-doctor"):
        tool = tools / name
        tool.write_text('#!/bin/sh\necho "${0##*/} $*"\n')
        tool.chmod(0o755)
    package = (ROOT / "nix/package.nix").read_text()
    commands = re.findall(r"--run '([^']+)'", package)
    commands.append('exec "$KUWAI_ROOT/bin/kuwai" "$@"')
    result = subprocess.run(["/bin/sh", "-ec", "\n".join(commands), "kuwai", *args],
                            env={"KUWAI_ROOT": str(tmp_path), "PATH": str(tools)}, capture_output=True, text=True, check=True)
    assert result.stdout.strip() == expected
