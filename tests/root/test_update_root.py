"""bin/kuwai-update-root: hostile requests are refused before anything is touched.

Runs without root: every case here must raise ValueError in validation, so
no file is read, changed or removed.
"""
import importlib.machinery
import importlib.util
import io
import json
import os
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[2]


@pytest.fixture(scope="module")
def ur():
    loader = importlib.machinery.SourceFileLoader("kuwai_update_root", str(ROOT / "bin" / "kuwai-update-root"))
    spec = importlib.util.spec_from_loader("kuwai_update_root", loader)
    mod = importlib.util.module_from_spec(spec)
    loader.exec_module(mod)
    return mod


@pytest.mark.parametrize("item", [
    {"path": "/etc/pacman.conf", "action": "delete"},          # unknown action
    {"path": "/etc/pacman.conf", "action": None},
    {"path": "etc/pacman.conf", "action": "keep"},             # relative
    {"path": "/home/x/.bashrc", "action": "take"},             # outside /etc
    {"path": "/etc/../root/.ssh/authorized_keys", "action": "take"},
    {"path": "/etc/./pacman.conf", "action": "take"},
    {"path": "/etc//pacman.conf", "action": "take"},
    {"path": "/etc/pacman.conf\0x", "action": "take"},
    {"path": ["/etc/pacman.conf"], "action": "take"},          # not a string
    {"path": 42, "action": "keep"},
    {"path": "/etc/kuwai-no-such-file-for-tests", "action": "keep"},   # no .pacnew
])
def test_pacnew_refuses(ur, item):
    with pytest.raises((ValueError, FileNotFoundError)):
        ur.pacnew_one(item.get("path"), item.get("action"))


def test_pacnew_needs_items(ur):
    for req in ({}, {"items": []}, {"items": "nope"}):
        with pytest.raises(ValueError):
            ur.pacnew(req)


@pytest.fixture
def etc(ur, tmp_path, monkeypatch):
    """A stand-in /etc (resolved, so its own path has no link in it)."""
    d = tmp_path.resolve() / "etc"
    d.mkdir(mode=0o755)
    monkeypatch.setattr(ur, "ETC", str(d) + "/")
    monkeypatch.setattr(ur, "ROOT_UID", os.getuid())
    elsewhere = tmp_path.resolve() / "elsewhere"
    elsewhere.mkdir()
    (elsewhere / "shadow").write_text("target")
    (elsewhere / "shadow.pacnew").write_text("planted")
    return d, elsewhere


@pytest.mark.parametrize("plant", ["pacnew", "parent"])
def test_pacnew_refuses_a_symlink_in_the_way(ur, etc, plant):
    d, elsewhere = etc
    if plant == "pacnew":                                     # X.pacnew is a link to another file
        (d / "app.conf").write_text("yours")
        (d / "app.conf.pacnew").symlink_to(elsewhere / "shadow.pacnew")
        path = d / "app.conf"
    else:                                                     # a folder on the way is a link
        (d / "linked").symlink_to(elsewhere, target_is_directory=True)
        path = d / "linked" / "shadow"
    with pytest.raises(ValueError, match="symlink in the way"):
        ur.pacnew_one(str(path), "take")
    assert (elsewhere / "shadow").read_text() == "target"
    assert (elsewhere / "shadow.pacnew").read_text() == "planted"


def test_pacnew_refuses_a_linked_target(ur, etc):
    d, elsewhere = etc
    (d / "app.conf").symlink_to(elsewhere / "shadow")
    (d / "app.conf.pacnew").write_text("new default")
    with pytest.raises(ValueError, match="not a regular file"):
        ur.pacnew_one(str(d / "app.conf"), "take")
    assert (elsewhere / "shadow").read_text() == "target"


def test_pacnew_batch_reports_each_file_and_backs_up_uniquely(ur, etc, monkeypatch, tmp_path):
    d, _ = etc
    saved = tmp_path / "backups"
    saved.mkdir(mode=0o700)
    monkeypatch.setattr(ur, "backup_dir", lambda: str(saved))
    said = []
    monkeypatch.setattr(ur, "say", lambda **m: said.append(m))
    for name in ("a.conf", "b.conf"):
        (d / name).write_text("yours " + name)
        (d / (name + ".pacnew")).write_text("new " + name)
    rc = ur.pacnew({"items": [{"path": str(d / "a.conf"), "action": "take"},
                              {"path": str(d / "missing.conf"), "action": "keep"},
                              {"path": str(d / "b.conf"), "action": "take"}]})
    assert rc == 1
    items = [m["item"] for m in said if "item" in m]
    assert [i["ok"] for i in items] == [True, False, True], "one refusal doesn't stop the rest"
    assert (d / "a.conf").read_text() == "new a.conf" and (d / "b.conf").read_text() == "new b.conf"
    copies = sorted(p.read_text() for p in saved.iterdir())
    assert copies == ["yours a.conf", "yours b.conf"]
    assert all(p.stat().st_mode & 0o777 == 0o600 for p in saved.iterdir())
    (d / "a.conf.pacnew").write_text("newer")
    assert ur.pacnew({"items": [{"path": str(d / "a.conf"), "action": "take"}]}) == 0
    assert len(list(saved.iterdir())) == 3, "a second take never overwrites the first backup"


