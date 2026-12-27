"""A long command ending in a kitty pane reaches the notch: kitty's watcher
(home/.config/kitty/kuwai_commands.py), the helper it runs
(bin/kuwai-command-done) and the migration that wires kitty to them
(migrations/0012-kitty-command-done.sh). Every session helper is a stand-in:
`qs` is a script that writes down what it was asked, kitty is a fake boss."""
import json
import os
import runpy
import shutil
import subprocess
import sys
from importlib.machinery import SourceFileLoader
from importlib.util import module_from_spec, spec_from_loader
from pathlib import Path
from types import SimpleNamespace

import pytest

ROOT = Path(__file__).resolve().parents[2]
HELPER = ROOT / "bin/kuwai-command-done"
WATCHER = ROOT / "home/.config/kitty/kuwai_commands.py"
MIGRATION = ROOT / "migrations/0012-kitty-command-done.sh"
RUNNER = ROOT / "bin/kuwai-migrations"
LINE = "globinclude kuwai-commands.conf"
W = "write-file,remove-dir,remove-file,make-char,make-dir,make-reg,make-sock,make-fifo,make-block,make-sym,refer,truncate"


def helper_module():
    loader = SourceFileLoader("kuwai_command_done", str(HELPER))
    mod = module_from_spec(spec_from_loader(loader.name, loader))
    loader.exec_module(mod)
    return mod


def fake_qs(bindir: Path, log: Path, live: str):
    bindir.mkdir(parents=True, exist_ok=True)
    qs = bindir / "qs"
    qs.write_text(f"""#!{sys.executable}
import json, sys
args = sys.argv[1:]
with open({str(log)!r}, "a") as f:
    f.write(json.dumps(args) + "\\n")
if args[:1] == ["list"]:
    print(json.dumps([{{"config_path": {live!r} + "/shell.qml"}}]))
    sys.exit(0)
sys.exit(0 if args[:3] == ["ipc", "-p", {live!r}] else 255)
""")
    qs.chmod(0o755)
    return qs


def clean_env(tmp_path: Path, bindir: Path, **extra) -> dict:
    home = tmp_path / "home"
    home.mkdir(exist_ok=True)
    env = {"PATH": f"{bindir}:/usr/bin:/bin", "HOME": str(home), "LANG": "C.UTF-8",
           "XDG_DATA_HOME": str(home / ".local/share"), "XDG_RUNTIME_DIR": os.environ["XDG_RUNTIME_DIR"]}
    env.update(extra)
    return env


def calls(log: Path):
    return [json.loads(x) for x in log.read_text().splitlines()] if log.exists() else []


def run_helper(env, *args):
    return subprocess.run([str(HELPER), *args], env=env, capture_output=True, text=True, timeout=30,
                          stdin=subprocess.DEVNULL)


DONE = ["done", "--window", "3", "--pid", "4242", "--socket", "unix:/sbx/kitty-4242",
        "--status", "1", "--seconds", "12.04", "--"]


def test_helper_hands_one_json_argument_to_the_shell(tmp_path):
    live = tmp_path / "live/shell"
    live.mkdir(parents=True)
    (live / "shell.qml").write_text("")
    log = tmp_path / "qs.log"
    fake_qs(tmp_path / "bin", log, str(live))
    env = clean_env(tmp_path, tmp_path / "bin", KUWAI_SHELL_DIR=str(live))
    r = run_helper(env, *DONE, "bun", "test", "$(rm -rf ~)", "; echo `id`")
    assert r.returncode == 0, r.stderr
    sent = [c for c in calls(log) if c[:1] == ["ipc"]]
    assert sent[0][:6] == ["ipc", "-p", str(live), "call", "command", "done"] and len(sent[0]) == 7
    assert json.loads(sent[0][6]) == {"window": 3, "pid": 4242, "socket": "unix:/sbx/kitty-4242", "status": 1,
                                      "seconds": 12.0, "command": "bun test $(rm -rf ~) ; echo `id`"}


def test_helper_finds_the_running_shell_when_its_own_isnt(tmp_path):
    live = tmp_path / "elsewhere/shell"
    log = tmp_path / "qs.log"
    fake_qs(tmp_path / "bin", log, str(live))
    env = clean_env(tmp_path, tmp_path / "bin")
    r = run_helper(env, *DONE, "sleep", "12")
    assert r.returncode == 0, r.stderr
    tried = [c[2] for c in calls(log) if c[:1] == ["ipc"]]
    assert tried[0] == str(ROOT / "shell") and tried[-1] == str(live)
    assert ["list", "--all", "--json"] in calls(log)


