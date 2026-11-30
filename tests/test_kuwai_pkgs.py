import importlib.machinery
import importlib.util
import json
import os
import subprocess
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parent.parent


def module():
    loader = importlib.machinery.SourceFileLoader("pkgs_fixture", str(ROOT / "bin/kuwai-pkgs"))
    spec = importlib.util.spec_from_loader("pkgs_fixture", loader)
    m = importlib.util.module_from_spec(spec)
    loader.exec_module(m)
    return m


def test_search_reads_pacman_and_marks_installed(monkeypatch):
    m = module()
    out = {("pacman", "-Qq"): "ripgrep\n",
           ("pacman", "-Ss", "--", "rip"): "extra/ripgrep 14.1-1 [installed]\n    Fast grep\nextra/ripgrep-all 0.10-1\n    rg in pdfs\n"}
    monkeypatch.setattr(m, "run", lambda cmd, timeout=6: out.get(tuple(cmd), ""))
    monkeypatch.setattr(m, "aur_search", lambda q, have: [{"name": "ripgrep-git", "repo": "aur", "version": "1", "desc": "", "installed": False, "aur": True},
                                                          {"name": "ripgrep", "repo": "aur", "version": "1", "desc": "", "installed": True, "aur": True}])
    rows = m.search("rip")
    assert [(r["name"], r["repo"], r["installed"]) for r in rows] == [("ripgrep", "extra", True), ("ripgrep-all", "extra", False), ("ripgrep-git", "aur", False)]
    assert m.search("x") == [] and m.search("a;b") == []


@pytest.fixture
def job(tmp_path, monkeypatch):
    m = module()
    log = tmp_path / "argv.jsonl"
    fake = tmp_path / "kuwai-update"
    fake.write_text(f"#!/usr/bin/python3\nimport json,sys\nopen({str(log)!r},'a').write(json.dumps(sys.argv[1:])+'\\n')\n"
                    "print(json.dumps({'started': True}))\n")
    fake.chmod(0o755)
    monkeypatch.setattr(m, "UPDATE", str(fake))
    monkeypatch.setenv("XDG_STATE_HOME", str(tmp_path / "state"))
    m.started = lambda: [json.loads(line) for line in log.read_text().splitlines()] if log.exists() else []
    return m


def test_an_arch_package_installs_through_the_update_job(job, monkeypatch, capsys):
    monkeypatch.setattr(job, "run", lambda cmd, timeout=6: "Repository : extra\nName : ripgrep\n" if cmd[:2] == ["pacman", "-Si"] else "")
    assert job.main(["install", "ripgrep"]) == 0
    assert json.loads(capsys.readouterr().out) == {"ok": True, "started": True}
    assert job.main(["remove", "ripgrep"]) == 0
    assert job.started() == [["start", "--add", "ripgrep"], ["start", "--remove", "ripgrep"]]


def test_an_aur_package_is_never_installed_unread(job, monkeypatch, capsys):
    monkeypatch.setattr(job, "run", lambda cmd, timeout=6: "")
    assert job.main(["install", "antigravity"]) == 1
    assert json.loads(capsys.readouterr().out)["review"] is True and job.started() == []
    (job_state := Path(job.os.environ["XDG_STATE_HOME"]) / "kuwai").mkdir(parents=True)
    (job_state / "aur-approved.json").write_text(json.dumps({"antigravity": "a" * 40}))
    assert job.main(["install", "antigravity"]) == 0
    assert job.started() == [["start", "--aur", "antigravity"]]


@pytest.mark.parametrize("argv", [["remove", "x;rm -rf ~"], ["install", "-Syu"], ["install", "ripgrep", "--noconfirm"],
                                  ["repo", "add", "--flatpak", "flathub", "http://dl.flathub.org/repo/flathub.flatpakrepo"],
                                  ["repo", "add", "--flatpak", "-x", "https://dl.flathub.org/repo/flathub.flatpakrepo"],
                                  ["repo", "add", "only-two", "https://x.example/"]])