@pytest.mark.parametrize("loose", ["app.conf.pacnew", "app.d"])
def test_pacnew_refuses_what_others_can_change(ur, etc, loose):
    d, _ = etc
    folder = d / "app.d"
    folder.mkdir()
    for base in (d, folder):
        (base / "app.conf").write_text("yours")
        (base / "app.conf.pacnew").write_text("planted")
    (d / loose).chmod(0o775 if loose == "app.d" else 0o664)
    path = (folder if loose == "app.d" else d) / "app.conf"
    for action in ("take", "keep"):
        with pytest.raises(ValueError, match="can change"):
            ur.pacnew_one(str(path), action)
    assert path.read_text() == "yours" and Path(str(path) + ".pacnew").exists()


def test_a_folder_swapped_for_a_link_halfway_never_moves_the_write(ur, etc, monkeypatch, tmp_path):
    d, elsewhere = etc
    folder = d / "app.d"
    folder.mkdir()
    (folder / "shadow").write_text("yours")
    (folder / "shadow.pacnew").write_text("new default")
    monkeypatch.setattr(ur, "backup", lambda path, opened: (folder.rename(d / "moved"), folder.symlink_to(elsewhere)) and "saved")
    ur.pacnew_one(str(folder / "shadow"), "take")
    assert (elsewhere / "shadow").read_text() == "target" and (elsewhere / "shadow.pacnew").exists()
    assert (d / "moved/shadow").read_text() == "new default"


def test_pacman_conf_others_can_write_is_refused(ur, tmp_path, monkeypatch):
    conf = tmp_path / "pacman.conf"
    conf.write_text("[options]\n")
    monkeypatch.setattr(ur, "PACMAN_CONF", str(conf))
    monkeypatch.setattr(ur, "ROOT_UID", os.getuid())
    conf.chmod(0o644)
    assert ur.pacman_conf()[0] == "[options]\n"
    conf.chmod(0o664)
    for use in (ur.pacman_conf, ur.signed_conf, lambda: ur.steady_conf("2026/12/01"),
                lambda: ur.add_repo("mine", "https://example.org/repo", "A" * 40)):
        with pytest.raises(ValueError, match="pacman.conf"):
            use()


@pytest.mark.parametrize("deps", [["linux; rm -rf /"], ["-Syu"], ["../x"], [""], "linux", [1]])
def test_names_refuses(ur, deps):
    with pytest.raises(ValueError):
        ur.names({"deps": deps})


def test_names_accepts(ur):
    assert ur.names({"deps": ["linux", "lib32-glibc", "python-pip", "qt6-base"]}) == ["linux", "lib32-glibc", "python-pip", "qt6-base"]


def sha(data):
    import hashlib
    return hashlib.sha256(data).hexdigest()


@pytest.mark.parametrize("keep", [-1, 6, "2", True, False, None, 1.5])
def test_clean_cache_refuses_invalid_keep(ur, keep):
    with pytest.raises(ValueError):
        ur.clean_cache({"keep": keep})


def test_clean_cache_runs_paccache_with_bounded_keep(ur, monkeypatch):
    ran = []
    monkeypatch.setattr(ur.os.path, "isfile", lambda p: p == ur.PACCACHE)
    monkeypatch.setattr(ur, "run_tool", lambda cmd: (ran.append(cmd) or 0))
    monkeypatch.setattr(ur, "LOG", "/nonexistent/pacman.log")
    assert ur.clean_cache({"keep": 2}) == 0
    assert ran == [[ur.PACCACHE, "-rk2"], [ur.PACCACHE, "-ruk0"]]


def test_package_files_come_open_or_not_at_all(ur, tmp_path):
    with pytest.raises(ValueError, match="passed open"):
        ur.install({"files": [{"path": str(tmp_path / "foo-1-1-any.pkg.tar.zst"), "sha256": "0" * 64}]}, {"install": ["foo"]}, os.getuid())


@pytest.mark.parametrize("hold", [["-Syu"], ["linux,glibc"], ["a b"], "linux"])
def test_held_names_are_package_names_only(ur, hold):
    with pytest.raises(ValueError):
        ur.names({"hold": hold}, "hold")


