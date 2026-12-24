"""Root's half of undoing an update: it works the list out itself, from files only root can write, and
a machine that could end up without a working kernel or picture is refused before pacman starts."""
import importlib.machinery
import importlib.util
import io
import json
import os
from pathlib import Path

import pytest
from undo_world import DAY, World, stamp

ROOT = Path(__file__).resolve().parents[2]


@pytest.fixture
def ur():
    loader = importlib.machinery.SourceFileLoader("kuwai_update_root_undo", str(ROOT / "bin/kuwai-update-root"))
    mod = importlib.util.module_from_spec(importlib.util.spec_from_loader("kuwai_update_root_undo", loader))
    loader.exec_module(mod)
    return mod


@pytest.fixture
def w(ur, tmp_path, monkeypatch):
    world = World(tmp_path / "machine")
    world.fake(ur, monkeypatch)
    return world


def token(ur):
    return ur.undo_token(ur.last_undo()["moves"])


def refusal(w):
    return next(m for m in w.said if "refused" in m)


def test_the_whole_update_goes_back_in_one_transaction(ur, w):
    w.typical()
    assert ur.undo(token(ur), 0) == 0
    (command,) = w.changed()
    assert command[1:3] == ["-U", "--noconfirm"] and len(command[command.index("--") + 1:]) == 2
    assert w.version("firefox") == "151.0-1" and w.version("mesa") == "1:26.2.1-1" and w.version("bash") == "5.3-1"
    with pytest.raises(ur.NoUndo, match="none"):
        ur.last_undo()


def test_an_update_that_changed_nothing_doesnt_hide_the_one_before(ur, w):
    w.typical()
    w.update()
    assert [m[0] for m in ur.last_undo()["moves"]] == ["firefox", "mesa"]


def test_there_is_nothing_to_undo_without_a_full_update(ur, w):
    w.install("foo", "1-1", at=DAY - 10)
    w.transaction("pacman -S foo", [("upgraded", "foo", "1-1", "2-1")])
    with pytest.raises(ur.NoUndo, match="none"):
        ur.last_undo()


@pytest.mark.parametrize("end", ["transaction failed", "transaction interrupted", ""])
def test_half_an_update_is_never_undone_and_never_gone_back_to(ur, w, end):
    for n in ("a", "b"):
        w.install(n, "1-1", at=DAY - 10)
    w.update(("upgraded", "a", "1-1", "2-1"), end=end)
    with pytest.raises(ur.NoUndo, match="unfinished"):
        ur.last_undo()
    w.update(("upgraded", "b", "1-1", "2-1"))
    assert ur.last_undo()["moves"] == [("a", "2-1", "1-1"), ("b", "2-1", "1-1")], "back to before both halves"


@pytest.mark.parametrize("fake", [
    b"[2026-12-24T10:00:00+0000] [ALPM-SCRIPTLET] [2026-12-24T10:00:00+0000] [ALPM] upgraded glibc (9-1 -> 1-1)\n",
    b"[2026-12-24T10:00:00+0000] [ALPM-SCRIPTLET] x\r[2026-12-24T10:00:00+0000] [ALPM] upgraded glibc (9-1 -> 1-1)\n",
    "[2026-12-24T10:00:00+0000] [ALPM-SCRIPTLET] x\u2028[2026-12-24T10:00:00+0000] [ALPM] upgraded glibc (9-1 -> 1-1)\n".encode(),
    b"[2026-12-24T10:00:00+0000] [ALPM-SCRIPTLET] x\x0b[2026-12-24T10:00:00+0000] [ALPM] upgraded glibc (9-1 -> 1-1)\n",
    b"[2026-12-24T10:00:00+0000] [ALPM] upgraded ../../evil (9-1 -> 1-1)\n",
    b"[2026-12-24T10:00:00+0000] [ALPM] upgraded glibc (9-1 -> /tmp/x-1)\n",
    b"[2026-12-24T10:00:00+0000] [ALPM] upgraded glibc (9-1 -> 1-1) and more\n",
    b" [2026-12-24T10:00:00+0000] [ALPM] upgraded glibc (9-1 -> 1-1)\n",
])
def test_a_line_made_to_look_like_pacmans_counts_for_nothing(ur, w, fake):
    w.install("glibc", "9-1", at=DAY - 10)
    w.typical()
    before = ur.last_undo()["moves"]
    log = w.log.read_bytes()
    end = log.rindex(f"[{stamp(w.now)}] [ALPM] transaction completed".encode())
    w.log.write_bytes(log[:end] + fake + log[end:])
    assert ur.last_undo()["moves"] == before