def test_anything_else_is_refused_before_it_starts(job, monkeypatch, argv):
    ran = []
    monkeypatch.setattr(job.subprocess, "run", lambda *a, **kw: ran.append(a) or pytest.fail("ran something"))
    assert job.main(argv) == 2 and ran == []


def test_a_signed_repository_is_added_by_the_update_job(job, capsys):
    key = "C" * 40
    assert job.main(["repo", "add", "cider", "https://repo.example.org/$arch", key]) == 0
    assert job.started() == [["start", "--repo-add", "cider", "https://repo.example.org/$arch", key]]


def test_info_says_where_it_comes_from_and_what_kuwai_holds(job, monkeypatch):
    monkeypatch.setattr(job, "run", lambda cmd, timeout=6: "antigravity 2.35.1-1\n" if cmd == ["pacman", "-Q", "--", "antigravity"] else "")
    monkeypatch.setattr(job, "aur_info", lambda name: {"Name": name, "Version": "2.36.0-1", "Maintainer": "AlphaLynx", "NumVotes": 29})
    (Path(job.os.environ["XDG_STATE_HOME"]) / "kuwai").mkdir(parents=True)
    (Path(job.os.environ["XDG_STATE_HOME"]) / "kuwai" / "aur-trusted.json").write_text(json.dumps(["antigravity"]))
    i = job.info("antigravity")
    assert (i["source"], i["installed"], i["version"], i["trusted"], i["reviewed"]) == ("aur", "2.35.1-1", "2.36.0-1", True, "")
    monkeypatch.setattr(job, "aur_info", lambda name: None)
    assert job.info("nope")["found"] is False


QEI = """Name            : zsh
Version         : 5.9.1-1
Description     : A very advanced and programmable command interpreter (shell) for UNIX
Architecture    : x86_64
URL             : https://www.zsh.org/
Licenses        : custom
Depends On      : pcre2  libcap  gdbm>=1.20
Required By     : None
Installed Size  : 8.00 MiB
Install Date    : Tuesday 10 November 2026 07:37:56 PM
Install Reason  : Explicitly installed

Name            : paru
Version         : 2.1.0-1
Description     : Feature packed AUR helper
URL             : None
Licenses        : GPL-3.0-or-later
Depends On      : git  pacman
Optional Deps   : bat: colored pkgbuild printing
                  devtools: build in chroot
Required By     : kuwai-meta
Installed Size  : 9.50 MiB
Install Date    : Monday 09 November 2026 10:00:00 AM

Name            : -Rf
Version         : 1-1
"""


def test_your_packages_with_details_and_holds(monkeypatch, tmp_path):
    m = module()
    out = {("pacman", "-Qei"): QEI, ("pacman", "-Qqm"): "paru\n"}
    monkeypatch.setattr(m, "run", lambda cmd, timeout=6: out.get(tuple(cmd), ""))
    (tmp_path / "kuwai").mkdir()
    (tmp_path / "kuwai" / "held.json").write_text(json.dumps({"zsh": {"version": "5.9.1-1", "at": 1}}))
    monkeypatch.setenv("XDG_STATE_HOME", str(tmp_path))
    rows = {r["name"]: r for r in m.installed_list()}
    assert sorted(rows) == ["paru", "zsh"], "a name that isn't a package name is never listed"
    z, p = rows["zsh"], rows["paru"]
    assert z["size"] == 8 * 1024 * 1024 and z["depends"] == ["pcre2", "libcap", "gdbm"] and z["requiredBy"] == []
    assert z["held"] is True and z["heldAt"] == "5.9.1-1" and z["aur"] is False and z["url"] == "https://www.zsh.org/"
    assert p["aur"] is True and p["held"] is False and p["url"] == "" and p["requiredBy"] == ["kuwai-meta"]
