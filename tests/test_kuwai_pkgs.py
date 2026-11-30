import importlib.machinery
import importlib.util
import json
import os
import subprocess
from pathlib import Path
from types import SimpleNamespace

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


def test_one_search_answers_source_by_source(monkeypatch, capsys):
    m = module()
    out = {("pacman", "-Qq"): "ripgrep\n",
           ("pacman", "-Ss", "--", "rip"): "extra/ripgrep 14.1-1 [installed]\n    Fast grep\n",
           ("pacman", "-Si", "--", "ripgrep"): "Name            : ripgrep\nInstalled Size  : 4.50 MiB\n",
           ("flatpak", "list", "--app", "--columns=application"): "org.example.Ripper\n",
           ("flatpak", "search", "--columns=application,name,description,version,remotes", "--", "rip"):
               "org.example.Ripper\tRipper\tRips things\t2.0\tflathub\nnot an id\tx\ty\tz\tflathub\n"}
    monkeypatch.setattr(m, "run", lambda cmd, timeout=6: out.get(tuple(cmd), ""))
    monkeypatch.setattr(m.shutil, "which", lambda n: "/usr/bin/" + n)
    monkeypatch.setattr(m, "aur_search", lambda q, have: [{"name": "ripgrep-git", "repo": "aur", "version": "1", "desc": "", "installed": False,
                                                           "aur": True, "source": "aur", "votes": 12}])
    assert m.main(["search", "--stream", "rip"]) == 0
    lines = [json.loads(x) for x in capsys.readouterr().out.splitlines()]
    assert lines[-1] == {"done": True, "count": 3}
    by = {x["source"]: x["rows"] for x in lines[:-1]}
    assert set(by) == {"repo", "aur", "flatpak"}, "each source arrives on its own line"
    assert by["repo"][0]["size"] == int(4.5 * 1024 ** 2) and by["repo"][0]["installed"] is True
    assert by["aur"][0]["votes"] == 12
    assert by["flatpak"] == [{"name": "Ripper", "id": "org.example.Ripper", "repo": "flathub", "version": "2.0", "desc": "Rips things",
                              "installed": True, "aur": False, "flatpak": True, "source": "flatpak"}]


def test_a_flatpak_app_installs_and_goes_through_the_update_job(job, capsys):
    assert job.main(["install", "org.example.App", "--flatpak"]) == 0
    assert job.main(["install", "org.example.App", "--flatpak", "--from", "kde"]) == 0
    assert job.main(["remove", "org.example.App", "--flatpak"]) == 0
    assert job.started() == [["start", "--flatpak-add", "flathub:org.example.App"], ["start", "--flatpak-add", "kde:org.example.App"],
                             ["start", "--flatpak-remove", "org.example.App"]]
    assert job.main(["install", "not-an-app-id", "--flatpak"]) == 2
    assert job.main(["install", "org.example.App", "--flatpak", "--from", "../x"]) == 2


def test_the_terminal_reads_each_aur_dependency_before_the_package(job, monkeypatch, capsys):
    reviews = {"app": {"head": "a" * 40, "files": [], "flags": [], "aurDeps": [{"dep": "aur-lib", "pkg": "aur-lib", "trusted": False}]},
               "aur-lib": {"head": "b" * 40, "files": [], "flags": [], "aurDeps": []}}
    asked, approved = [], []

    def run(cmd, **kw):
        if cmd[1] == "review":
            asked.append(cmd[2])
            return SimpleNamespace(returncode=0, stdout=json.dumps(reviews[cmd[2]]), stderr="")
        if cmd[1] == "approve":
            approved.append(cmd[2:])
            return SimpleNamespace(returncode=0, stdout="", stderr="")
        return SimpleNamespace(returncode=0, stdout=json.dumps({"started": True}), stderr="")
    monkeypatch.setattr(job.subprocess, "run", run)
    monkeypatch.setattr(job, "ask", lambda q: "y")
    assert job.review_here("app") is True
    assert asked == ["app", "aur-lib"] and approved == [["aur-lib", "b" * 40], ["app", "a" * 40]], "the dependency is read and approved first"
    monkeypatch.setattr(job, "ask", lambda q: "n")
    asked.clear()
    approved.clear()
    assert job.review_here("app") is False and approved == []
