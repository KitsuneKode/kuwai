"""Unit tests for bin/kuwai-sandbox-session (arguments, bwrap profile, isolation, shims, cleanup)."""
import json
import os
import shutil
import socket
import subprocess
import threading
import sys
import time
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[2]
BIN = ROOT / "bin/kuwai-sandbox-session"
sys.path.insert(0, str(ROOT / "lib"))
import kuwai_leftovers as leftovers  # noqa: E402
import kuwai_sandbox_session as sbx  # noqa: E402


def make_fake_worktree(path):
    (path / "hypr/kuwai").mkdir(parents=True)
    (path / "shell").mkdir(parents=True)
    (path / "hypr/init.lua").write_text("return {}\n", encoding="utf-8")
    (path / "hypr/kuwai/startup.lua").write_text("if os.getenv('KUWAI_SANDBOX_SESSION') then return end\n", encoding="utf-8")
    (path / "shell/shell.qml").write_text("ShellRoot {}\n", encoding="utf-8")
    return path


def test_help_does_not_act(tmp_path):
    base = tmp_path / "ksb"
    env = {**os.environ, "KUWAI_SBX_BASE": str(base)}
    for sub in ([], ["start"], ["stop"], ["input"], ["capture"], ["record"], ["hypr"], ["ipc"], ["logs"], ["wait"], ["doctor"], ["selftest"], ["scenario"]):
        r = subprocess.run([str(BIN), *sub, "--help"], env=env, capture_output=True, text=True, timeout=5)
        assert r.returncode == 0, f"{sub} --help failed: {r.stderr}"
        assert "usage:" in r.stdout.lower()
    assert not base.exists()


def test_monitor_spec_parsing():
    single = sbx.parse_monitors_spec("single")
    assert len(single) == 1
    assert single[0] == {"name": "HEADLESS-1", "w": 1920, "h": 1080, "hz": 60, "scale": 1.0, "x": 0, "y": 0}

    dual = sbx.parse_monitors_spec("dual")
    assert len(dual) == 2
    assert dual[0]["scale"] == 1.25 and dual[0]["x"] == 0
    assert dual[1]["w"] == 2560 and dual[1]["h"] == 1440 and dual[1]["x"] == 1536

    prompt_style = sbx.parse_monitors_spec("2560x1440@1,1920x1080@1.25")
    assert prompt_style[0]["w"] == 2560 and prompt_style[0]["scale"] == 1.0 and prompt_style[0]["hz"] == 60
    assert prompt_style[1]["w"] == 1920 and prompt_style[1]["scale"] == 1.25 and prompt_style[1]["x"] == 2560

    explicit = sbx.parse_monitors_spec("1920x1080@120:1.5+100+50")
    assert explicit[0] == {"name": "HEADLESS-1", "w": 1920, "h": 1080, "hz": 120, "scale": 1.5, "x": 100, "y": 50}

    with pytest.raises(sbx.SandboxError) as exc:
        sbx.parse_monitors_spec("not-a-monitor")
    assert exc.value.code == "bad_monitor_spec"
    assert exc.value.exit_code == 64


