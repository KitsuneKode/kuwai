"""kuwai on Omarchy, stage 0: one platform seam, one fenced adapter, and every Omarchy branch inert on Arch."""
import importlib.machinery
import importlib.util
import json
import os
import shutil
import subprocess
import sys
import time
from pathlib import Path
from types import SimpleNamespace

import pytest

ROOT = Path(__file__).resolve().parents[1]
GOOD = 'mode = "dark"\naccent = "#7aa2f7"\nbackground = "#1a1b26"\nforeground = "#a9b1d6"\n'


def load(name, rel):
    loader = importlib.machinery.SourceFileLoader(name, str(ROOT / rel))
    spec = importlib.util.spec_from_loader(name, loader)
    mod = importlib.util.module_from_spec(spec)
    loader.exec_module(mod)
    return mod


def fake(bin_dir, name, body):
    p = bin_dir / name
    p.write_text("#!/bin/bash\n" + body)
    p.chmod(0o755)
    return p


def base_env(tmp_path, **extra):
    env = {"PATH": os.environ.get("PATH", "/usr/bin:/bin"), "HOME": str(tmp_path / "home"), "LANG": "C.UTF-8"}
    for k, v in extra.items():
        if v is not None:
            env[k] = str(v)
    return env


@pytest.fixture
def marker(tmp_path):
    m = tmp_path / "share" / "bootstrap.lua"
    m.parent.mkdir(parents=True)
    m.write_text("-- fixture\n")
    return m


def platform_of(env):
    r = subprocess.run(["sh", "-c", '. "$1"; kuwai_platform; platform_is omarchy && echo yes || echo no', "sh",
                        str(ROOT / "lib/platform.sh")], env=env, capture_output=True, text=True, check=True)
    return r.stdout.split()


def test_platform_sh_reads_the_marker_and_omarchy_path(tmp_path, marker):
    assert platform_of(base_env(tmp_path)) == ["arch", "no"]
    assert platform_of(base_env(tmp_path, OMARCHY_PATH="/usr/share/x", KUWAI_PLATFORM_MARKER=tmp_path / "nope")) == ["arch", "no"]
    assert platform_of(base_env(tmp_path, KUWAI_PLATFORM_MARKER=marker)) == ["arch", "no"]
    assert platform_of(base_env(tmp_path, OMARCHY_PATH="/usr/share/x", KUWAI_PLATFORM_MARKER=marker)) == ["omarchy", "yes"]
    assert platform_of(base_env(tmp_path, KUWAI_PLATFORM="omarchy")) == ["omarchy", "yes"]
    assert platform_of(base_env(tmp_path, KUWAI_PLATFORM="arch", OMARCHY_PATH="/x", KUWAI_PLATFORM_MARKER=marker)) == ["arch", "no"]
    assert platform_of(base_env(tmp_path, KUWAI_PLATFORM="gentoo")) == ["arch", "no"]


def test_the_three_seams_agree_on_the_marker():
    lua = (ROOT / "hypr/kuwai/core.lua").read_text()
    sh = (ROOT / "lib/platform.sh").read_text()
    qml = (ROOT / "shell/services/Platform.qml").read_text()
    path = "/usr/share/omarchy/default/hypr/bootstrap.lua"
    for text in (lua, sh, qml):
        assert path in text and "OMARCHY_PATH" in text and "KUWAI_PLATFORM" in text


@pytest.mark.parametrize("platform,synced", [("arch", True), ("omarchy", False)])
def test_greeter_sync_stays_off_on_omarchy(tmp_path, platform, synced):
    dest = tmp_path / "greeter"
    dest.mkdir()
    env = base_env(tmp_path, KUWAI_PLATFORM=platform, KUWAI_GREETER_DIR=dest, KUWAI_SYSROOT=tmp_path / "sys")
    r = subprocess.run([str(ROOT / "greeter/sync")], env=env, capture_output=True, text=True, timeout=10)
    assert r.returncode == 0
    assert ("kuwai greeter:" in r.stderr) is synced


def ratchet(root, *args):
    return subprocess.run([sys.executable, str(ROOT / "bin/kuwai-omarchy-ratchet"), *args],
                          env={**os.environ, "KUWAI_RATCHET_ROOT": str(root)}, capture_output=True, text=True)


