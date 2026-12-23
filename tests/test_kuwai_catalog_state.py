import json
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
PROBE = ROOT / "bin/kuwai-catalog-state"


def test_catalog_state_reads_fake_pacman_local_and_flags(tmp_path):
    home = tmp_path / "home"
    cfg = home / ".config"
    state = home / ".local/state"
    sysroot = tmp_path / "sysroot"
    stub_bin = tmp_path / "bin"
    for d in (cfg / "kuwai", state / "kuwai", sysroot / "var/lib/pacman/local/firefox-130.0-1",
              sysroot / "var/lib/pacman/local/docker-27.0-1", sysroot / "etc",
              sysroot / "usr/local/lib/kuwai/current", sysroot / "var/lib/kuwai-greeter", stub_bin):
        d.mkdir(parents=True, exist_ok=True)
    (sysroot / "etc/pacman.conf").write_text("[extra]\n[multilib]\n", encoding="utf-8")
    (sysroot / "var/lib/kuwai-greeter/manifest.json").write_text("{}", encoding="utf-8")
    (cfg / "kuwai/collect.conf").write_text("feeds=on\n", encoding="utf-8")
    (state / "kuwai/wallpaper").write_text("", encoding="utf-8")
    (sysroot / "usr/local/lib/kuwai/kuwai-update-root").write_text("", encoding="utf-8")
    for name in ("pacman", "paru", "claude"):
        p = stub_bin / name
        p.write_text("#!/bin/sh\nexit 0\n", encoding="utf-8")
        p.chmod(0o755)

    env = {
        "PATH": f"{stub_bin}:/usr/bin:/bin",
        "HOME": str(home),
        "XDG_CONFIG_HOME": str(cfg),
        "XDG_STATE_HOME": str(state),
        "KUWAI_SYSROOT": str(sysroot),
    }
    r = subprocess.run([sys.executable, str(PROBE)], env=env, capture_output=True, text=True, check=True, timeout=10)
    data = json.loads(r.stdout)
    assert data["pacman"] is True
    assert data["aur"] is True
    assert data["multilib"] is True
    assert data["release"] is True
    assert "firefox" in data["pkgs"] and "docker" in data["pkgs"]
    assert "zed" not in data["pkgs"]
    assert data["bins"]["claude"] is True
    assert data["flags"]["greeter"] is True
    assert data["flags"]["feeds"] is True
    assert data["flags"]["wallpaper"] is True
    assert data["flags"]["updateHelper"] is True
    assert data["flags"]["tuning"] is False