def test_bwrap_argv_isolation_profile(tmp_path):
    wt = make_fake_worktree(tmp_path / "wt")
    rt = tmp_path / "rt"
    meta = tmp_path / "meta"
    rt.mkdir()
    meta.mkdir()
    sbx.write_synthetic_passwd_group(meta)
    sbx.write_shims(meta / "shims")
    (meta / "home").mkdir()
    (meta / "sbx.lua").write_text("", encoding="utf-8")

    argv_no_net = sbx.build_bwrap_argv(
        sid="k7q2",
        worktree=wt,
        rt_dir=rt,
        meta_dir=meta,
        render_node_path="/dev/dri/renderD128",
        allow_net=False,
        user_fonts=tmp_path / "no-fonts",
    )
    assert argv_no_net[0] == "bwrap"
    assert "--unshare-all" in argv_no_net
    assert "--share-net" not in argv_no_net
    assert "--die-with-parent" in argv_no_net
    assert "--new-session" in argv_no_net
    assert "--clearenv" in argv_no_net

    joined = " ".join(argv_no_net)
    all_binds = [
        (argv_no_net[i + 1], argv_no_net[i + 2])
        for i, a in enumerate(argv_no_net)
        if a in ("--bind", "--ro-bind", "--dev-bind")
    ]
    tmp_prefix = str(tmp_path) + "/"
    home_str = str(Path.home())
    host_paths = []
    for src, dst in all_binds:
        if src == str(sbx.TOOL_ROOT / "lib") and dst == "/run/sbx-lib":
            continue
        if src == str(tmp_path) or src.startswith(tmp_prefix):
            continue
        assert src != home_str and not src.startswith(home_str + "/"), f"real home leaked into bind: {src} -> {dst}"
        host_paths += [src, dst]
    assert "/run/user" not in joined
    assert "/run/dbus" not in joined
    for path in host_paths:
        assert path != "/var" and not path.startswith("/var/"), f"/var reached the jail: {path}"
    assert "/dev/input" not in joined
    assert "/dev/nvidia" not in joined
    assert "/dev/dri/card" not in joined
    assert "renderD129" not in joined
    assert "--dev-bind /dev " not in joined

    dev_binds = [(argv_no_net[i + 1], argv_no_net[i + 2]) for i, a in enumerate(argv_no_net) if a == "--dev-bind"]
    assert dev_binds == [("/dev/dri/renderD128", "/dev/dri/renderD128")]

    ro_binds = [(argv_no_net[i + 1], argv_no_net[i + 2]) for i, a in enumerate(argv_no_net) if a == "--ro-bind"]
    assert (str(wt), str(wt)) in ro_binds

    env_pairs = {argv_no_net[i + 1]: argv_no_net[i + 2] for i, a in enumerate(argv_no_net) if a == "--setenv"}
    assert env_pairs["KUWAI_SANDBOX_SESSION"] == "k7q2"
    assert "KUWAI_SANDBOX" not in env_pairs
    assert env_pairs["KUWAI_GPU"] == "intel"
    assert env_pairs["XDG_RUNTIME_DIR"] == "/run/k"
    assert env_pairs["PATH"].startswith("/run/sbx-bin:")
    for forbidden in ("SSH_AUTH_SOCK", "DBUS_SESSION_BUS_ADDRESS", "WAYLAND_DISPLAY", "DISPLAY", "PIPEWIRE_REMOTE"):
        assert forbidden not in env_pairs

    argv_net = sbx.build_bwrap_argv(
        sid="k7q2",
        worktree=wt,
        rt_dir=rt,
        meta_dir=meta,
        render_node_path="/dev/dri/renderD128",
        allow_net=True,
        user_fonts=tmp_path / "no-fonts",
    )
    assert "--share-net" in argv_net


def test_shell_env_mirrors_the_unit_and_takes_only_shell_variables():
    import re
    unit = (ROOT / "bin/kuwai-shell").read_text(encoding="utf-8")
    assert re.search(r'MALLOC_CONF:-' + re.escape(sbx.SHELL_MALLOC_CONF) + r'\}', unit)
    assert sbx.parse_shell_env(["MALLOC_CONF=prof:true", "QSG_INFO=1", "QV4_MM_STATS=1"]) == {
        "MALLOC_CONF": "prof:true", "QSG_INFO": "1", "QV4_MM_STATS": "1"}
    for bad in ("LD_PRELOAD=/tmp/x.so", "PATH=/tmp", "QT_PLUGIN_PATH=/tmp", "QML_IMPORT_PATH=/tmp", "QT_X Y=1", "MALLOC_CONF"):
        with pytest.raises(sbx.SandboxError) as e:
            sbx.parse_shell_env([bad])
        assert e.value.code == "bad_shell_env" and e.value.exit_code == 64
    assert not sbx.shell_env_key("LD_LIBRARY_PATH") and sbx.shell_env_key("QML_DISABLE_DISK_CACHE")