def test_held_packages_stay_out_of_the_plan_and_the_upgrade(ur, monkeypatch):
    ran, printed = [], []
    monkeypatch.setattr(ur, "pacman", lambda args, conf=None: ran.append(args) or 0)
    monkeypatch.setattr(ur.subprocess, "run", lambda cmd, **kw: printed.append(cmd) or type("R", (), {"returncode": 0, "stdout": "linux 7.3-1\n"})())
    monkeypatch.setattr(ur, "say", lambda **kw: None)
    ignore = ["--ignore", ",".join(ur.names({"hold": ["nvidia-dkms", "linux"]}, "hold"))]
    assert ur.resolved(ignore) == ["linux 7.3-1"]
    assert printed[0][1:4] == ["-Su", "--ignore", "nvidia-dkms,linux"]


@pytest.mark.parametrize("name", ["passwd", "shadow", "group", "gshadow", "fstab", "crypttab"])
def test_pacnew_never_takes_accounts_or_disks(ur, etc, name):
    d, _ = etc
    (d / name).write_text("yours")
    (d / f"{name}.pacnew").write_text("packaged")
    with pytest.raises(ValueError, match="merge .* by hand"):
        ur.pacnew_one(str(d / name), "take")
    assert (d / name).read_text() == "yours"


PLAN = ["linux 7.3-1", "mesa 26.1-1"]


def test_the_prompt_names_the_whole_transaction(ur):
    tok = ur.plan_token(PLAN)
    assert ur.prompt_terms([f"upgrade={tok}", "hold=b,a", "deps=meson", "install=foo", "clean-cache=2"]) == \
        {"upgrade": tok, "hold": ["a", "b"], "deps": ["meson"], "install": ["foo"], "clean-cache": 2}
    assert ur.prompt_terms(["pacnew"]) == {"pacnew": True}
    for bad in ([], ["hold=a"], ["upgrade"], ["upgrade=1:abc"], [f"upgrade={tok}", f"upgrade={tok}"], ["deps="],
                ["deps=a;rm"], ["install=../x"], ["clean-cache=9"], ["pacnew=x"], ["rm"], ["upgrade", "install"]):
        assert ur.prompt_terms(bad) is None, bad


def test_both_halves_name_a_plan_the_same_way(ur):
    loader = importlib.machinery.SourceFileLoader("kuwai_update_user", str(ROOT / "bin" / "kuwai-update"))
    spec = importlib.util.spec_from_loader("kuwai_update_user", loader)
    user = importlib.util.module_from_spec(spec)
    loader.exec_module(user)
    assert user.plan_token(PLAN) == ur.plan_token(list(reversed(PLAN))) == ur.plan_token(PLAN + PLAN[:1])
    assert user.plan_lines("linux 7.3-1\n there is nothing to do\n\nmesa 26.1-1\n") == PLAN
    assert user.PLAN_CHANGED == ur.PLAN_CHANGED
    assert user.prompt_args({"upgrade": "1:" + "a" * 64, "hold": ["z", "y"], "deps": [], "install": ["foo"]}) == \
        ["upgrade=1:" + "a" * 64, "hold=y,z", "install=foo"]


def run_main(ur, monkeypatch, argv, requests, plan=PLAN, names=("foo",), resolve=None):
    ran, said = [], []
    monkeypatch.setattr(ur.os, "geteuid", lambda: 0)
    monkeypatch.setattr(ur.os, "umask", lambda m: 0o022)
    monkeypatch.setenv("PKEXEC_UID", str(os.getuid()))
    monkeypatch.setattr(ur.signal, "alarm", lambda n: None)
    monkeypatch.setattr(ur.signal, "signal", lambda *a: None)
    monkeypatch.setattr(ur, "pacman", lambda args, conf=None: ran.append(args) or 0)
    monkeypatch.setattr(ur, "staged_sync", lambda conf=None: ran.append(["-Sy", "staged"]) or ("/staged", 0))
    monkeypatch.setattr(ur, "adopt", lambda d: ran.append(["adopt", d]))
    monkeypatch.setattr(ur, "discard", lambda d: None)
    monkeypatch.setattr(ur, "resolved", resolve or (lambda ignore=(), dbpath=None, conf=None: list(plan)))
    monkeypatch.setattr(ur, "fd_manifest", lambda req: [("foo-1-1-any.pkg.tar.zst", "0" * 64)])
    monkeypatch.setattr(ur, "receive_fds", lambda sock, count, uid: [None] * count)
    monkeypatch.setattr(ur, "taken_fds", lambda items, d, uid: [os.path.join(d, items[0][1])])
    monkeypatch.setattr(ur, "package_names", lambda paths: list(names))
    monkeypatch.setattr(ur, "say", lambda **m: said.append(m))
    monkeypatch.setattr(ur.sys, "argv", ["kuwai-update-root", *argv])
    monkeypatch.setattr(ur.sys, "stdin", io.StringIO("".join(json.dumps(r) + "\n" for r in requests)))
    assert ur.main() == 0
    return ran, [m["rc"] for m in said if "rc" in m], " ".join(str(m.get("log", "")) for m in said)