def test_ratchet_passes_on_this_tree():
    r = subprocess.run([sys.executable, str(ROOT / "bin/kuwai-omarchy-ratchet"), "--check"], capture_output=True, text=True)
    assert r.returncode == 0, r.stdout + r.stderr


def test_ratchet_fences_omarchy_names_into_the_adapter(tmp_path):
    (tmp_path / "docs/design").mkdir(parents=True)
    (tmp_path / "docs/design/omarchy-baseline.json").write_text("{}\n")
    svc = tmp_path / "shell/services"
    svc.mkdir(parents=True)
    (tmp_path / "hypr/kuwai").mkdir(parents=True)
    (svc / "Omarchy.qml").write_text('Item { property string p: "/etc/pam.d/omarchy-lock-password" }\n')
    (svc / "Idle.qml").write_text("Item {\n    // Omarchy's stay-awake, in a comment\n    property bool held: Platform.omarchy && Omarchy.stayAwake\n}\n")
    (tmp_path / "hypr/kuwai/startup.lua").write_text('if K.platform ~= "omarchy" then\nend\n')
    assert ratchet(tmp_path, "--check").returncode == 0
    (svc / "Notifs.qml").write_text('Item { function f(h) { return h["omarchy-exec-argv"]; } }\n')
    r = ratchet(tmp_path, "--check")
    assert r.returncode == 1 and "shell/services/Notifs.qml" in r.stdout
    (tmp_path / "docs/design/omarchy-baseline.json").write_text('{"shell/services/Notifs.qml": 1}\n')
    assert ratchet(tmp_path, "--check").returncode == 0
    (svc / "Notifs.qml").write_text('Item { function f(h) { return h["omarchy-exec-argv"] || h["omarchy-glyph"]; }\n function g() { return "omarchy"; } }\n')
    assert ratchet(tmp_path, "--check").returncode == 1, "a budget is a ceiling"
    (svc / "Notifs.qml").write_text("Item {}\n")
    ratchet(tmp_path, "--update")
    assert json.loads((tmp_path / "docs/design/omarchy-baseline.json").read_text()) == {}, "--update only lowers"


@pytest.fixture
def adapter_bin(tmp_path):
    b = tmp_path / "bin"
    b.mkdir()
    fake(b, "systemd-run", 'while [ "$1" != -- ]; do shift; done; shift; exec "$@"\n')
    fake(b, "xdg-terminal-exec", 'while [ "$1" != -- ]; do shift; done; shift; exec "$@" </dev/null\n')
    fake(b, "omarchy", 'echo "$*" >"$HOME/omarchy.args"; exit "${FAKE_RC:-0}"\n')
    (tmp_path / "home").mkdir(exist_ok=True)
    return b


@pytest.mark.parametrize("rc", [0, 3])
def test_adapter_runs_omarchy_update_in_a_terminal_and_reports_its_status(tmp_path, adapter_bin, rc):
    env = base_env(tmp_path, PATH=f"{adapter_bin}:/usr/bin:/bin", FAKE_RC=rc, KUWAI_OMARCHY_UPDATE_WAIT=20)
    r = subprocess.run(["bash", str(ROOT / "lib/omarchy.sh"), "update", str(tmp_path / "status")], env=env, timeout=30)
    assert r.returncode == rc
    assert (tmp_path / "home/omarchy.args").read_text().strip() == "update"


def test_adapter_stops_when_omarchy_declines_or_terminal_exits(tmp_path, adapter_bin):
    upstream_bin = tmp_path / "upstream/bin"
    upstream_bin.mkdir(parents=True)
    fake(upstream_bin, "omarchy-update-confirm", "exit 1\n")
    fake(adapter_bin, "omarchy", "if omarchy-update-confirm; then exit 9; fi\n")
    env = base_env(tmp_path, PATH=f"{adapter_bin}:/usr/bin:/bin", OMARCHY_PATH=upstream_bin.parent)
    cmd = ["bash", str(ROOT / "lib/omarchy.sh"), "update", str(tmp_path / "status")]
    assert subprocess.run(cmd, env=env, timeout=10).returncode == 1
    fake(adapter_bin, "xdg-terminal-exec", "exit 0\n")
    assert subprocess.run(cmd, env=env, timeout=10).returncode == 126