def test_memory_scenario_reads_the_sandbox_shell_only():
    import kuwai_sandbox_scenarios as scn
    assert "memory" in scn.SCENARIOS
    assert scn.shell_memory_mb(os.getpid()) > 0
    with pytest.raises(scn.ScenarioFailed):
        scn.shell_pid("zz9q")


def test_the_memory_budget_grows_with_each_screen_and_no_further():
    import kuwai_sandbox_scenarios as scn
    one = scn.MEMORY_START_MB
    assert scn.memory_over("started", one, one, 1) == one
    assert scn.memory_over("started", one + scn.MEMORY_SCREEN_MB, one, 2) == one + scn.MEMORY_SCREEN_MB
    with pytest.raises(scn.ScenarioFailed, match="1 screen; want"):
        scn.memory_over("started", one + 0.1, one, 1)
    assert one < scn.MEMORY_WARM_MB
    assert scn.Sandbox("a", "b", ".").fresh is False


def test_a_service_that_started_twice_is_named_once():
    twice = 'WTried to register singleton twice for the same file QUrl("qs:@/qs/services/Agents.qml")'
    assert sbx.start_faults(["INFO: Configuration Loaded"]) == []
    assert sbx.start_faults([twice, twice, "Component creation is recursing"]) == ["Agents started twice", "a service was left half started"]


def test_the_player_that_ignores_pause_is_a_scenario():
    import ast
    import kuwai_sandbox_scenarios as scn
    assert scn.SCENARIOS["live-no-answer"] is scn.scenario_live_no_answer
    ast.parse(scn.DEAF_PLAYER)


def test_keyboard_walk_uses_real_binds_and_judges_each_stop():
    import re
    import kuwai_sandbox_scenarios as scn
    assert "keyboard-walk" in scn.SCENARIOS
    binds = (ROOT / "hypr/kuwai/binds.lua").read_text()
    have = set()
    for mods, key in re.findall(r'bind\(S \.\. "((?: \+ [A-Z]+)*) \+ ([^"]+)"', binds):
        parts = ["SUPER"] + [m.strip() for m in mods.split("+") if m.strip()]
        have.add("+".join(sorted(parts)) + "|" + key.strip().upper())
    if 'bind("CTRL + SHIFT + Escape"' in binds:
        have.add("CTRL+SHIFT|ESCAPE")
    assert sum(not panel.get("ipc") for panel in scn.WALK_PANELS) >= 13
    for panel in scn.WALK_PANELS:
        if panel.get("ipc"):
            assert "chord" not in panel, panel
            continue
        *mods, key = panel["chord"].split("+")
        assert "+".join(sorted(mods)) + "|" + key.upper() in have, panel
    scn._good_stop("x", {"name": "Close", "shown": True, "ring": True})
    for bad in ({"name": "", "shown": True, "ring": True}, {"name": "a", "shown": False, "ring": True}, {"name": "a", "shown": True, "ring": False}):
        with pytest.raises(scn.ScenarioFailed):
            scn._good_stop("x", bad)


def test_sun_path_length_guard(tmp_path):
    long_base = tmp_path / ("a" * 40)
    with pytest.raises(sbx.SandboxError) as exc:
        sbx.check_sun_path_budget(long_base / "k7q2")
    assert exc.value.code == "unqualified"
    assert exc.value.exit_code == 2
    assert exc.value.extra["projected_bytes"] >= sbx.SUN_PATH_LIMIT