def test_a_built_package_cant_carry_a_line_break_into_pacmans_log(ur, tmp_path):
    name = "x\n[2026-12-24T10:00:00+0000] [ALPM] upgraded glibc (2-1 -> 1-1)\n.pkg.tar.zst"
    with pytest.raises(ValueError):
        ur.fd_manifest({"files": [{"name": name, "sha256": "0" * 64}]})
    (tmp_path / name).write_text("x")
    with pytest.raises(ValueError):
        ur.files({"files": [{"path": str(tmp_path / name), "sha256": "0" * 64}]}, str(tmp_path.resolve()), os.getuid())
    for real in ("mesa-1:26.2.1-1-x86_64.pkg.tar.zst", "gtk+-2.0~rc1-1-any.pkg.tar", "t3code-nightly-bin-0.1_n.2026-1-x86_64.pkg.tar.xz"):
        assert ur.fd_manifest({"files": [{"name": real, "sha256": "0" * 64}]}) == [(real, "0" * 64)]


@pytest.mark.parametrize("tamper", ["installed", "unlogged", "vanished"])
def test_a_log_that_doesnt_explain_whats_installed_is_not_trusted(ur, w, tamper):
    w.typical()
    if tamper == "installed":
        w.install("firefox", "152-1")
    elif tamper == "unlogged":
        w.install("stranger", "1-1", at=w.now + 30)
    else:
        w.remove("mesa")
    with pytest.raises(ur.NoUndo, match="unsure"):
        ur.last_undo()


def test_a_log_somebody_else_can_write_is_refused(ur, w, monkeypatch):
    w.typical()
    w.log.chmod(0o666)
    with pytest.raises(ur.NoUndo, match="unsure"):
        ur.last_undo()
    w.log.chmod(0o644)
    monkeypatch.setattr(ur, "ROOT_UID", os.getuid() + 1)
    with pytest.raises(ur.NoUndo, match="unsure"):
        ur.last_undo()
    monkeypatch.setattr(ur, "ROOT_UID", os.getuid())
    real = w.top / "real.log"
    w.log.rename(real)
    w.log.symlink_to(real)
    with pytest.raises(OSError):
        ur.last_undo()


def test_a_bad_signature_stops_everything(ur, w):
    w.typical()
    w.keep("mesa", "1:26.2.1-1", sig="forged")
    assert ur.undo(token(ur), 0) == ur.UNDO_REFUSED
    assert refusal(w) == {"refused": "signature", "names": ["mesa"]}
    assert not w.changed(), "not even the good ones"


@pytest.mark.parametrize("which", ["package", "signature", "writable"])
def test_a_link_or_a_loose_file_in_the_cache_is_refused(ur, w, which):
    w.typical()
    f = w.cache / "mesa-1:26.2.1-1-x86_64.pkg.tar.zst"
    if which == "writable":
        f.chmod(0o666)
    else:
        victim = f if which == "package" else Path(str(f) + ".sig")
        mine = w.top / "mine"
        victim.rename(mine)
        victim.symlink_to(mine)
    assert ur.undo(token(ur), 0) == ur.UNDO_REFUSED
    assert refusal(w) == {"refused": "cache", "names": ["mesa"]} and not w.changed()


def test_a_signed_package_under_another_ones_name_is_refused(ur, w):
    w.typical()
    w.keep("mesa", "1:26.2.1-1", holds="openssh 1-1")
    assert ur.undo(token(ur), 0) == ur.UNDO_REFUSED
    assert refusal(w)["refused"] == "dependencies" and not w.changed()


def test_pacman_wanting_anything_more_is_refused(ur, w):
    w.typical()
    w.resolves = ["firefox 151.0-1", "mesa 1:26.2.1-1", "llvm-libs 21-1"]
    assert ur.undo(token(ur), 0) == ur.UNDO_REFUSED
    assert not w.changed()


def test_only_what_the_prompt_named_goes_back(ur, w):
    w.typical()
    approved = token(ur)
    w.update(("upgraded", "bash", "5.3-1", "5.4-1"))
    assert ur.undo(approved, 0) == ur.PLAN_CHANGED
    assert not w.ran, "nothing was even looked at"


def test_every_folder_down_to_the_cache_has_to_be_roots(ur, tmp_path, monkeypatch):
    seen = {}
    monkeypatch.setattr(ur, "private_to_root", lambda path, folder=False: seen.setdefault(path, path != "/var/cache"))
    with pytest.raises(ur.NoUndo, match="cache"):
        ur.cache_folder()
    assert list(seen) == ["/", "/var", "/var/cache"]
    monkeypatch.undo()
    monkeypatch.setattr(ur, "ROOT_UID", os.getuid())
    d = tmp_path / "pkg"
    d.mkdir(mode=0o755)
    assert ur.private_to_root(str(d), folder=True) and not ur.private_to_root(str(d))
    (tmp_path / "link").symlink_to(d)
    assert not ur.private_to_root(str(tmp_path / "link"), folder=True)
    d.chmod(0o777)
    assert not ur.private_to_root(str(d), folder=True)