def test_adapter_update_without_omarchy_or_a_terminal(tmp_path, adapter_bin):
    (adapter_bin / "omarchy").unlink()
    env = base_env(tmp_path, PATH=f"{adapter_bin}:/usr/bin:/bin")
    assert subprocess.run(["bash", str(ROOT / "lib/omarchy.sh"), "update", str(tmp_path / "s")], env=env).returncode == 127
    fake(adapter_bin, "omarchy", "exit 0\n")
    (adapter_bin / "xdg-terminal-exec").unlink()
    empty = tmp_path / "empty"
    empty.mkdir()
    for tool in ("bash", "rm", "sleep", "head", "systemd-run"):
        src = shutil.which(tool, path=f"{adapter_bin}:/usr/bin:/bin")
        (empty / tool).symlink_to(src)
    (empty / "omarchy").symlink_to(adapter_bin / "omarchy")
    env = base_env(tmp_path, PATH=str(empty))
    assert subprocess.run([str(empty / "bash"), str(ROOT / "lib/omarchy.sh"), "update", str(tmp_path / "s")], env=env).returncode == 126


@pytest.fixture
def updater(tmp_path, monkeypatch):
    mod = load("stage0_updater", "bin/kuwai-update")
    for name in ("LOG_DIR", "RUNTIME", "CACHE", "AUR_DIR"):
        monkeypatch.setattr(mod, name, str(tmp_path / name.lower()))
    monkeypatch.setattr(mod, "EVENTS", str(tmp_path / "events.jsonl"))
    monkeypatch.setattr(mod, "APPROVED", str(tmp_path / "approved.json"))
    monkeypatch.setattr(mod, "TRUSTED", str(tmp_path / "trusted.json"))
    monkeypatch.setattr(mod, "HELD", str(tmp_path / "held.json"))
    monkeypatch.setattr(mod.os, "statvfs", lambda p: SimpleNamespace(f_bavail=10 ** 9, f_frsize=4096))
    monkeypatch.setattr(mod, "sh", lambda cmd, **kw: SimpleNamespace(stdout="", returncode=0))
    monkeypatch.setattr(mod.shutil, "which", lambda x: None)
    monkeypatch.setattr(mod, "expected_plan", lambda hold=(): ["linux 7.3-1"])
    mod.calls, mod.opened, mod.handed = [], {}, []

    class FakeRoot:
        def __init__(self, R):
            self.helper, self.p, self.prompts, self.transaction = True, True, 1, ["linux 7.3-1"]

        def open(self, binding=None):
            mod.opened = dict(binding or {})
            return 0

        def run(self, op, **kw):
            mod.calls.append(op)
            return 1 if op == "deps" else 0

        def close(self):
            pass
    monkeypatch.setattr(mod, "Root", FakeRoot)
    monkeypatch.setattr(mod, "helper_ok", lambda: True)
    mod.missing_deps = lambda d: (["meson"], [], True)
    mod.clone = lambda pkg: ("/nowhere", "a" * 40)
    mod.prepare_recipe = lambda d, pkg, head: d
    mod.save(mod.TRUSTED, ["fixture"])

    def done():
        evs = [json.loads(l) for l in open(mod.EVENTS)]
        return [e for e in evs if e["e"] == "done"][-1]
    mod.done = done
    return mod


def test_platform_helper_follows_the_seam(updater, monkeypatch):
    monkeypatch.setenv("KUWAI_PLATFORM", "omarchy")
    assert updater.platform() == "omarchy"
    monkeypatch.setenv("KUWAI_PLATFORM", "arch")
    assert updater.platform() == "arch"


def test_arch_upgrades_through_pacman_as_before(updater, monkeypatch):
    monkeypatch.setenv("KUWAI_PLATFORM", "arch")
    monkeypatch.setattr(updater, "hand_off_repo", lambda R: updater.handed.append(1) or 0)
    updater.run_locked(["--repo", "--aur", "fixture"])
    assert updater.handed == []
    assert updater.calls[:2] == ["upgrade", "deps"]
    assert "upgrade" in updater.opened