def test_the_approved_upgrade_runs_as_resolved(ur, monkeypatch):
    ran, rcs, _ = run_main(ur, monkeypatch, [f"upgrade={ur.plan_token(PLAN)}", "hold=linux-lts"],
                           [{"op": "upgrade", "hold": ["linux-lts"]}])
    assert rcs == [0]
    assert ran == [["-Sy", "staged"], ["adopt", "/staged"], ["-Su", "--noconfirm", "--needed", "--ignore", "linux-lts"]], \
        "-Su against the databases it just checked"


def test_a_change_between_the_prompt_and_the_run_is_refused(ur, monkeypatch):
    approved = ur.plan_token(PLAN)
    ran, rcs, log = run_main(ur, monkeypatch, [f"upgrade={approved}"], [{"op": "upgrade"}],
                             plan=PLAN + ["evil-backdoor 1-1"])
    assert rcs == [ur.PLAN_CHANGED]
    assert ran == [["-Sy", "staged"]], "nothing synced or installed once pacman resolves something the prompt didn't name"
    assert "changed after the password prompt" in log


@pytest.mark.parametrize("failure", ["exit", "timeout", "missing"])
def test_a_plan_pacman_couldnt_resolve_is_never_an_empty_one(ur, monkeypatch, failure):
    def run(cmd, **kw):
        if failure == "timeout":
            raise ur.subprocess.TimeoutExpired(cmd, 300)
        if failure == "missing":
            raise FileNotFoundError(cmd[0])
        return type("R", (), {"returncode": 1, "stdout": "", "stderr": "error: failed to prepare transaction"})()
    real = ur.resolved
    monkeypatch.setattr(ur.subprocess, "run", run)
    assert real() is None
    ran, rcs, log = run_main(ur, monkeypatch, [f"upgrade={ur.plan_token([])}"], [{"op": "upgrade"}], resolve=real)
    assert rcs == [ur.PLAN_CHANGED] and ran == [["-Sy", "staged"]], "an approved '0 packages' never runs -Su on a failed resolution"
    assert "nothing was installed" in log


def test_an_update_with_no_arch_packages_still_goes_through(ur, monkeypatch):
    ran, rcs, log = run_main(ur, monkeypatch, [f"upgrade={ur.plan_token([])}"], [{"op": "upgrade"}], plan=[])
    assert rcs == [0] and ran == [["-Sy", "staged"], ["adopt", "/staged"], ["-Su", "--noconfirm", "--needed"]], log


def test_an_empty_plan_pacman_cant_repeat_after_the_databases_move_is_refused(ur, monkeypatch):
    plans = iter([[], None])
    ran, rcs, log = run_main(ur, monkeypatch, [f"upgrade={ur.plan_token([])}"], [{"op": "upgrade"}],
                             resolve=lambda *a, **k: next(plans))
    assert rcs == [ur.PLAN_CHANGED] and ran == [["-Sy", "staged"], ["adopt", "/staged"]], log


def test_a_refused_upgrade_leaves_the_live_databases_as_they_were(ur, monkeypatch):
    ran, rcs, log = run_main(ur, monkeypatch, [f"upgrade={ur.plan_token(PLAN)}"], [{"op": "upgrade"}], plan=PLAN[:1])
    assert rcs == [ur.PLAN_CHANGED] and ["adopt", "/staged"] not in ran
    assert "left as they were" in log


def test_databases_that_move_while_put_in_place_are_refused(ur, monkeypatch):
    answers = iter([list(PLAN), PLAN[:1]])
    ran, rcs, log = run_main(ur, monkeypatch, [f"upgrade={ur.plan_token(PLAN)}"], [{"op": "upgrade"}],
                             resolve=lambda ignore=(), dbpath=None, conf=None: next(answers))
    assert rcs == [ur.PLAN_CHANGED] and ran == [["-Sy", "staged"], ["adopt", "/staged"]]


@pytest.fixture
def dbs(ur, tmp_path, monkeypatch):
    live = tmp_path / "pacman"
    (live / "sync").mkdir(parents=True)
    (live / "local").mkdir()
    (live / "sync" / "core.db").write_text("old core")
    (live / "sync" / "extra.db").write_text("old extra")
    monkeypatch.setattr(ur, "DBPATH", str(live))
    monkeypatch.setattr(ur, "ROOT_UID", os.getuid())
    stage = tmp_path / "stage"
    stage.mkdir()
    monkeypatch.setattr(ur, "staging_dir", lambda: str(stage))
    return live, stage