def test_missing_render_node_returns_unqualified_fast(tmp_path):
    if not Path("/usr/share/glvnd/egl_vendor.d/50_mesa.json").is_file():
        pytest.skip("needs Mesa's EGL vendor file, checked before the render node")
    wt = make_fake_worktree(tmp_path / "wt")
    empty_dri = tmp_path / "empty-dri"
    empty_dri.mkdir()
    base = tmp_path / "k"
    tools = tmp_path / "tools"
    tools.mkdir()
    for name in ("bwrap", "Hyprland", "hyprctl", "grim", "wtype", "dbus-daemon", "setpriv", "qs"):
        (tools / name).write_text("#!/bin/sh\nexit 1\n", encoding="utf-8")
        (tools / name).chmod(0o755)
    env = {**os.environ, "KUWAI_SBX_BASE": str(base), "KUWAI_SBX_DRI_DIR": str(empty_dri),
           "PATH": str(tools) + os.pathsep + os.environ.get("PATH", "")}
    t0 = time.monotonic()
    r = subprocess.run([str(BIN), "start", "--worktree", str(wt)], env=env, capture_output=True, text=True, timeout=5)
    elapsed = time.monotonic() - t0
    assert r.returncode == 2
    assert elapsed < 3.0
    data = json.loads(r.stdout)
    assert data["ok"] is False
    assert data["error"]["code"] == "unqualified"
    assert "render node" in data["error"]["message"].lower()


def test_refuses_forged_id_and_symlinked_live_socket(tmp_path, monkeypatch):
    base = tmp_path / "ksb"
    base.mkdir(mode=0o700)
    env = {**os.environ, "KUWAI_SBX_BASE": str(base)}

    for bad_id in ("../live", "a/b", "NOPE!", "missing"):
        r = subprocess.run([str(BIN), "input", bad_id, "key", "Return"], env=env, capture_output=True, text=True, timeout=5)
        assert r.returncode == 1
        data = json.loads(r.stdout)
        assert data["ok"] is False
        assert data["error"]["code"] == "no_such_sandbox"

    outside = tmp_path / "live.sock"
    srv = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
    srv.bind(str(outside))
    try:
        rt_dir = base / "k7q2"
        meta_dir = base / "k7q2.d"
        rt_dir.mkdir(mode=0o700)
        meta_dir.mkdir(mode=0o700)
        leftovers.claim(rt_dir)
        leftovers.claim(meta_dir)
        (rt_dir / "ctl.sock").symlink_to(outside)
        (meta_dir / "state.json").write_text(
            json.dumps({"id": "k7q2", "wayland_display": "wayland-1", "hypr_instance": "sig"}),
            encoding="utf-8",
        )
        with pytest.raises(sbx.SandboxError) as exc:
            sbx.load_live_sandbox(base, "k7q2")
        assert exc.value.code == "not_a_sandbox_socket"

        (rt_dir / "ctl.sock").unlink()
        (rt_dir / "ctl.sock").write_text("not a socket", encoding="utf-8")
        with pytest.raises(sbx.SandboxError) as exc2:
            sbx.load_live_sandbox(base, "k7q2")
        assert exc2.value.code == "not_a_sandbox_socket"

        real_lstat = os.lstat

        def foreign_lstat(p):
            st = real_lstat(p)
            if str(p) == str(meta_dir):
                return os.stat_result((st.st_mode, st.st_ino, st.st_dev, st.st_nlink, st.st_uid + 1, st.st_gid, st.st_size, st.st_atime, st.st_mtime, st.st_ctime))
            return st

        monkeypatch.setattr(os, "lstat", foreign_lstat)
        with pytest.raises(sbx.SandboxError) as exc3:
            sbx.verify_sandbox_owner(meta_dir, rt_dir)
        assert exc3.value.code == "not_a_sandbox_socket"
    finally:
        srv.close()


