"""The compiled form of shell/ is kept between starts, and old code never runs from it.

A small tree with the real launcher (shell/qml-cache.sh) and the real start-up lines of shell/shell.qml runs in a
real Quickshell, offscreen in bwrap, with no host bus, home or network.
"""
import os
import re
import shutil
import subprocess
import sys
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[2]
LAUNCHER = ROOT / "shell/qml-cache.sh"
real_shell = pytest.mark.skipif(any(shutil.which(b) is None for b in ("qs", "bwrap")), reason="needs qs and bwrap")
PRAGMAS = [line for line in (ROOT / "shell/shell.qml").read_text().splitlines() if line.startswith("//@ pragma Env ")]
SHELL = """
import QtQuick
import Quickshell
import Quickshell.Io
import qs.services
ShellRoot {
    Component.onCompleted: { console.log("SAYS " + Thing.word + " " + Thing.dir + " " + Qt.resolvedUrl("services/Thing.qml")); child.running = true; }
    Process { id: child; command: ["env"]; stdout: SplitParser { onRead: line => console.log("CHILD " + line) } onExited: Qt.quit() }
}
"""
THING = 'pragma Singleton\nimport QtQuick\nimport Quickshell\nSingleton {{ readonly property string word: "{}"; readonly property string dir: Quickshell.shellDir }}\n'
QMLDIR = "module qs.services\nsingleton Thing 1.0 Thing.qml\n"


class Tree:
    def __init__(self, base):
        self.app, self.home = base / "app", base / "home"
        self.thing = self.app / "shell/services/Thing.qml"
        self.thing.parent.mkdir(parents=True)
        self.home.mkdir()
        (self.app / "shell/shell.qml").write_text("\n".join(PRAGMAS) + SHELL)
        (self.app / "shell/services/qmldir").write_text(QMLDIR)
        shutil.copy(LAUNCHER, self.app / "shell")
        self.store = self.home / "store"
        self.say("one")

    def say(self, word):
        self.thing.write_text(THING.format(word))
        os.utime(self.thing, (1_000_000_000, 1_000_000_000))

    def start(self, direct=False):
        launch = "" if direct else "sh /app/shell/qml-cache.sh /app/shell /run/test/links /home/test/store "
        env = {"PATH": "/usr/bin:/bin", "HOME": "/home/test", "XDG_RUNTIME_DIR": "/run/test", "QT_QPA_PLATFORM": "offscreen",
               "QT_QUICK_BACKEND": "software", "LANG": "C.UTF-8", "DBUS_SESSION_BUS_ADDRESS": "unix:path=/run/test/none"}
        out = subprocess.run(
            ["bwrap", "--unshare-all", "--die-with-parent", "--new-session", "--clearenv", "--ro-bind", "/usr", "/usr",
             "--symlink", "usr/bin", "/bin", "--symlink", "usr/lib", "/lib", "--symlink", "usr/lib", "/lib64",
             "--dir", "/etc", "--ro-bind", "/etc/fonts", "/etc/fonts", "--proc", "/proc", "--dev", "/dev",
             "--tmpfs", "/run", "--tmpfs", "/tmp", "--dir", "/home", "--bind", str(self.home), "/home/test",
             "--ro-bind", str(self.app), "/app", "--chdir", "/app",
             *[part for pair in env.items() for part in ("--setenv", *pair)],
             "sh", "-c", f"mkdir -m700 /run/test; exec {launch}timeout 20 qs -p /app/shell"],
            capture_output=True, text=True, timeout=40)
        self.log = re.sub(r"\x1b\[[0-9;]*m", "", out.stdout + out.stderr)
        said = re.search(r"SAYS (\S+) (\S+) (\S+)", self.log)
        assert said, self.log
        assert said[2] == "/app/shell"
        return said[1]

    def kept(self):
        return {p.relative_to(self.store): p.stat().st_mtime_ns for p in self.store.rglob("*.qmlc")}


@pytest.fixture
def tree(tmp_path):
    return Tree(tmp_path)


@real_shell
def test_the_second_start_reads_what_the_first_one_kept(tree):
    assert tree.start() == "one"
    first = tree.kept()
    assert first
    assert tree.start() == "one"
    assert tree.kept() == first, "nothing was compiled again"