@pytest.mark.parametrize("rc", [0, 1])
def test_omarchy_hands_repo_packages_to_its_updater_and_keeps_the_aur_review(updater, monkeypatch, rc):
    monkeypatch.setenv("KUWAI_PLATFORM", "omarchy")
    monkeypatch.setattr(updater, "hand_off_repo", lambda R: updater.handed.append(1) or rc)
    code = updater.run_locked(["--repo", "--aur", "fixture"])
    done = updater.done()
    assert updater.handed == [1]
    assert "upgrade" not in updater.calls, "kuwai never runs pacman -Syu on Omarchy"
    assert "upgrade" not in updater.opened
    assert done["phases"][0] == {"id": "repo", "ok": rc == 0, "by": "system"}
    if rc == 0:
        assert updater.calls[0] == "deps" and updater.opened.get("install") == ["fixture"]
    else:
        assert code == 1 and updater.calls == [] and done["ok"] is False


def look_env(tmp_path, **extra):
    env = base_env(tmp_path, XDG_STATE_HOME=tmp_path / "state", XDG_CACHE_HOME=tmp_path / "cache",
                   XDG_CONFIG_HOME=tmp_path / "config", XDG_DATA_HOME=tmp_path / "data", XDG_RUNTIME_DIR=tmp_path / "run", **extra)
    return env


def follow(env):
    r = subprocess.run([sys.executable, str(ROOT / "bin/kuwai-look"), "follow-omarchy", "--no-apply"],
                       env=env, capture_output=True, text=True, timeout=60)
    return r.returncode, json.loads(r.stdout) if r.stdout.strip() else {}


def test_theme_follows_omarchy_one_way_with_a_loop_guard(tmp_path, marker):
    colors = tmp_path / "config/omarchy/current/theme/colors.toml"
    colors.parent.mkdir(parents=True)
    colors.write_text(GOOD)
    rc, out = follow(look_env(tmp_path))
    assert rc == 1 and out["skipped"] == "platform", "arch: nothing is read"
    assert not (tmp_path / "data/kuwai-data/themes/omarchy-current").exists()

    on = look_env(tmp_path, OMARCHY_PATH="/usr/share/x", KUWAI_PLATFORM_MARKER=marker)
    rc, out = follow({**on, "KUWAI_THEME_ORIGIN": "kuwai"})
    assert rc == 0 and out["skipped"] == "loop", "a change kuwai started never comes back as an Omarchy one"

    rc, out = follow(on)
    assert rc == 0 and out["origin"] == "omarchy" and out["imported"] == "omarchy-current"
    assert (tmp_path / "data/kuwai-data/themes/omarchy-current/palette.toml").is_file()
    state = json.loads((tmp_path / "state/kuwai/look/state.json").read_text())
    assert state["theme"] == "omarchy-current"

    rc, out = follow(on)
    assert rc == 0 and out["skipped"] == "unchanged"
    colors.write_text(GOOD.replace("#7aa2f7", "#ff9e64"))
    rc, out = follow(on)
    assert rc == 0 and "skipped" not in out


def test_look_hooks_say_where_a_change_came_from(tmp_path, monkeypatch):
    look = load("stage0_look", "bin/kuwai-look")
    hooks = tmp_path / "hooks"
    hooks.mkdir()
    fake(hooks, "10-origin", f'printf "%s\\n" "$KUWAI_THEME_ORIGIN" >>{tmp_path}/origins\n')
    monkeypatch.setattr(look, "CUSTOM_HOOKS", str(hooks))
    monkeypatch.delenv("KUWAI_THEME_ORIGIN", raising=False)
    assert look.run_user_hooks({}) == []
    monkeypatch.setenv("KUWAI_THEME_ORIGIN", "omarchy")
    assert look.run_user_hooks({}) == []
    assert (tmp_path / "origins").read_text().split() == ["kuwai", "omarchy"]