def test_the_sync_writes_only_a_copy(ur, dbs, monkeypatch):
    live, stage = dbs
    synced = []

    def pacman(args, conf=None):
        db = args[args.index("--dbpath") + 1]
        synced.append(args)
        (Path(db) / "sync" / "core.db").write_text("new core")
        return 0
    monkeypatch.setattr(ur, "pacman", pacman)
    d, rc = ur.staged_sync()
    assert rc == 0 and synced[0][:3] == ["-Sy", "--dbpath", str(stage)]
    assert (live / "sync" / "core.db").read_text() == "old core", "the live databases are untouched until the plan matches"
    assert (stage / "sync" / "extra.db").read_text() == "old extra"
    assert os.path.realpath(stage / "local") == str(live / "local")
    ur.adopt(d)
    assert (live / "sync" / "core.db").read_text() == "new core" and not (live / "db.lck").exists()
    ur.discard(d)
    assert not stage.exists() and (live / "local").is_dir(), "discarding the copy never follows its link to the live local database"


def two_new(live, stage):
    (live / "sync" / "core.files").write_text("files")
    (stage / "sync").mkdir()
    for name in ("core", "extra"):
        (stage / "sync" / f"{name}.db").write_text(f"new {name}")
    return lambda: [(live / "sync" / f"{name}.db").read_text().split()[0] for name in ("core", "extra")]


@pytest.mark.parametrize("moment", ["before", "after"])
def test_a_cut_leaves_one_whole_set_and_the_next_update_clears_up(ur, dbs, monkeypatch, moment):
    live, stage = dbs
    ages = two_new(live, stage)
    real, seen = ur.exchange, []

    class Cut(BaseException):
        pass

    def exchange(a, b):
        seen.append(ages())
        if moment == "after":
            real(a, b)
        raise Cut

    monkeypatch.setattr(ur, "exchange", exchange)
    unlink = ur.os.unlink
    monkeypatch.setattr(ur.os, "unlink", lambda p, **kw: None if str(p).endswith("db.lck") else unlink(p, **kw))
    with pytest.raises(Cut):
        ur.adopt(str(stage))
    assert seen == [["old", "old"]]
    assert ages() == (["new", "new"] if moment == "after" else ["old", "old"])
    monkeypatch.setattr(ur.os, "unlink", unlink)
    monkeypatch.setattr(ur, "exchange", real)
    assert (live / "db.lck").exists() and (live / "sync.kuwai").exists()
    with monkeypatch.context() as later:
        booted = live.parent / "boot_id"
        booted.write_text("another-boot\n")
        later.setattr(ur, "BOOT_ID", str(booted))
        ur.adopt(str(stage))
    assert ages() == ["new", "new"] and (live / "sync/core.files").read_text() == "files"
    assert sorted(p.name for p in live.iterdir()) == ["local", "sync"]


def test_a_disk_that_cant_exchange_folders_still_gets_the_databases(ur, dbs, monkeypatch):
    live, stage = dbs
    ages = two_new(live, stage)

    def refuse(a, b):
        raise OSError(ur.errno.EINVAL, "no")
    monkeypatch.setattr(ur, "exchange", refuse)
    ur.adopt(str(stage))
    assert ages() == ["new", "new"] and sorted(p.name for p in live.iterdir()) == ["local", "sync"]


def test_only_its_own_dead_lock_is_removed(ur, dbs):
    live, _ = dbs
    lock = live / "db.lck"
    for text, stays in (("", True), (ur.lock_line(), True), ("kuwai-update-root other-boot 1\n", False),
                        (ur.lock_line().rsplit(" ", 1)[0] + " 4999999\n", False)):
        lock.write_text(text)
        ur.drop_own_lock()
        assert lock.exists() == stays, text


def test_nothing_is_put_in_place_while_another_pacman_runs(ur, dbs):
    live, stage = dbs
    (stage / "sync").mkdir()
    (stage / "sync" / "core.db").write_text("new core")
    (live / "db.lck").write_text("")
    with pytest.raises(ValueError, match="another pacman"):
        ur.adopt(str(stage))
    assert (live / "sync" / "core.db").read_text() == "old core" and (live / "db.lck").exists()