def test_hypr_query_allowlist_and_untrusted_capping():
    assert sbx._validate_hypr_query("monitors")[0] == ["monitors"]
    assert sbx._validate_hypr_query("monitors", "all")[0] == ["monitors", "all"]
    assert sbx._validate_hypr_query("getoption", "general:border_size")[0] == ["getoption", "general:border_size"]

    for denied in ("eval", "repl", "dispatch", "keyword", "kill", "output", "plugin", "setprop", "reload"):
        with pytest.raises(sbx.SandboxError) as exc:
            sbx._validate_hypr_query(denied)
        assert exc.value.code == "hypr_query_not_allowed"

    long_title = "x" * 200
    san = sbx._sanitize_hypr_result("clients", [{"address": "0x1", "class": "kitty", "title": long_title}])
    assert "title" not in san[0]
    assert len(san[0]["title_untrusted"]) == sbx.UNTRUSTED_CAP
    assert san[0]["title_untrusted"].endswith("…")


def test_shims_log_blocked_and_exec_inside_jail(tmp_path):
    shims = tmp_path / "shims"
    rt = tmp_path / "rt"
    rt.mkdir()
    sbx.write_shims(shims)
    env = {"PATH": f"{shims}:/usr/bin:/bin", "XDG_RUNTIME_DIR": str(rt)}

    r1 = subprocess.run([str(shims / "systemctl"), "reboot"], env=env, capture_output=True, text=True)
    assert r1.returncode == 1
    r2 = subprocess.run([str(shims / "loginctl"), "poweroff"], env=env, capture_output=True, text=True)
    assert r2.returncode == 1
    r3 = subprocess.run([str(shims / "systemd-run"), "--user", "--slice=app.slice", "--", "/usr/bin/echo", "inside-ok"], env=env, capture_output=True, text=True)
    assert r3.returncode == 0
    assert r3.stdout.strip() == "inside-ok"

    lines = [json.loads(l) for l in (rt / "blocked.jsonl").read_text().splitlines()]
    assert [x["tool"] for x in lines] == ["systemctl", "loginctl"]
    assert lines[0]["argv"] == ["reboot"]
    assert lines[1]["argv"] == ["poweroff"]


def test_bootstrap_lua_and_fake_home_seeding(tmp_path):
    wt = make_fake_worktree(tmp_path / "wt")
    lua = sbx.render_bootstrap_lua(wt, sbx.parse_monitors_spec("single"), xwayland=False)
    assert f'KUWAI_ROOT = "{wt}"' in lua
    assert "disable_logs = false" in lua
    assert 'allow("/usr/bin/grim", "screencopy")' in lua
    assert 'allow("/usr/bin/wtype", "input-capture")' in lua
    assert 'output = "WAYLAND-1", disabled = true' in lua
    assert "xwayland = { enabled = false }" in lua
    assert "python3[.0-9]*" not in lua
    assert 'allow("/usr/bin/python3[.0-9]*", "screencopy")' in sbx.render_bootstrap_lua(wt, sbx.parse_monitors_spec("single"), film=True)

    home = tmp_path / "fake-home"
    sbx.seed_fake_home(home, wt)
    settings = json.loads((home / ".config/kuwai/settings.json").read_text())
    assert settings["screensaverWhen"] == "off"
    assert settings["idleLockAc"] == 0
    assert settings["idleSleepBattery"] == 0
    assert not (home / ".local/state/kuwai/channel").exists()


def test_a_greeter_session_starts_without_lang_and_with_the_users_locale_conf(tmp_path):
    wt = make_fake_worktree(tmp_path / "wt")
    rt, meta = tmp_path / "rt", tmp_path / "meta"
    rt.mkdir()
    meta.mkdir()
    (meta / "home").mkdir()
    conf = tmp_path / "locale.conf"
    conf.write_text("LANG=en_IN.UTF-8\n")
    sbx.seed_locale_conf(meta / "home", conf)
    assert (meta / "home/.config/locale.conf").read_text() == "LANG=en_IN.UTF-8\n"

    def env_of(**kw):
        argv = sbx.build_bwrap_argv(sid="k7q2", worktree=wt, rt_dir=rt, meta_dir=meta, render_node_path="/dev/dri/renderD128", user_fonts=tmp_path / "no-fonts", **kw)
        return {argv[i + 1]: argv[i + 2] for i, a in enumerate(argv) if a == "--setenv"}

    assert env_of()["LANG"] == "C.UTF-8"
    assert "LANG" not in env_of(lang=None)
    with pytest.raises(sbx.SandboxError):
        sbx.seed_locale_conf(meta / "home", tmp_path)