ARCHIVED = "https://archive.archlinux.org/packages/m/mesa/mesa-1:26.2.1-1-x86_64.pkg.tar.zst"


def test_a_missing_package_is_fetched_only_when_the_prompt_said_so(ur, w):
    w.typical()
    (w.cache / "mesa-1:26.2.1-1-x86_64.pkg.tar.zst").unlink()
    assert ur.undo(token(ur), 0) == ur.UNDO_REFUSED
    assert refusal(w) == {"refused": "missing", "names": ["mesa"]} and not w.ran
    assert ur.undo(token(ur), 1) == ur.UNDO_FETCH, "the archive doesn't answer"
    assert not w.changed()
    w.archive[ARCHIVED] = ("mesa", "1:26.2.1-1")
    assert ur.undo(token(ur), 1) == 0
    assert w.version("mesa") == "1:26.2.1-1"
    assert ur.undo("1:" + "a" * 64, 1) == ur.UNDO_REFUSED


def with_kernel(w, headers="7.3.9-1"):
    for n in ("linux-zen", "linux-zen-headers"):
        w.install(n, "7.3.8-1", at=DAY - 10)
        w.keep(n, "7.3.8-1")
    w.kernel("linux-zen", "7.3.9-1", "7.3.9-zen")
    w.update(("upgraded", "linux-zen", "7.3.8-1", "7.3.9-1"), ("upgraded", "linux-zen-headers", "7.3.8-1", headers))


def test_a_kernel_goes_back_only_with_its_headers(ur, w):
    with_kernel(w)
    assert ur.undo_trouble(ur.last_undo()) == ("", [])
    w.transaction("pacman -S linux-lts-headers", [("installed", "linux-lts-headers", "6.18-1", "")])
    assert ur.undo_trouble(ur.last_undo()) == ("", [])
    plan = ur.last_undo()
    plan["moves"] = [m for m in plan["moves"] if m[0] != "linux-zen-headers"]
    assert ur.undo_trouble(plan) == ("headers", ["linux-zen"])


def test_a_driver_built_for_the_newer_kernel_stops_it(ur, w):
    with_kernel(w)
    w.now += 60
    w.transaction("pacman -S nvidia-open", [("installed", "nvidia-open", "620.85-1", "")])
    w.install("nvidia-open", "620.85-1", files=["usr/lib/modules/", "usr/lib/modules/7.3.9-zen/", "usr/lib/modules/7.3.9-zen/extramodules/nvidia.ko.zst"])
    assert ur.undo(token(ur), 0) == ur.UNDO_REFUSED
    assert refusal(w) == {"refused": "modules", "names": ["nvidia-open"]} and not w.changed()


def test_the_graphics_driver_stays_in_one_piece(ur, w):
    for n in ("nvidia-open-dkms", "nvidia-utils", "lib32-nvidia-utils"):
        w.install(n, "620.80-1", at=DAY - 10)
    w.update(*[("upgraded", n, "620.80-1", "620.85-1") for n in ("nvidia-open-dkms", "nvidia-utils", "lib32-nvidia-utils")])
    plan = ur.last_undo()
    assert ur.undo_trouble(plan) == ("", [])
    plan["moves"] = [m for m in plan["moves"] if m[0] != "nvidia-utils"]
    assert ur.undo_trouble(plan)[0] == "graphics"


@pytest.mark.parametrize("why", ["unmounted", "full"])
def test_a_kernel_needs_a_startup_partition_to_go_to(ur, w, monkeypatch, why):
    with_kernel(w)
    if why == "unmounted":
        (w.top / "fstab").write_text(f"# <file system>\nUUID=1 {w.boot} vfat defaults 0 2\n")
    else:
        monkeypatch.setattr(ur, "BOOT_MIN_BYTES", 1 << 62)
    assert ur.undo(token(ur), 0) == ur.UNDO_REFUSED
    assert refusal(w)["refused"] == "boot" and not w.changed()


def test_a_kernel_that_doesnt_match_its_modules_afterwards_is_said(ur, w):
    with_kernel(w)
    (w.boot / "vmlinuz-linux-zen").write_text("the newer one is still here")
    assert ur.undo(token(ur), 0) == ur.UNDO_KERNEL
    w.kernel("linux-zen", "7.3.8-1", "7.3.8-zen")
    assert ur.kernels_whole({"linux-zen"})
    (w.modules / "7.3.8-zen/modules.dep").unlink()
    assert not ur.kernels_whole({"linux-zen"}) and not ur.kernels_whole({"linux-lts"})