def test_helper_without_a_shell_misses_it_quietly(tmp_path):
    log = tmp_path / "qs.log"
    fake_qs(tmp_path / "bin", log, str(tmp_path / "nowhere"))
    env = clean_env(tmp_path, tmp_path / "bin")
    r = run_helper(env, *DONE, "x")
    assert r.returncode == 1 and r.stdout == "" and r.stderr == ""


def test_helper_without_qs_does_nothing(tmp_path):
    bindir = tmp_path / "empty"
    bindir.mkdir()
    env = clean_env(tmp_path, bindir)
    env["PATH"] = str(bindir)
    r = subprocess.run([sys.executable, str(HELPER), *DONE, "x"], env=env, capture_output=True, text=True, timeout=30)
    assert r.returncode == 1


@pytest.mark.parametrize("bad", [
    ["--window", "0"], ["--pid", "1"], ["--seconds", "-3"], ["--seconds", "1e9"], ["--status", "99999"],
    ["--socket", "tcp:localhost:9"], ["--socket", "unix:/a b"],
])
def test_helper_refuses_what_isnt_a_finish(tmp_path, bad):
    log = tmp_path / "qs.log"
    fake_qs(tmp_path / "bin", log, str(tmp_path / "x"))
    args = list(DONE)
    i = args.index(bad[0])
    args[i + 1] = bad[1]
    r = run_helper(clean_env(tmp_path, tmp_path / "bin"), *args, "x")
    assert r.returncode == 2 and not calls(log)


def test_helper_cleans_the_command_line():
    m = helper_module()
    assert m.clean_command(["echo", "\x1b[31mred‮\x07", "done\n"]) == "echo [31mred done"
    assert len(m.clean_command(["x" * 5000])) == m.COMMAND_MAX


class Window(SimpleNamespace):
    pass


def watcher(**globs):
    mod = runpy.run_path(str(WATCHER), run_name="__kitty_watcher__")
    mod.update(globs)
    return mod


def boss(focus: bool, socket="unix:/sbx/mykitty-1"):
    ui = SimpleNamespace(ui_state=lambda wid: SimpleNamespace(has_keyboard_focus=focus, is_visible=focus))
    return SimpleNamespace(notification_manager=SimpleNamespace(channel=ui), listening_on=socket)


def finish(mod, b, w, began, ended, status=0, cmd="sleep 12; true"):
    spawned = []
    mod["on_cmd_startstop"](b, w, {"is_start": True, "time": began, "cmdline": cmd, "exit_status": 0})
    return mod["finished"](b, w, {"is_start": False, "time": ended, "cmdline": cmd, "exit_status": status}, spawned.append), spawned


def test_watcher_sends_a_long_command_in_a_pane_you_arent_looking_at(tmp_path):
    mod = watcher()
    w = Window(id=7)
    argv, spawned = finish(mod, boss(False), w, 100.0, 112.5, status=1)
    assert spawned == [argv]
    assert argv[1:] == ["done", "--window", "7", "--pid", str(os.getpid()), "--socket", "unix:/sbx/mykitty-1",
                        "--status", "1", "--seconds", "12.5", "--", "sleep 12; true"]
    assert Path(argv[0]).name == "kuwai-command-done"


def test_watcher_says_nothing_for_the_pane_in_front_of_you_or_a_quick_command():
    mod = watcher()
    assert finish(mod, boss(True), Window(id=1), 100.0, 200.0) == (None, [])
    assert finish(mod, boss(False), Window(id=2), 100.0, 103.0) == (None, [])
    assert mod["finished"](boss(False), Window(id=3), {"time": 500.0, "exit_status": 0}, lambda a: None) is None


def test_watcher_forgets_a_closed_pane():
    mod = watcher()
    w = Window(id=5)
    mod["on_cmd_startstop"](boss(False), w, {"is_start": True, "time": 1.0})
    mod["on_close"](boss(False), w, {})
    assert mod["finished"](boss(False), w, {"time": 100.0, "exit_status": 0}, lambda a: None) is None