def sleepguard(tmp_path, window_us):
    b = tmp_path / "bin"
    b.mkdir()
    fake(b, "setpriv", 'while [ "$1" != -- ]; do shift; done; shift; exec "$@"\n')
    fake(b, "systemd-inhibit", 'while [ "${1#--}" != "$1" ]; do shift; done; exec "$@"\n')
    fake(b, "busctl", f'echo "t {window_us}"\n')
    fake(b, "gdbus", "echo \"/org/freedesktop/login1: org.freedesktop.login1.Manager.PrepareForSleep (true,)\"\n"
                     "sleep 0.1\necho \"/org/freedesktop/login1: org.freedesktop.login1.Manager.PrepareForSleep (false,)\"\nsleep 0.2\n")
    fake(b, "systemctl", "exit 0\n")
    fake(b, "notify-send", f'printf "%s\\n" "$*" >>{tmp_path}/told\n')
    fake(b, "date", 'echo $(( RANDOM * 1000000000000 ))\n')
    kuwai = fake(b, "kuwai", "exec sleep 60\n")
    env = base_env(tmp_path, PATH=f"{b}:/usr/bin:/bin")
    t0 = time.monotonic()
    r = subprocess.run(["bash", str(ROOT / "bin/kuwai-sleepguard"), str(kuwai)], env=env, timeout=60, capture_output=True, text=True)
    return r, time.monotonic() - t0


def test_sleepguard_keeps_a_reserve_and_ignores_the_wall_clock(tmp_path):
    r, took = sleepguard(tmp_path, 2_500_000)
    told = (tmp_path / "told").read_text()
    assert "still isn" in told, "a lock that never comes is reported after wake"
    assert 2.4 < took < 4.6, f"two waits of 1.5 s (2.5 s less a 1 s reserve), not of the whole window: {took:.2f}s"


MALLOC = "narenas:2,tcache_max:4096,background_thread:true,dirty_decay_ms:1000,muzzy_decay_ms:0,thp:never"


def test_the_shell_and_the_prompt_tune_jemalloc_not_glibc():
    shell = (ROOT / "bin/kuwai-shell").read_text()
    assert "GLIBC_TUNABLES" not in shell, "Quickshell allocates with jemalloc, which ignores glibc's tunables"
    assert shell.count("${MALLOC_CONF:-" + MALLOC + "}") == 2, "both launches (the unit and the legacy one)"
    assert "Environment=MALLOC_CONF=" + MALLOC in (ROOT / "systemd/kuwai-auth.service").read_text()


@pytest.mark.skipif(not shutil.which("qs"), reason="needs Quickshell")
def test_quickshell_reads_every_key_of_the_setting():
    ok = subprocess.run(["qs", "--version"], env={**os.environ, "MALLOC_CONF": MALLOC}, capture_output=True, text=True, timeout=20)
    bad = subprocess.run(["qs", "--version"], env={**os.environ, "MALLOC_CONF": "kuwai_not_a_key:1"}, capture_output=True, text=True, timeout=20)
    if "<jemalloc>" not in bad.stderr:
        pytest.skip("this Quickshell is not linked with jemalloc")
    assert "<jemalloc>" not in ok.stderr, ok.stderr