@pytest.mark.parametrize("argv, requests", [
    (["deps=meson"], [{"op": "upgrade"}]),
    (["deps=meson"], [{"op": "deps", "deps": ["meson", "evil"]}]),
    (["deps=meson"], [{"op": "deps", "deps": ["meson"]}, {"op": "deps", "deps": ["meson"]}]),
    (["upgrade=2:" + "0" * 64, "hold=linux"], [{"op": "upgrade", "hold": []}]),
    (["upgrade=2:" + "0" * 64], [{"op": "upgrade", "deps": ["meson"]}]),
    (["clean-cache=2"], [{"op": "clean-cache", "keep": 0}]),
    (["clean-cache=2"], [{"op": "hold"}]),
])
def test_anything_but_what_the_prompt_named_is_refused(ur, monkeypatch, argv, requests):
    ran, rcs, log = run_main(ur, monkeypatch, argv, requests)
    assert rcs[-1] == 2 and "password prompt" in log
    assert ran in ([], [["-S", "--noconfirm", "--needed", "--asdeps", "--", "meson"]]), "a refused request runs nothing"


def test_only_the_aur_packages_the_prompt_named_are_installed(ur, monkeypatch):
    ran, rcs, log = run_main(ur, monkeypatch, ["install=foo"], [{"op": "install", "fd_sock": "s"}], names=("evil",))
    assert rcs == [2] and "not named at the password prompt: evil" in log and ran == []
    ran, rcs, _ = run_main(ur, monkeypatch, ["install=foo,bar"], [{"op": "install", "fd_sock": "s"}], names=("foo",))
    assert rcs == [0] and ran[0][:4] == ["-U", "--noconfirm", "--needed", "--"]


def test_each_root_run_has_its_own_output_file(ur, tmp_path, monkeypatch):
    monkeypatch.setattr(ur, "OUT_DIR", str(tmp_path))
    said = []
    monkeypatch.setattr(ur, "say", lambda **kw: said.append(kw))
    assert ur.run_tool(["/bin/sh", "-c", "echo one; echo two"]) == 0
    assert [s["log"] for s in said if "log" in s] == ["one", "two"]
    assert list(tmp_path.iterdir()) == [], "the output file goes when the run ends"
    src = (ROOT / "bin" / "kuwai-update-root").read_text()
    assert "/run/kuwai-update-root.out" not in src, "no file two users' runs would share"


def test_installs_and_removals_are_only_the_named_ones(ur, monkeypatch):
    ran, rcs, _ = run_main(ur, monkeypatch, ["add=ripgrep", "remove=nano"],
                           [{"op": "add", "pkgs": ["ripgrep"]}, {"op": "remove", "pkgs": ["nano"]}])
    assert rcs == [0, 0]
    assert ran == [["-S", "--noconfirm", "--needed", "--", "ripgrep"], ["-Rs", "--noconfirm", "--", "nano"]]
    ran, rcs, log = run_main(ur, monkeypatch, ["add=ripgrep"], [{"op": "add", "pkgs": ["ripgrep", "evil"]}])
    assert rcs == [2] and ran == [] and "password prompt" in log
    ran, rcs, log = run_main(ur, monkeypatch, ["remove=nano"], [{"op": "add", "pkgs": ["nano"]}])
    assert rcs == [2] and ran == []


@pytest.mark.parametrize("pkg", ["base", "pacman", "systemd", "glibc"])
def test_what_the_system_needs_to_start_is_never_removed(ur, monkeypatch, pkg):
    ran, rcs, log = run_main(ur, monkeypatch, [f"remove={pkg}"], [{"op": "remove", "pkgs": [pkg]}])
    assert rcs == [2] and ran == [] and "it stays" in log


def test_the_running_kernel_is_never_removed(ur, monkeypatch):
    monkeypatch.setattr(ur, "running_kernel", lambda: "linux-zen")
    with pytest.raises(ValueError, match="linux-zen"):
        ur.removable(["linux-zen", "nano"])
    assert ur.removable(["linux-lts"]) == ["linux-lts"]


KEY = "A" * 40


def test_a_repository_needs_its_name_server_and_key_named(ur):
    good = ["repo=chaotic-aur", "server=https://cdn-mirror.chaotic.cx/$repo/$arch", f"key={KEY}"]
    assert ur.prompt_terms(good)["server"] == "https://cdn-mirror.chaotic.cx/$repo/$arch"
    for bad in (good[:1], good[:2], good[1:], ["repo=x", "server=http://plain.example/$repo", f"key={KEY}"],
                ["repo=x", "server=https://a.example/x\nServer = https://evil", f"key={KEY}"],
                ["repo=x", "server=https://a.example/$(id)", f"key={KEY}"],
                ["repo=x", "server=https://a.example/", "key=ABCD"], ["repo=Op tions", "server=https://a.example/", f"key={KEY}"]):
        assert ur.prompt_terms(bad) is None, bad