def test_opt_shows_one_application_folder_read_only(tmp_path):
    (tmp_path / "google").mkdir()
    (tmp_path / "away").symlink_to("/etc")
    assert sbx.opt_binds(["google"], tmp_path) == [("--ro-bind", tmp_path / "google")]
    assert sbx.opt_binds(None) == []
    for name in ("away", "missing", "..", "google/../..", "", "/etc"):
        with pytest.raises(sbx.SandboxError):
            sbx.opt_binds([name], tmp_path)


def test_reap_dead_and_idempotent_stop_and_concurrency_cap(tmp_path):
    base = tmp_path / "ksb"
    base.mkdir(mode=0o700)
    dead = subprocess.Popen(["true"])
    dead.wait()
    for name in ("dead1", "dead1.d"):
        d = base / name
        d.mkdir()
        (d / leftovers.OWNER).write_text(f"{dead.pid} 1\n", encoding="utf-8")

    live_d = base / "live1.d"
    live_rt = base / "live1"
    live_d.mkdir()
    live_rt.mkdir()
    leftovers.claim(live_d)
    leftovers.claim(live_rt)
    (live_d / "state.json").write_text(
        json.dumps({"id": "live1", "worktree": str(tmp_path), "created_at": time.time(), "ready": True}),
        encoding="utf-8",
    )

    gone = sbx.reap_dead_sandboxes(base)
    assert str(base / "dead1") in gone and str(base / "dead1.d") in gone
    assert live_d.exists() and live_rt.exists()

    env = {**os.environ, "KUWAI_SBX_BASE": str(base), "KUWAI_SBX_MAX": "1"}
    r_stop = subprocess.run([str(BIN), "stop", "zzzz"], env=env, capture_output=True, text=True, timeout=5)
    assert r_stop.returncode == 0
    stop_data = json.loads(r_stop.stdout)
    assert stop_data["ok"] is True and stop_data["already"] is True

    wt = make_fake_worktree(tmp_path / "wt")
    r_cap = subprocess.run([str(BIN), "start", "--worktree", str(wt)], env=env, capture_output=True, text=True, timeout=5)
    assert r_cap.returncode == 1
    cap_data = json.loads(r_cap.stdout)
    assert cap_data["ok"] is False
    assert cap_data["error"]["code"] == "too_many_sandboxes"
    assert cap_data["error"]["running"][0]["id"] == "live1"


def _fake_sandbox_with_ctl(base, sid, reply):
    rt, meta = base / sid, base / f"{sid}.d"
    rt.mkdir(mode=0o700)
    meta.mkdir(mode=0o700)
    leftovers.claim(meta)
    leftovers.claim(rt)
    (meta / "state.json").write_text(json.dumps({"id": sid, "captures": []}), encoding="utf-8")
    srv = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
    srv.bind(str(rt / "ctl.sock"))
    srv.listen(1)

    def serve():
        conn, _ = srv.accept()
        conn.recv(65536)
        conn.sendall((json.dumps(reply) + "\n").encode())
        conn.close()
        srv.close()

    threading.Thread(target=serve, daemon=True).start()
    return rt