def test_omarchy_overlay_install_and_rollback_round_trip(tmp_path):
    cfg = tmp_path / "config"
    stable = tmp_path / "stable"
    home = tmp_path / "home"
    (cfg / "hypr").mkdir(parents=True)
    (stable / "hypr/templates").mkdir(parents=True)
    (stable / "hypr/templates/follow-system-theme").write_text("#!/bin/sh\n")
    orig_lua = "-- original omarchy hyprland.lua\nrequire('default.hypr.omarchy')\n"
    (cfg / "hypr/hyprland.lua").write_text(orig_lua)
    old_dropin = cfg / "systemd/user/kuwai-shell.service.d/50-omarchy-fallback.conf"
    old_dropin.parent.mkdir(parents=True)
    old_dropin.write_text("[Unit]\nOnFailure=omarchy-fallback-shell.service\n")

    env = base_env(tmp_path, HOME=home, XDG_CONFIG_HOME=cfg, XDG_DATA_HOME=tmp_path / "data")
    script = f"""
set -euo pipefail
REPO="{ROOT}"
CFG="{cfg}"
STABLE="{stable}"
DRY=0
step() {{ :; }}
ok() {{ :; }}
userbus() {{ return 1; }}
place() {{
    if [ "$1" = "-s" ]; then
        mkdir -p "$(dirname "$3")"
        ln -sf "$2" "$3"
    else
        mkdir -p "$(dirname "$2")"
        cp -f "$1" "$2"
    fi
}}
. "{ROOT / 'lib/omarchy.sh'}"
adapter_install
"""
    r = subprocess.run(["bash", "-c", script], env=env, capture_output=True, text=True, check=True)
    assert r.returncode == 0
    assert "kuwai/hypr/hyprland.lua" in (cfg / "hypr/hyprland.lua").read_text()
    assert (cfg / "kuwai/omarchy-hyprland.lua.bak").read_text() == orig_lua
    shims = [stable / "bin/compat" / n for n in ("omarchy-launch-shell", "omarchy-restart-shell", "omarchy-shell")]
    for shim in shims:
        assert os.access(shim, os.X_OK)
        target = shim.read_text().split('}/kuwai/')[1].split('"')[0]
        assert os.access(ROOT / target, os.X_OK), f"{shim.name} starts something that doesn't exist"
    assert not old_dropin.exists(), "an earlier release's reference to a unit nobody ships goes"
    assert (cfg / "systemd/user/owed.service").is_symlink()

    r2 = subprocess.run(
        ["bash", str(ROOT / "lib/omarchy.sh"), "overlay-off"],
        env={**env, "CFG": str(cfg), "STABLE": str(stable), "DRY": "1"},
        capture_output=True,
        text=True,
        check=True,
    )
    assert r2.returncode == 0
    assert (cfg / "hypr/hyprland.lua").read_text() == orig_lua
    assert not (cfg / "kuwai/omarchy-hyprland.lua.bak").exists()
    assert not any(shim.exists() for shim in shims)
    assert not (cfg / "systemd/user/owed.service").exists()


class Bridge:
    """A copy of the command bridge beside a fake kuwai-ctl, hyprctl, playerctl and systemctl that only write down what they were asked."""

    def __init__(self, tmp_path):
        self.root = tmp_path / "kuwai"
        self.log = tmp_path / "log"
        self.bin = tmp_path / "fakes"
        for d in (self.root / "bin", self.root / "lib/omarchy-bin", self.bin, tmp_path / "home", tmp_path / "omarchy/bin"):
            d.mkdir(parents=True, exist_ok=True)
        shutil.copy(ROOT / "lib/omarchy-bin/omarchy-shell", self.root / "lib/omarchy-bin/omarchy-shell")
        fake(self.root / "bin", "kuwai-ctl", 'echo "ctl $*" >>"$LOG"\ncase "$*" in\n'
             '"ipc lock state") echo "$LOCK" ;;\n"ipc lock status") echo \'{"secure":false,"requested":false}\' ;;\n'
             '"ipc notifs isDnd") echo false ;;\n"ipc notifs toggleDnd") echo true ;;\nesac\n')
        fake(self.bin, "hyprctl", 'echo "hyprctl $*" >>"$LOG"\n')
        fake(self.bin, "playerctl", 'echo "playerctl $*" >>"$LOG"\n')
        fake(self.bin, "systemctl", 'exit "${KUWAI_DOWN:-0}"\n')
        fake(tmp_path / "omarchy/bin", "omarchy-shell", 'echo "real $*"\n')
        self.env = {"PATH": f"{self.bin}:/usr/bin:/bin", "HOME": str(tmp_path / "home"), "LANG": "C.UTF-8", "LOG": str(self.log),
                    "LOCK": "unlocked", "OMARCHY_PATH": str(tmp_path / "omarchy")}

    def __call__(self, *args, **env):
        self.log.write_text("")
        r = subprocess.run([str(self.root / "lib/omarchy-bin/omarchy-shell"), *args], env={**self.env, **env},
                           capture_output=True, text=True, timeout=10)
        return r.returncode, r.stdout.strip(), self.log.read_text().splitlines()


@pytest.fixture
def bridge(tmp_path):
    return Bridge(tmp_path)