def test_watcher_finds_the_helper_through_its_link(tmp_path):
    mod = watcher()
    fake = tmp_path / "kuwai"
    (fake / "home/.config/kitty").mkdir(parents=True)
    (fake / "bin").mkdir()
    real = fake / "home/.config/kitty/kuwai_commands.py"
    real.write_text("")
    helper = fake / "bin/kuwai-command-done"
    helper.write_text("#!/bin/sh\n")
    helper.chmod(0o755)
    link = tmp_path / "cfg/kitty/kuwai_commands.py"
    link.parent.mkdir(parents=True)
    link.symlink_to(real)
    assert mod["helper_path"](here=link, env={}, home=tmp_path / "nohome") == str(helper)
    assert mod["helper_path"](here=tmp_path / "cfg/plain.py", env={"KUWAI_ROOT": str(fake)}, home=tmp_path / "nohome") == str(helper)


def test_watcher_never_breaks_kitty_when_spawning_fails():
    mod = watcher()

    def boom(argv):
        raise OSError("no")

    w = Window(id=9)
    mod["on_cmd_startstop"](boss(False), w, {"is_start": True, "time": 0.0})
    assert mod["finished"](boss(False), w, {"time": 60.0, "exit_status": "x"}, boom) is None


def migrate(tmp_path, *, extra_env=None):
    cfg = tmp_path / "config"
    state = tmp_path / "state"
    env = {"PATH": "/usr/bin:/bin", "HOME": str(tmp_path), "XDG_CONFIG_HOME": str(cfg), "XDG_STATE_HOME": str(state),
           "KUWAI_ROOT": str(ROOT), "XDG_RUNTIME_DIR": os.environ["XDG_RUNTIME_DIR"]}
    env.update(extra_env or {})
    return subprocess.run(["bash", "-euo", "pipefail", str(MIGRATION)], env=env, capture_output=True, text=True, timeout=60)


def test_migration_wires_kitty_once_and_keeps_what_was_there(tmp_path):
    kitty = tmp_path / "config/kitty"
    kitty.mkdir(parents=True)
    conf = kitty / "kitty.conf"
    conf.write_text("include theme.conf\nfont_size 12")
    conf.chmod(0o640)
    r = migrate(tmp_path)
    assert r.returncode == 0, r.stderr
    assert r.stdout.count("\n") == 1 and "notch" in r.stdout
    assert conf.read_text() == "include theme.conf\nfont_size 12\n" + LINE + "\n"
    assert conf.stat().st_mode & 0o777 == 0o640
    for name in ("kuwai-commands.conf", "kuwai_commands.py"):
        assert os.readlink(kitty / name) == str(ROOT / "home/.config/kitty" / name)
    assert (kitty / "kuwai-commands.conf").read_text() == "watcher kuwai_commands.py\n"
    r = migrate(tmp_path)
    assert r.returncode == 0 and r.stdout == ""
    assert conf.read_text().count(LINE) == 1
    manifest = json.loads((tmp_path / "state/kuwai/original/manifest.json").read_text())
    assert manifest["paths"][str(conf)]["kind"] == "file"
    assert manifest["paths"][str(kitty / "kuwai_commands.py")]["kind"] == "absent"


def test_migration_leaves_an_include_of_kuwai_conf_and_your_own_files(tmp_path):
    kitty = tmp_path / "config/kitty"
    kitty.mkdir(parents=True)
    (kitty / "kitty.conf").write_text("include kuwai.conf\n")
    (kitty / "kuwai_commands.py").write_text("mine\n")
    assert migrate(tmp_path).returncode == 0
    assert (kitty / "kitty.conf").read_text() == "include kuwai.conf\n"
    assert (kitty / "kuwai_commands.py").read_text() == "mine\n"
    assert (kitty / "kuwai-commands.conf").is_symlink()


def test_migration_leaves_a_linked_kitty_conf_alone(tmp_path):
    kitty = tmp_path / "config/kitty"
    kitty.mkdir(parents=True)
    dotfiles = tmp_path / "dotfiles.conf"
    dotfiles.write_text("font_size 11\n")
    (kitty / "kitty.conf").symlink_to(dotfiles)
    r = migrate(tmp_path)
    assert r.returncode == 0 and r.stdout == ""
    assert dotfiles.read_text() == "font_size 11\n" and sorted(p.name for p in kitty.iterdir()) == ["kitty.conf"]


def test_migration_without_kitty_does_nothing(tmp_path):
    empty = tmp_path / "nobin"
    empty.mkdir()
    for tool in ("bash", "dirname", "readlink", "cat", "grep", "mkdir"):
        if shutil.which(tool):
            (empty / tool).symlink_to(shutil.which(tool))
    r = migrate(tmp_path, extra_env={"PATH": str(empty)})
    assert r.returncode == 0 and r.stdout == ""
    assert not (tmp_path / "config/kitty").exists()


