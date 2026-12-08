"""kuwai-suite: the suite's status read from pacman, PATH and xdg-mime; Luciole set up only through its checked .desktop, as one argument; installs left to Software Update."""
import json
import os
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SUITE = ROOT / "bin" / "kuwai-suite"


def fake(path: Path, body: str) -> None:
    path.write_text("#!/bin/sh\n" + body)
    path.chmod(0o755)


def world(tmp_path: Path, pacman: str = "", bins: tuple = ()) -> tuple[dict, Path]:
    fb = tmp_path / "bin"
    fb.mkdir()
    (fb / "python3").symlink_to(sys.executable)
    log, mime = tmp_path / "mime.log", tmp_path / "mime.state"
    fake(fb / "pacman", "".join(f'case " $* " in *" {line.split()[0]} "*) printf "%s\\n" "{line}";; esac\n'
                                for line in pacman.splitlines() if line.strip()) + "exit 1\n")
    fake(fb / "xdg-mime", f"""printf '%s|' "$@" >> '{log}'; printf '\\n' >> '{log}'
if [ "$1" = query ]; then [ -f '{mime}' ] && read -r l < '{mime}' && printf '%s\\n' "$l"; exit 0; fi
if [ "$1" = default ]; then printf '%s\\n' "$2" > '{mime}'; exit 0; fi
exit 1
""")
    for b in bins:
        fake(fb / b, "exit 0\n")
    for d in ("cfg", "state", "data", "share", "run", "home"):
        (tmp_path / d).mkdir()
    env = {
        "PATH": str(fb),
        "HOME": str(tmp_path / "home"),
        "XDG_CONFIG_HOME": str(tmp_path / "cfg"),
        "XDG_STATE_HOME": str(tmp_path / "state"),
        "XDG_DATA_HOME": str(tmp_path / "data"),
        "XDG_DATA_DIRS": str(tmp_path / "share"),
        "XDG_RUNTIME_DIR": str(tmp_path / "run"),
    }
    return env, log


def suite(env: dict, *args: str) -> subprocess.CompletedProcess:
    return subprocess.run([sys.executable, str(SUITE), *args], env=env, capture_output=True, text=True, timeout=30)


def by_id(r: subprocess.CompletedProcess) -> dict:
    assert r.returncode == 0, r.stderr
    return {i["id"]: i for i in json.loads(r.stdout)}


def test_nothing_installed_offers_install_only_for_arch_packages(tmp_path):
    env, log = world(tmp_path)
    items = by_id(suite(env, "status"))
    assert list(items) == ["luciole", "efibootmgr", "hyprsunset", "reaper", "kura", "shuush"]
    for i in items.values():
        assert i["installed"] is False and i["version"] == ""
        assert {"id", "name", "summary", "pkg", "repo", "installed", "version", "detail", "actions"} <= set(i)
    assert {k for k, i in items.items() if i["actions"] == ["install"]} == {"luciole", "efibootmgr", "hyprsunset"}
    assert items["reaper"]["actions"] == [] and items["kura"]["actions"] == [] and items["shuush"]["actions"] == []
    assert not log.exists(), "status reads xdg-mime only for an installed Luciole"


def test_installed_reads_pacman_and_path(tmp_path):
    env, _ = world(tmp_path, pacman="luciole 1.0.0-2\nvoxtype-bin 1.3.2-1\nefibootmgr 18-4", bins=("kura", "reaper-overlay"))
    items = by_id(suite(env, "status"))
    assert items["luciole"]["installed"] and items["luciole"]["version"] == "1.0.0-2"
    assert items["luciole"]["default"] is False and items["luciole"]["synced"] is False
    assert items["luciole"]["actions"] == ["set-default", "sync"]
    assert items["efibootmgr"]["installed"] and items["efibootmgr"]["actions"] == []
    assert items["hyprsunset"]["installed"] is False and items["hyprsunset"]["actions"] == ["install"]
    assert items["shuush"]["installed"] and items["shuush"]["version"] == "1.3.2-1"
    assert items["kura"]["installed"] and items["reaper"]["installed"]


def test_set_files_refuses_without_the_desktop_file(tmp_path):
    env, log = world(tmp_path, pacman="luciole 1.0.0-2")
    r = suite(env, "set-files", "luciole")
    assert r.returncode == 1 and json.loads(r.stdout)["ok"] is False
    assert not log.exists()


def test_set_files_only_names_luciole(tmp_path):
    env, log = world(tmp_path, pacman="luciole 1.0.0-2")
    (tmp_path / "share" / "applications").mkdir()
    (tmp_path / "share" / "applications" / "dev.noctalia.luciole.desktop").write_text("[Desktop Entry]\n")
    for bad in ("nautilus", "luciole; touch /tmp/x", "-luciole"):
        r = suite(env, "set-files", bad)
        assert r.returncode == 1 and json.loads(r.stdout)["ok"] is False
    assert suite(env, "set-files").returncode == 2
    assert suite(env, "set-files", "luciole", "extra").returncode == 2
    assert not log.exists()


def test_set_files_makes_luciole_open_folders_and_syncs_its_colours(tmp_path):
    env, log = world(tmp_path, pacman="luciole 1.0.0-2")
    (tmp_path / "share" / "applications").mkdir()
    (tmp_path / "share" / "applications" / "dev.noctalia.luciole.desktop").write_text("[Desktop Entry]\n")
    palette = tmp_path / "state" / "kuwai" / "look" / "current"
    palette.mkdir(parents=True)
    (palette / "luciole.toml").write_text('[colors]\nprimary = "#336699"\n')
    (tmp_path / "cfg" / "luciole").mkdir()
    r = suite(env, "set-files", "luciole")
    assert r.returncode == 0, r.stderr + r.stdout
    res = json.loads(r.stdout)
    assert res == {"ok": True, "default": True, "synced": True}
    calls = log.read_text().splitlines()
    assert "default|dev.noctalia.luciole.desktop|inode/directory|" in calls
    assert (tmp_path / "cfg" / "luciole" / "colors.toml").read_text() == (palette / "luciole.toml").read_text()
    luciole = by_id(suite(env, "status"))["luciole"]
    assert luciole["default"] and luciole["synced"] and luciole["actions"] == ["sync"]


def test_sync_palettes_runs_kuwai_look(tmp_path):
    env, _ = world(tmp_path)
    palette = tmp_path / "state" / "kuwai" / "look" / "current"
    palette.mkdir(parents=True)
    (palette / "luciole.toml").write_text('[colors]\nprimary = "#112233"\n')
    (tmp_path / "cfg" / "luciole").mkdir()
    r = suite(env, "sync-palettes")
    assert r.returncode == 0 and json.loads(r.stdout) == {"ok": True}
    assert (tmp_path / "cfg" / "luciole" / "colors.toml").read_text() == (palette / "luciole.toml").read_text()


def test_unknown_command_prints_usage(tmp_path):
    env, _ = world(tmp_path)
    r = suite(env, "install", "luciole")
    assert r.returncode == 2 and "kuwai-suite" in r.stderr
    assert os.access(SUITE, os.X_OK)