@pytest.fixture
def conf(ur, tmp_path, monkeypatch):
    c = tmp_path / "pacman.conf"
    c.write_text("[options]\nHoldPkg = pacman glibc\n\n[core]\nInclude = /etc/pacman.d/mirrorlist\n")
    c.chmod(0o644)
    monkeypatch.setattr(ur, "PACMAN_CONF", str(c))
    monkeypatch.setattr(ur, "ROOT_UID", os.getuid())
    keys = []
    monkeypatch.setattr(ur, "run_tool", lambda cmd: keys.append(cmd[1:]) or 0)
    monkeypatch.setattr(ur, "backup", lambda path: str(tmp_path / "saved"))
    monkeypatch.setattr(ur, "say", lambda **m: None)
    return c, keys


def test_a_repository_goes_last_with_its_key_trusted_first(ur, conf):
    c, keys = conf
    assert ur.add_repo("cider", "https://repo.example.org/$arch", KEY) == 0
    assert keys == [["--recv-keys", KEY], ["--lsign-key", KEY]]
    text = c.read_text()
    assert text.endswith("\n\n[cider]\nSigLevel = Required DatabaseOptional\nServer = https://repo.example.org/$arch\n")
    assert text.index("[core]") < text.index("[cider]") and c.stat().st_mode & 0o777 == 0o644


def test_a_repository_already_there_or_unsigned_is_refused(ur, conf):
    c, keys = conf
    before = c.read_text()
    for args in (("core", "https://a.example/", KEY), ("options", "https://a.example/", KEY), ("x", "https://a.example/", "")):
        with pytest.raises(ValueError):
            ur.add_repo(*args)
    assert c.read_text() == before and keys == []


def test_the_staged_sync_folder_is_reachable_by_pacmans_download_user(ur, monkeypatch, tmp_path):
    stage = tmp_path / "kuwai"
    stage.mkdir(mode=0o755)
    monkeypatch.setattr(ur, "STAGING", str(stage))
    monkeypatch.setattr(ur.os, "lstat", lambda p, _real=os.lstat: type("S", (), {"st_mode": _real(p).st_mode, "st_uid": 0})())
    d = ur.staging_dir()
    assert os.stat(d).st_mode & 0o777 == 0o755, "pacman's DownloadUser (alpm) must reach <staged>/sync/download-*"


def test_polkit_policy_defines_per_operation_actions_and_action_scopes(ur):
    import xml.etree.ElementTree as ET
    pol = ROOT / "system/polkit/org.kuwai.update.policy"
    tree = ET.parse(pol)
    actions = {}
    for act in tree.findall(".//action"):
        aid = act.attrib["id"]
        for tag in ("allow_any", "allow_inactive", "allow_active"):
            val = (act.findtext(f"defaults/{tag}") or "").strip()
            assert "_keep" not in val, f"{aid} must not keep Polkit authorisation ({tag}={val})"
            assert val == "auth_admin", f"{aid} {tag} must be auth_admin, got {val}"
        exec_path = next(
            (a.text for a in act.findall("annotate") if a.attrib.get("key") == "org.freedesktop.policykit.exec.path"),
            "",
        )
        actions[aid] = exec_path
    assert actions == {
        "org.kuwai.update.upgrade": "/usr/local/lib/kuwai/ops/upgrade",
        "org.kuwai.update.pacnew": "/usr/local/lib/kuwai/ops/pacnew",
        "org.kuwai.update.repo": "/usr/local/lib/kuwai/ops/repo",
        "org.kuwai.update.cache": "/usr/local/lib/kuwai/ops/cache",
        "org.kuwai.update.undo": "/usr/local/lib/kuwai/ops/undo",
    }
    loader = importlib.machinery.SourceFileLoader("kuwai_update_mod_pol", str(ROOT / "bin" / "kuwai-update"))
    spec = importlib.util.spec_from_loader("kuwai_update_mod_pol", loader)
    ku = importlib.util.module_from_spec(spec)
    loader.exec_module(ku)
    repo_b = {"name": "cider", "server": "https://repo.example.org/$arch", "key": KEY}
    shapes = [
        {"pacnew": True},
        {"clean-cache": 2},
        {"repo": repo_b},
        {"upgrade": f"3:{'a' * 64}"},
        {"upgrade": f"2:{'b' * 64}", "install": ["foo"], "aurdeps": ["foo"]},
        {"repo": repo_b, "add": ["cider"]},
        {"repo": repo_b, "upgrade": f"1:{'c' * 64}"},
        {"undo": f"3:{'a' * 64}"},
        {"undo": f"3:{'a' * 64}", "fetch": 2},
    ]
    for binding in shapes:
        args = ku.prompt_args(binding)
        action = ku.polkit_action_for(binding)
        assert ur.prompt_terms(args, action=action) is not None, (binding, action, args)
    assert ku.polkit_action_for({"repo": repo_b, "add": ["cider"]}) is None
    assert ur.prompt_terms(["pacnew"], action="pacnew") == {"pacnew": True}
    assert ur.prompt_terms(["pacnew"], action="cache") is None
    assert ur.prompt_terms(["clean-cache=2"], action="cache") == {"clean-cache": 2}
    assert ur.prompt_terms(["clean-cache=2"], action="repo") is None
    assert ur.prompt_terms([f"repo=cider", "server=https://repo.example.org/$arch", f"key={KEY}"], action="repo") is not None
    assert ur.prompt_terms([f"repo=cider", "server=https://repo.example.org/$arch", f"key={KEY}"], action="upgrade") is None
    assert ur.prompt_terms(["install=foo"], action="upgrade") == {"install": ["foo"]}
    assert ur.prompt_terms(["install=foo"], action="pacnew") is None