def landlock():
    try:
        return subprocess.run(["setpriv", "--landlock-access", "fs:" + W, "--", "true"], capture_output=True).returncode == 0
    except FileNotFoundError:
        return False


@pytest.mark.skipif(not landlock(), reason="no Landlock here (setpriv or kernel)")
def test_migration_runs_fenced_and_undoes(tmp_path):
    home = tmp_path / "home"
    mig = tmp_path / "migrations"
    mig.mkdir()
    shutil.copy(MIGRATION, mig / MIGRATION.name)
    kitty = home / ".config/kitty"
    kitty.mkdir(parents=True)
    conf = kitty / "kitty.conf"
    conf.write_text("font_size 12\n")
    env = {k: v for k, v in os.environ.items() if not k.startswith("XDG_") and not k.startswith("KUWAI_")}
    env.update(HOME=str(home), KUWAI_MIGRATIONS_DIR=str(mig), XDG_RUNTIME_DIR=os.environ["XDG_RUNTIME_DIR"])
    r = subprocess.run([str(RUNNER)], env=env, capture_output=True, text=True, timeout=120)
    assert r.returncode == 0, r.stderr
    assert conf.read_text().endswith(LINE + "\n") and (kitty / "kuwai_commands.py").is_symlink()
    r = subprocess.run([str(RUNNER), "--undo", MIGRATION.name], env=env, capture_output=True, text=True, timeout=120)
    assert r.returncode == 0, r.stderr
    assert conf.read_text() == "font_size 12\n"
    assert sorted(p.name for p in kitty.iterdir()) == ["kitty.conf"]


def test_kitty_config_points_at_the_watcher():
    assert (ROOT / "home/.config/kitty/kuwai-commands.conf").read_text() == "watcher kuwai_commands.py\n"
    assert LINE in (ROOT / "home/.config/kitty/kuwai.conf").read_text().splitlines()


def test_watcher_reaches_panes_open_before_a_config_reload():
    mod = watcher()
    old = Window(id=11, watchers=SimpleNamespace(on_cmd_startstop=[], on_close=[]))
    bare = Window(id=12)
    mod["on_load"](SimpleNamespace(all_windows=[old, bare]), {})
    assert old.watchers.on_cmd_startstop == [mod["on_cmd_startstop"]] and old.watchers.on_close == [mod["on_close"]]
    mod["on_load"](SimpleNamespace(all_windows=[old]), {})
    assert len(old.watchers.on_cmd_startstop) == 1
    mod["on_load"](SimpleNamespace(), {})


def test_progress_is_event_driven_and_bound_to_the_reporting_pane(monkeypatch):
    mod = watcher()
    dirty = mod["on_tab_bar_dirty"]
    timers, sent = [], []
    types = SimpleNamespace(monotonic=lambda: 115, add_timer=lambda fn, delay, repeat: timers.append(fn))
    monkeypatch.setitem(sys.modules, "kitty.fast_data_types", types)
    monkeypatch.setitem(sys.modules, "kitty.utils", SimpleNamespace(open_cmd=sent.append))
    b = boss(False)
    p = SimpleNamespace(state=SimpleNamespace(name="set"), percent=31, last_update_at=111)
    w = Window(id=7, progress=p)
    front = Window(id=1)
    data = {"tab_manager": [[front, w]]}
    for _ in range(1000):
        dirty(b, front, data)
    assert not timers and not sent
    mod["on_cmd_startstop"](b, w, {"is_start": True, "time": 100, "cmdline": "cargo build; $secret"})
    for _ in range(100):
        dirty(b, front, data)
    assert len(timers) == 1
    p.percent = 42
    timers.pop()(1)
    assert len(sent) == 1
    notice = json.loads(sent[0][-1])
    assert notice["window"] == 7 and notice["percent"] == 42 and notice["seconds"] == 15
    assert notice["command"] == "cargo" and "$secret" not in str(sent)
    dirty(b, front, data)
    assert not timers
    p.state.name = "indeterminate"
    dirty(b, front, data)
    timers.pop()(2)
    assert json.loads(sent[-1][-1])["percent"] is None
    p.state.name = "set"
    for value in (-1, 101, True, "1", None):
        p.percent = value
        dirty(b, front, data)
    assert not timers
    p.percent = 80
    dirty(b, front, data)
    mod["on_close"](b, w, {})
    timers.pop()(3)
    assert len(sent) == 2