@pytest.mark.parametrize("name_kind", ["absolute", "traversal", "symlink"])
def test_capture_never_moves_a_host_file_named_by_the_jail(tmp_path, name_kind):
    short = tmp_path / "s"
    short.mkdir(mode=0o700)
    try:
        victim = tmp_path / "secret.png"
        victim.write_bytes(b"\x89PNG\r\n\x1a\nPRIVATE")
        if name_kind == "absolute":
            reply_name = str(victim)
        elif name_kind == "traversal":
            reply_name = "../../" + str(victim).lstrip("/")
        else:
            reply_name = ".cap-0123456789ab.png"
        rt = _fake_sandbox_with_ctl(short, "evil", {"ok": True, "tmp_png": reply_name, "ms": 1})
        if name_kind == "symlink":
            (rt / reply_name).symlink_to(victim)
        out = tmp_path / "stolen.png"
        env = {**os.environ, "KUWAI_SBX_BASE": str(short)}
        r = subprocess.run([str(BIN), "capture", "evil", "--out", str(out)], env=env, capture_output=True, text=True, timeout=10)
        data = json.loads(r.stdout)
        assert data["ok"] is False and r.returncode != 0
        assert victim.read_bytes().endswith(b"PRIVATE")
        assert not out.exists()
    finally:
        shutil.rmtree(short, ignore_errors=True)


def test_reap_only_touches_sandbox_named_folders(tmp_path):
    base = tmp_path / "shared"
    base.mkdir()
    dead = subprocess.Popen(["true"])
    dead.wait()
    foreign = base / "Some Folder.old"
    foreign.mkdir()
    (foreign / leftovers.OWNER).write_text(f"{dead.pid} 1\n", encoding="utf-8")
    old = base / "notes"
    old.mkdir()
    os.utime(old, (time.time() - 30 * 3600, time.time() - 30 * 3600))
    sbx.reap_dead_sandboxes(base)
    assert foreign.exists() and old.exists()


def test_translate_jail_runtime_path_stays_inside_rt_dir(tmp_path):
    rt = tmp_path / "rt"
    log_dir = rt / "quickshell/by-id/abc"
    log_dir.mkdir(parents=True)
    log_file = log_dir / "log.qslog"
    log_file.write_text("ok", encoding="utf-8")
    outside = tmp_path / "secret.log"
    outside.write_text("secret", encoding="utf-8")
    (rt / "escape.log").symlink_to(outside)

    assert sbx.translate_jail_runtime_path(rt, "/run/k/quickshell/by-id/abc/log.qslog") == str(log_file.resolve())
    assert sbx.translate_jail_runtime_path(rt, "/run/k/../../etc/passwd") == ""
    assert sbx.translate_jail_runtime_path(rt, "/run/k/escape.log") == ""
    assert sbx.translate_jail_runtime_path(rt, "/etc/passwd") == ""
    assert sbx.translate_jail_runtime_path(rt, "") == ""


def test_wait_timeout_cap_and_settled_validation(tmp_path):
    env = {**os.environ, "KUWAI_SBX_BASE": str(tmp_path / "ksb")}
    for bad in ("0", "-1", "121", "999"):
        r = subprocess.run([str(BIN), "wait", "k7q2", "--layer", "kuwai-island", "--timeout", bad], env=env, capture_output=True, text=True, timeout=5)
        assert r.returncode == 64
        data = json.loads(r.stdout)
        assert data["ok"] is False and data["error"]["code"] == "bad_timeout"

    r_gone = subprocess.run([str(BIN), "wait", "k7q2", "--layer", "kuwai-island", "--settled", "--gone"], env=env, capture_output=True, text=True, timeout=5)
    assert r_gone.returncode == 64
    assert json.loads(r_gone.stdout)["error"]["code"] == "usage"

    r_ms = subprocess.run([str(BIN), "wait", "k7q2", "--settle-ms", "10"], env=env, capture_output=True, text=True, timeout=5)
    assert r_ms.returncode == 64
    assert json.loads(r_ms.stdout)["error"]["code"] == "bad_settle_ms"

    r_none = subprocess.run([str(BIN), "wait", "k7q2"], env=env, capture_output=True, text=True, timeout=5)
    assert r_none.returncode == 64
    assert json.loads(r_none.stdout)["error"]["code"] == "usage"