@real_shell
def test_changed_code_with_its_old_time_runs_and_so_does_the_version_before_it(tree):
    assert tree.start() == "one"
    old = tree.kept()
    tree.say("two")
    assert tree.start() == "two"
    assert len({p.parts[0] for p in tree.kept()}) == 2, "each version keeps its own folder"
    tree.say("one")
    assert tree.start() == "one"
    assert old.items() <= tree.kept().items(), "going back uses what that version kept"


@real_shell
def test_programs_the_shell_starts_never_see_the_search_path(tree):
    tree.start()
    assert "CHILD HOME=" in tree.log
    assert not re.search(r"CHILD QML", tree.log)


@real_shell
@pytest.mark.parametrize("fault", ["missing", "read-only", "shared", "link", "file"])
def test_a_folder_that_cannot_be_trusted_only_costs_time(tree, fault):
    elsewhere = tree.home / "elsewhere"
    elsewhere.mkdir(mode=0o700)
    if fault == "missing":
        tree.home.chmod(0o500)
    elif fault == "link":
        tree.store.symlink_to("elsewhere")
    elif fault == "file":
        tree.store.write_text("")
    else:
        tree.store.mkdir()
        tree.store.chmod(0o500 if fault == "read-only" else 0o777)
    try:
        assert tree.start() == "one"
    finally:
        tree.home.chmod(0o700)
    assert not list(tree.home.rglob("*.qmlc"))


@real_shell
def test_without_the_launcher_it_runs_as_before_and_reads_no_cache(tree):
    assert tree.start(direct=True) == "one"
    assert not list(tree.home.rglob("*.qmlc"))


def launch(tmp_path, *args, path=None, **env):
    tools = tmp_path / "tools"
    tools.mkdir(exist_ok=True)
    qs = tools / "qs"
    if not qs.exists():
        qs.write_text("#!/bin/sh\n")
        qs.chmod(0o755)
    out = subprocess.run(["sh", path or LAUNCHER, *map(str, args), "sh", "-c", "readlink /proc/$$/fd/8; readlink /proc/$$/fd/9"],
                         env={"PATH": f"{tools}:/usr/bin:/bin", **env}, stdin=subprocess.DEVNULL, capture_output=True, text=True)
    assert not out.stderr, out.stderr
    return out.stdout.split()


@pytest.fixture
def small(tmp_path):
    shell = tmp_path / "shell"
    shell.mkdir()
    (shell / "A.qml").write_text("Item {}\n")
    return shell


def test_each_version_and_each_quickshell_has_its_own_folder(tmp_path, small):
    def ids():
        link, kept = launch(tmp_path, small, tmp_path / "links", tmp_path / "store")
        assert os.readlink(link + "/qs") == str(small)
        assert Path(link).name == Path(kept).name and Path(kept).parent == tmp_path / "store"
        assert Path(kept).stat().st_mode & 0o777 == 0o700
        return Path(kept).name

    seen = [ids()]
    assert ids() == seen[0]
    (small / "A.qml").write_text("Text {}\n")
    seen.append(ids())
    (small / "b.mjs").write_text("export const b = 1;\n")
    seen.append(ids())
    (tmp_path / "tools/qs").write_text("#!/bin/sh\n:\n")
    seen.append(ids())
    assert len(set(seen)) == 4


def test_old_versions_go_and_nothing_else_does(tmp_path, small):
    store = tmp_path / "store"
    store.mkdir(mode=0o700)
    (store / "photos").mkdir()
    old = [store / (str(n) * 16) for n in range(1, 6)]
    for n, folder in enumerate(old):
        folder.mkdir()
        os.utime(folder, (1000 + n, 1000 + n))
    os.utime(store / "photos", (1, 1))
    kept = Path(launch(tmp_path, small, tmp_path / "links", store)[1])
    assert {p for p in store.iterdir()} == {kept, old[4], old[3], store / "photos"}


def test_it_can_be_turned_off(tmp_path, small):
    assert launch(tmp_path, small, tmp_path / "links", tmp_path / "store", KUWAI_QML_CACHE="0") == []
    assert not (tmp_path / "links").exists()