def test_scm_rights_fd_passing_copies_and_verifies_without_path_reopen(ur, tmp_path):
    import hashlib
    loader = importlib.machinery.SourceFileLoader("kuwai_update_mod", str(ROOT / "bin" / "kuwai-update"))
    spec = importlib.util.spec_from_loader("kuwai_update_mod", loader)
    ku = importlib.util.module_from_spec(spec)
    loader.exec_module(ku)

    pkg = tmp_path / "demo-1.0-1-x86_64.pkg.tar.zst"
    data = b"fake-package-archive-bytes"
    pkg.write_bytes(data)
    sha = hashlib.sha256(data).hexdigest()

    uid = os.getuid()
    into = tmp_path / "staged"
    into.mkdir(mode=0o700)
    ku.RUNTIME = str(tmp_path / "rt")
    with ku.FdSender([{"path": str(pkg), "sha256": sha}], expected_peer_uid=uid) as sender:
        fds = ur.receive_fds(sender.sock_path, 1, uid)
        copies = ur.taken_fds([(fds[0], sender.manifest[0]["name"], sha)], str(into), uid)
    assert len(copies) == 1
    assert Path(copies[0]).read_bytes() == data
    assert Path(copies[0]).stat().st_mode & 0o777 == 0o600

    into2 = tmp_path / "staged2"
    into2.mkdir(mode=0o700)
    bad_sha = "0" * 64
    with ku.FdSender([{"path": str(pkg), "sha256": bad_sha}], expected_peer_uid=uid) as sender:
        fds = ur.receive_fds(sender.sock_path, 1, uid)
        with pytest.raises(ValueError, match="digest changed"):
            ur.taken_fds([(fds[0], sender.manifest[0]["name"], bad_sha)], str(into2), uid)
    assert list(into2.iterdir()) == []


def test_staging_does_not_write_through_existing_names(ur, dbs, tmp_path):
    live, stage = dbs
    ages = two_new(live, stage)
    original = tmp_path / "untouched"
    original.write_text("original")
    (live / "sync/.core.db.new").symlink_to(original)
    ur.adopt(str(stage))
    assert original.read_text() == "original"
    assert ages() == ["new", "new"]


def test_adoption_refuses_a_redirected_sync_directory(ur, dbs):
    live, stage = dbs
    ages = two_new(live, stage)
    (live / "sync").rename(live / "other")
    (live / "sync").symlink_to("other")
    with pytest.raises(ValueError):
        ur.adopt(str(stage))
    assert ages() == ["old", "old"]


def test_take_never_transfers_loose_permissions_to_package_defaults(ur, etc, monkeypatch, tmp_path):
    monkeypatch.setattr(ur, "backup_dir", lambda: str(tmp_path))
    d, _ = etc
    path = d / "loose"
    path.write_text("old")
    path.chmod(0o666)
    (d / "loose.pacnew").write_text("new")
    with pytest.raises(ValueError):
        ur.pacnew_one(str(path), "take")
    assert path.read_text() == "old"


def test_a_cut_on_a_disk_without_exchange_keeps_pacman_locked_until_complete(ur, dbs, monkeypatch):
    live, stage = dbs
    ages = two_new(live, stage)
    replace = ur.os.replace

    def refuse(a, b):
        raise OSError(ur.errno.EOPNOTSUPP, "no exchange")

    def cut(a, b):
        if Path(b) == live / "sync/extra.db":
            raise OSError("cut")
        replace(a, b)

    monkeypatch.setattr(ur, "exchange", refuse)
    with monkeypatch.context() as stopped:
        stopped.setattr(ur.os, "replace", cut)
        with pytest.raises(OSError, match="cut"):
            ur.adopt(str(stage))
    assert ages() == ["new", "old"] and (live / "db.lck").exists()
    boot = live.parent / "reboot"
    boot.write_text("another-boot")
    monkeypatch.setattr(ur, "BOOT_ID", str(boot))
    ur.drop_own_lock()
    assert ages() == ["new", "new"]
    assert sorted(p.name for p in live.iterdir()) == ["local", "sync"]