def test_a_replaced_package_isnt_guessed_at(ur, w):
    w.install("old-name", "1-1", at=DAY - 10)
    w.update(("removed", "old-name", "1-1", ""), ("installed", "new-name", "2-1", ""))
    with pytest.raises(ur.NoUndo, match="replaced") as no:
        ur.last_undo()
    assert no.value.names == ["old-name"]


def test_packages_built_here_stay_and_the_keys_stay_new(ur, w):
    for n in ("firefox", "archlinux-keyring", "yay-bin"):
        w.install(n, "1-1", at=DAY - 10)
    w.update(("upgraded", "archlinux-keyring", "1-1", "2-1"), ("upgraded", "firefox", "1-1", "2-1"), ("installed", "newdep", "1-1", ""))
    w.transaction("/usr/bin/pacman -U --noconfirm -- /var/tmp/kuwai-update-root-x/yay-bin-2-1-any.pkg.tar.zst", [("upgraded", "yay-bin", "1-1", "2-1")])
    w.transaction("pacman -S cowsay", [("installed", "cowsay", "3-1", "")])
    plan = ur.last_undo()
    assert plan["moves"] == [("firefox", "2-1", "1-1")]
    assert (plan["built"], plan["added"], plan["since"]) == (["yay-bin"], ["newdep"], ["cowsay"])


def test_cleaning_the_cache_keeps_what_an_undo_needs(ur, w, monkeypatch):
    w.typical()
    monkeypatch.setattr(ur.os.path, "isfile", lambda p: True)
    assert ur.clean_cache({"keep": 0}) == 0
    assert w.ran == [[ur.PACCACHE, "-rk0", "-i", "firefox,mesa"], [ur.PACCACHE, "-ruk0", "-i", "firefox,mesa"]]
    w.ran.clear()
    w.log.write_bytes(b"")
    ur.clean_cache({"keep": 2})
    assert w.ran == [[ur.PACCACHE, "-rk2"], [ur.PACCACHE, "-ruk0"]]


def test_the_prompt_names_an_undo_and_nothing_beside_it(ur):
    sha = "a" * 64
    assert ur.prompt_terms([f"undo=2:{sha}"], action="undo") == {"undo": f"2:{sha}"}
    assert ur.prompt_terms([f"undo=2:{sha}", "fetch=1"]) == {"undo": f"2:{sha}", "fetch": 1}
    for bad in (["undo"], ["undo=mesa"], ["undo=/etc/passwd"], [f"undo=2:{sha}", "remove=linux"], [f"undo=2:{sha}", "hold=linux"],
                ["fetch=1"], [f"undo=2:{sha}", "fetch=0"], [f"undo=2:{sha}", "fetch=https://x"], [f"upgrade=2:{sha}", "fetch=1"]):
        assert ur.prompt_terms(bad) is None, bad
    assert ur.prompt_terms([f"undo=2:{sha}"], action="upgrade") is None
    assert ur.prompt_terms([f"upgrade=2:{sha}"], action="undo") is None


def test_names_and_paths_in_the_request_are_never_read(ur, w, monkeypatch):
    w.typical()
    monkeypatch.setattr(ur.os, "geteuid", lambda: 0)
    monkeypatch.setattr(ur.os, "umask", lambda m: 0o022)
    monkeypatch.setenv("PKEXEC_UID", str(os.getuid()))
    monkeypatch.setattr(ur.signal, "alarm", lambda n: None)
    monkeypatch.setattr(ur.signal, "signal", lambda *a: None)
    monkeypatch.setattr(ur.sys, "argv", ["kuwai-update-root", "--action=undo", f"undo={token(ur)}"])
    asked = {"op": "undo", "pkgs": ["linux"], "files": ["/tmp/evil.pkg.tar.zst"], "path": "/tmp", "version": "0-1"}
    monkeypatch.setattr(ur.sys, "stdin", io.StringIO((json.dumps(asked) + "\n") * 2))
    assert ur.main() == 0
    assert [m["rc"] for m in w.said if "rc" in m] == [0, 2], "once, and not twice"
    assert "evil" not in json.dumps(w.ran)
    assert w.version("firefox") == "151.0-1"


def test_cancelling_while_packages_are_fetched_leaves_the_update_in_place(ur, w, monkeypatch):
    w.typical()

    def nobody_listens(**msg):
        ur.alive = ur.alive and "back" not in msg.get("log", "")

    monkeypatch.setattr(ur, "say", nobody_listens)
    assert ur.undo(token(ur), 0) == ur.UNDO_FETCH
    assert w.changed() == [] and w.version("firefox") != "151.0-1"