def test_a_link_folder_somebody_else_could_write_is_not_used(tmp_path, small):
    links = tmp_path / "links"
    name = Path(launch(tmp_path, small, links, tmp_path / "store")[0]).name
    (links / name).chmod(0o777)
    assert launch(tmp_path, small, links, tmp_path / "store") == []


def qmldir(shell, *args):
    return subprocess.run([sys.executable, ROOT / "bin/kuwai-qmldir", *args, "--shell", shell], capture_output=True, text=True)


def test_every_component_is_listed():
    done = qmldir(ROOT / "shell", "--check")
    assert done.returncode == 0, done.stdout


def test_a_missing_or_wrong_entry_is_found_and_put_right(tmp_path):
    folder = tmp_path / "shell/services"
    folder.mkdir(parents=True)
    (folder / "One.qml").write_text("pragma Singleton\nimport QtQuick\nQtObject {}\n")
    (folder / "Two.qml").write_text('import QtQuick\nText { text: "\npragma Singleton\n" }\n')
    (folder / "small.qml").write_text("import QtQuick\nItem {}\n")
    shell = tmp_path / "shell"
    assert qmldir(shell).returncode == 1
    assert qmldir(shell, "--write").returncode == 3
    listed = folder / "qmldir"
    assert listed.read_text() == "module qs.services\nsingleton One 1.0 One.qml\nTwo 1.0 Two.qml\n"
    assert qmldir(shell, "--write").returncode == 0
    for wrong in ("module qs.services\nOne 1.0 One.qml\nTwo 1.0 Two.qml\n", "module qs.services\nsingleton One 1.0 One.qml\n"):
        listed.write_text(wrong)
        done = qmldir(shell)
        assert done.returncode == 1 and "shell/services/qmldir" in done.stdout
    (folder / "One.qml").unlink()
    (folder / "Two.qml").unlink()
    assert qmldir(shell, "--write").returncode == 3 and not listed.exists()


def test_every_way_the_shell_starts_uses_the_launcher():
    for path, times in (("bin/kuwai-shell", 2), ("greeter/start", 1), ("lib/kuwai_sandbox_session.py", 1)):
        text = (ROOT / path).read_text()
        assert len(re.findall(r'^\s+qml_cache "|sh "\$SHELL_DIR/qml-cache\.sh"|"sh", str\(launcher\)', text, re.M)) == times, path
    assert "shell_command(" in (ROOT / "lib/kuwai_share_probe.py").read_text()
    for name in ("shell.qml", "greeter.qml"):
        head = (ROOT / "shell" / name).read_text().split("\nimport ", 1)[0].splitlines()
        assert "//@ pragma Env QML_IMPORT_PATH=/proc/self/fd/8" in head
        assert "//@ pragma Env QML_DISK_CACHE_PATH=/proc/self/fd/9" in head


def test_the_password_prompt_keeps_and_reads_no_compiled_code():
    unit = (ROOT / "systemd/kuwai-auth.service").read_text()
    assert "Environment=QML_DISABLE_DISK_CACHE=1" in unit.splitlines()
    unset = re.search(r"^UnsetEnvironment=(.*)$", unit, re.M)[1].split()
    assert {"QML_IMPORT_PATH", "QML2_IMPORT_PATH", "QML_DISK_CACHE", "QML_DISK_CACHE_PATH", "QML_FORCE_DISK_CACHE"} <= set(unset)


def test_the_password_prompt_never_loads_the_nvidia_driver_it_does_not_draw_with():
    unit = (ROOT / "systemd/kuwai-auth.service").read_text()
    assert "Environment=QT_QUICK_BACKEND=software" in unit.splitlines()
    assert "__GLX_VENDOR_LIBRARY_NAME" in re.search(r"^UnsetEnvironment=(.*)$", unit, re.M)[1].split()


def test_the_login_screen_keeps_its_own_where_only_it_can_write():
    install = (ROOT / "greeter/install").read_text()
    assert 'install -d -m700 -o greeter -g greeter "$DEST/cache"' in install
    assert install.index('[ ! -L "$DEST/cache" ]') < install.index('install -d -m700 -o greeter')
    assert '"$ROOT/cache"' in (ROOT / "greeter/start").read_text()