@pytest.mark.parametrize("args,did", [
    (("shell", "toggle", "omarchy.menu", '{"menu":"root"}'), "ctl ipc island toggle launcher"),
    (("shell", "summon", "omarchy.menu", '{"menu":"system"}'), "ctl ipc island open power"),
    (("shell", "toggle", "omarchy.menu"), "ctl ipc island toggle launcher"),
    (("shell", "toggle", "omarchy.menu", '{"mode":"keybindings"}'), 'hyprctl dispatch hl.dsp.global("kuwai:keys")'),
    (("shell", "toggle", "omarchy.menu", '{"menu":"theme"}'), 'hyprctl dispatch hl.dsp.global("kuwai:themes")'),
    (("shell", "toggle", "omarchy.emojis"), 'hyprctl dispatch hl.dsp.global("kuwai:emoji")'),
    (("shell", "toggle", "omarchy.monitor"), "ctl ipc island settings displays"),
    (("omarchy.agents", "open"), "ctl ipc island open agents"),
    (("shell", "toggle", "omarchy.menu", '{"menu":"capture"}'), "ctl ipc island launch screenshot"),
    (("lock", "lock"), "ctl lock"),
    (("notifications", "act"), "ctl ipc notifs openLatest"),
    (("media", "playPause"), "playerctl play-pause"),
])
def test_omarchys_shell_calls_reach_kuwai(bridge, args, did):
    rc, _, log = bridge(*args)
    assert rc == 0 and log[-1] == did


def test_the_calls_scripts_read_answer_as_omarchys_shell_does(bridge):
    assert bridge("shell", "ping")[:2] == (0, "ok")
    assert bridge("shell", "ping", LOCK="")[0] == 1, "a shell that doesn't answer isn't ready"
    assert json.loads(bridge("lock", "status")[1]) == {"secure": False, "requested": False}
    assert bridge("notifications", "isDnd")[1] == "off"
    assert bridge("notifications", "toggleDnd")[1] == "on"


def test_a_picker_kuwai_cannot_show_fails_at_once_and_quiet_calls_stay_quiet(bridge):
    rc, out, log = bridge("shell", "summon", "omarchy.menu", '{"prompt":"Format","options":["jpg"],"doneFile":"/x"}')
    assert (rc, out, log) == (1, "", [])
    assert bridge("shell", "switchBackground", "/x", "")[0] == 1, "Omarchy then links the picture itself"
    assert bridge("-q", "omarchy.indicators", "refresh") == (0, "", [])


def test_without_kuwai_the_real_shell_answers(bridge):
    assert bridge("-q", "shell", "ping", KUWAI_DOWN="3")[:2] == (0, "real -q shell ping")


def test_restarting_omarchys_shell_restarts_kuwai_and_never_while_locked(tmp_path):
    root = tmp_path / "kuwai"
    here = root / "lib/omarchy-update-bin"
    here.mkdir(parents=True)
    (root / "bin").mkdir()
    shutil.copy(ROOT / "lib/omarchy-update-bin/omarchy-restart-shell", here)
    fake(root / "bin", "kuwai-shell", 'echo "$PATH"\n')
    fakes = tmp_path / "fakes"
    fakes.mkdir()
    fake(fakes, "omarchy-hyprland-session-locked", 'exit "$FREE"\n')
    run = lambda path, free: subprocess.run([str(here / "omarchy-restart-shell")], capture_output=True, text=True, timeout=10,
                                            env={"PATH": path, "HOME": str(tmp_path), "FREE": free})
    plain = f"{fakes}:/usr/bin:/bin"
    assert run(plain, "1").stdout.strip() == plain, "called from a terminal the PATH stays whole"
    assert run(f"{here}:{plain}", "1").stdout.strip() == plain, "inside an update its stand-ins go"
    locked = run(plain, "0")
    assert locked.returncode == 1 and locked.stdout == ""


def test_an_update_never_asks_for_the_password_again_for_packages_kuwai_reviews():
    run = lambda *a: subprocess.run([str(ROOT / "lib/omarchy-update-bin/omarchy-update-aur-pkgs"), *a], capture_output=True, text=True,
                                    env={"PATH": "/usr/bin:/bin"}, timeout=10)
    pending = run("--pending")
    assert pending.returncode == 1 and pending.stdout == "" and "kuwai" in pending.stderr
    assert run().returncode == 0
