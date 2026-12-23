import importlib.machinery
import importlib.util
import os
import signal
import sys
from pathlib import Path
from types import SimpleNamespace

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "lib"))
import kuwai_stale_apps as stale


def load_update_module():
    loader = importlib.machinery.SourceFileLoader("kuwai_update_space_test", str(ROOT / "bin/kuwai-update"))
    spec = importlib.util.spec_from_loader("kuwai_update_space_test", loader)
    mod = importlib.util.module_from_spec(spec)
    loader.exec_module(mod)
    return mod


def test_stale_apps_groups_processes_and_skips_protected_and_tmp(tmp_path):
    apps = tmp_path / "apps"
    apps.mkdir()
    (apps / "firefox.desktop").write_text(
        "[Desktop Entry]\nType=Application\nName=Firefox\nExec=/usr/lib/firefox/firefox %u\n",
        encoding="utf-8",
    )
    (apps / "discord.desktop").write_text(
        "[Desktop Entry]\nType=Application\nName=Discord\nExec=/opt/discord/Discord\nStartupWMClass=discord\n",
        encoding="utf-8",
    )

    proc = tmp_path / "proc"
    for pid, exe, comm, maps in (
        ("101", "/usr/lib/firefox/firefox (deleted)", "firefox", ""),
        ("102", "/usr/lib/firefox/firefox", "Web Content", "7f00 r-xp 00 00:00 1 /usr/lib/firefox/libxul.so (deleted)\n"),
        ("103", "/opt/discord/Discord", "Discord", "7f00 r-xp 00 00:00 1 /opt/discord/libffmpeg.so (deleted)\n"),
        ("104", "/usr/bin/Hyprland (deleted)", "Hyprland", ""),
        ("105", "/usr/lib/firefox/firefox", "firefox", "7f00 rw-s 00 00:00 1 /tmp/cache (deleted)\n"),
    ):
        d = proc / pid
        d.mkdir(parents=True)
        os.symlink(exe, d / "exe")
        (d / "comm").write_text(comm + "\n", encoding="utf-8")
        (d / "maps").write_text(maps, encoding="utf-8")

    found = stale.stale_running_apps(proc_root=proc, app_dirs=[apps], uid=os.getuid())
    assert found == [
        {"name": "Discord", "appId": "discord", "pids": [103]},
        {"name": "Firefox", "appId": "firefox", "pids": [101, 102]},
    ]


def test_stop_user_pids_signals_only_unprotected_user_processes(tmp_path):
    proc = tmp_path / "proc"
    for pid, comm in (("2001", "firefox"), ("2002", "Hyprland")):
        d = proc / pid
        d.mkdir(parents=True)
        (d / "comm").write_text(comm + "\n", encoding="utf-8")

    killed = []
    signalled = stale.stop_user_pids(
        ["2001", "2002", "not-a-pid", "-5", str(os.getpid())],
        proc_root=proc,
        uid=os.getuid(),
        kill_fn=lambda pid, sig: killed.append((pid, sig)),
        wait_s=0.0,
    )
    assert signalled == [2001]
    assert killed == [(2001, signal.SIGTERM)]


def test_check_disk_space_checks_pacman_cache_and_boot(monkeypatch):
    mod = load_update_module()
    monkeypatch.setattr(mod.os.path, "isdir", lambda p: True)
    monkeypatch.setattr(mod.os.path, "exists", lambda p: True)
    monkeypatch.setattr(
        mod.os,
        "statvfs",
        lambda p: SimpleNamespace(f_bavail=50 * 10**6 if p == "/boot" else 10**10, f_frsize=1),
    )
    err = mod.check_disk_space(want_repo=True, need_space=True)
    assert "150 MB free at /boot" in err

    monkeypatch.setattr(
        mod.os,
        "statvfs",
        lambda p: SimpleNamespace(f_bavail=10**9 if p == mod.PACMAN_CACHE else 10**10, f_frsize=1),
    )
    err2 = mod.check_disk_space(want_repo=True, need_space=True)
    assert "Less than 3 GB free" in err2 and mod.PACMAN_CACHE in err2

    monkeypatch.setattr(mod.os, "statvfs", lambda p: SimpleNamespace(f_bavail=10**10, f_frsize=1))
    assert mod.check_disk_space(want_repo=True, need_space=True) == ""