def test_poll_until_settled_waits_for_stable_geometry():
    frames = [
        [],
        [{"output": "HEADLESS-1", "namespace": "kuwai-island", "x": 700, "y": 0, "w": 200, "h": 40}],
        [{"output": "HEADLESS-1", "namespace": "kuwai-island", "x": 650, "y": 0, "w": 300, "h": 120}],
        [{"output": "HEADLESS-1", "namespace": "kuwai-island", "x": 600, "y": 0, "w": 400, "h": 240}],
        [{"output": "HEADLESS-1", "namespace": "kuwai-island", "x": 600, "y": 0, "w": 400, "h": 240}],
        [{"output": "HEADLESS-1", "namespace": "kuwai-island", "x": 600, "y": 0, "w": 400, "h": 240}],
        [{"output": "HEADLESS-1", "namespace": "kuwai-island", "x": 600, "y": 0, "w": 400, "h": 240}],
        [{"output": "HEADLESS-1", "namespace": "kuwai-island", "x": 600, "y": 0, "w": 400, "h": 240}],
    ]
    now = [0.0]
    idx = [0]

    def fake_clock():
        return now[0]

    def fake_sleep(dt):
        now[0] += dt

    def sample():
        f = frames[min(idx[0], len(frames) - 1)]
        idx[0] += 1
        return sbx._wait_geometry_signature(f, [], layer_ns="kuwai-island")

    ok, settled_ms, total_ms = sbx._poll_until_settled(
        sample, settle_ms=160, timeout_s=2.0, poll_s=0.04, clock=fake_clock, sleeper=fake_sleep
    )
    assert ok is True
    assert settled_ms >= 160
    assert total_ms >= 280

    stop = [False]
    idx2 = [0]

    def always_moving():
        idx2[0] += 1
        if idx2[0] >= 3:
            stop[0] = True
        return (("HEADLESS-1", "kuwai-island", idx2[0], 0, 400, 240),)

    ok2, _, _ = sbx._poll_until_settled(
        always_moving, settle_ms=160, timeout_s=2.0, stop_check=lambda: stop[0], poll_s=0.04, clock=fake_clock, sleeper=fake_sleep
    )
    assert ok2 is False


def test_launch_matching_prefers_pid_descendant_or_class():
    unrelated = {"address": "0x2", "pid": 999, "class": "other"}
    child = {"address": "0x3", "pid": 502, "class": "kitty"}
    parents = {502: 500}

    def fake_descends(pid, anc):
        return pid == anc or parents.get(pid) == anc

    assert sbx._match_launched_client([unrelated], {"0x1"}, 500, False, None, descends_fn=fake_descends) is None
    assert sbx._match_launched_client([unrelated, child], {"0x1"}, 500, False, None, descends_fn=fake_descends) == child
    assert sbx._match_launched_client([unrelated, child], {"0x1"}, 500, False, "kitty", descends_fn=fake_descends) == child
    assert sbx._match_launched_client([unrelated], {"0x1"}, 500, False, "kitty", descends_fn=fake_descends) is None
    assert sbx._match_launched_client([unrelated], {"0x1"}, 500, True, None, descends_fn=fake_descends) == unrelated


def test_act_runs_only_kuwai_act_subcommands_inside_the_sandbox():
    import kuwai_sandbox_session as sbx
    args = sbx.build_parser().parse_args(["act", "k7q2", "--stdin", "{}", "plan", "-"])
    assert args.cmd == "act" and args.argv == ["plan", "-"] and args.stdin == "{}"
    assert "apply" in sbx.ACT_SUBCOMMANDS and "mcp" not in sbx.ACT_SUBCOMMANDS
    assert "act-nav" in __import__("kuwai_sandbox_scenarios").SCENARIOS
