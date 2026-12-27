"""kuwai's shell runs as kuwai-shell.service, and only that keeps it running.

2026-11-21: a crash left the shell to Quickshell's own handler, which came
back as ~/.config/quickshell (an old prototype) with the old run's helpers
still attached; a `killall qs` left no shell at all and the password prompt
gave up for good. These pin the unit, the client that starts it, and the rule
that what the shell opens for you lives outside the shell's cgroup.
"""
import json
import os
import re
import shlex
import shutil
import socket
import subprocess
import time

import pytest
from pathlib import Path

REPO = Path(__file__).resolve().parents[2]


def unit(name):
    keys = {}
    for line in (REPO / "systemd" / name).read_text().splitlines():
        if "=" in line and not line.lstrip().startswith("#"):
            k, v = line.split("=", 1)
            keys.setdefault(k.strip(), []).append(v.strip())
    return keys


def test_the_unit_restarts_the_shell_and_owns_everything_it_started():
    u = unit("kuwai-shell.service")
    assert u["Restart"] == ["always"] and u["RestartSec"] == ["1"]
    assert u["KillMode"] == ["control-group"] and u["KillSignal"] == ["SIGKILL"]
    assert u["SuccessExitStatus"] == ["SIGKILL"], "a restart's own SIGKILL must not fire OnFailure (the fallback cancels the start)"
    assert "QS_DISABLE_CRASH_HANDLER=1" in u["Environment"]
    assert "KUWAI_SHELL_UNIT=1" in u["Environment"]
    assert u["OnFailure"] == ["kuwai-shell-broken.service"]
    assert u.get("RestartMode") == ["direct"]
    assert u.get("LogRateLimitIntervalSec") == ["30s"]
    assert u.get("LogRateLimitBurst") == ["2000"]
    assert u["EnvironmentFile"] == ["-%t/kuwai/shell.env"]
    assert all(cmd.endswith("--run'") for cmd in u["ExecStart"])
    assert "WantedBy" not in u, "started by kuwai-shell after Hyprland's environment is in, never on its own"


def test_the_fallback_gives_way_to_the_shell():
    u = unit("kuwai-shell-broken.service")
    assert u["Conflicts"] == ["kuwai-shell.service"]
    assert all(cmd.endswith("--broken'") for cmd in u["ExecStart"])


def test_the_password_prompt_never_gives_up_for_good():
    u = unit("kuwai-auth.service")
    assert u["StartLimitIntervalSec"] == ["0"]
    assert u["RestartMaxDelaySec"] == ["30"]


def test_install_and_migration_link_both_units():
    units = re.search(r"^UNITS=\((.*)\)$", (REPO / "install.sh").read_text(), re.M).group(1).split()
    assert "kuwai-shell.service" in units and "kuwai-shell-broken.service" in units
    mig = (REPO / "migrations/0003-shell-as-a-service.sh").read_text()
    assert "kuwai-shell.service kuwai-shell-broken.service" in mig and "daemon-reload" in mig


def test_voxtypes_folder_exists_before_the_shell_watches_it():
    head = (REPO / "bin/kuwai-shell").read_text().split("\nKUWAI=", 1)[0]
    assert '(umask 077; mkdir -p "$RT/kuwai" "$RT/voxtype")' in head
    sandbox = (REPO / "lib/kuwai_sandbox_session.py").read_text()
    assert 'for sub in ("kuwai", "voxtype"):\n        (rt_dir / sub).mkdir(mode=0o700, exist_ok=True)' in sandbox


def test_the_shell_runs_in_the_foreground_under_the_unit():
    src = (REPO / "bin/kuwai-shell").read_text()
    run = re.search(r"^run\(\) \{(.*?)^\}", src, re.S | re.M).group(1)
    assert 'exec qs -p "$SHELL_DIR"\n' in run
    assert " -d" not in run


def test_a_restart_asked_from_inside_the_shell_outlives_it():
    src = (REPO / "bin/kuwai-shell").read_text()
    body = re.search(r"^start_unit\(\) \{(.*?)^\}", src, re.S | re.M).group(1)
    assert body.index("inside_unit") < body.index("systemctl --user restart")
    assert "exec systemd-run --user" in body


APP_PROGRAMS = r'(?:xdg-open|gio|satty|swappy|mpv|imv|loupe|gimp)'
OPENS_APP = re.compile(
    r'execDetached\(\[\s*"xdg-open"|openUrlExternally\(|\b(?:entry|found|modelData)\.execute\(\)'
    + r'|\.command\s*=\s*\[[^\]]*"' + APP_PROGRAMS + '"'
    + r'|createObject\([^\n]*\bcommand:\s*\[[^\]]*"' + APP_PROGRAMS + '"'
)
PROCESS_RUNS_APP = re.compile(r'\bcommand:\s*\[[^\]]*"' + APP_PROGRAMS + '"')


def process_blocks(text):
    for m in re.finditer(r"\bProcess\s*\{", text):
        depth, i = 0, m.end() - 1
        while i < len(text):
            depth += {"{": 1, "}": -1}.get(text[i], 0)
            if depth == 0:
                break
            i += 1
        yield text.count("\n", 0, m.start()) + 1, text[m.start():i + 1]


def apps_opened_in_the_shell(files):
    found = []
    for f in files:
        text = f.read_text()
        name = f.relative_to(REPO) if f.is_relative_to(REPO) else f.name
        for i, line in enumerate(text.splitlines(), 1):
            if OPENS_APP.search(line):
                found.append(f"{name}:{i}: {line.strip()[:100]}")
        for i, block in process_blocks(text):
            if PROCESS_RUNS_APP.search(block):
                found.append(f"{name}:{i}: a Process runs an app")
    return found


def test_what_the_shell_opens_for_you_goes_through_apps():
    found = apps_opened_in_the_shell(f for f in sorted((REPO / "shell").rglob("*.qml")) if f.name != "Apps.qml")
    assert not found, "opened inside the shell's cgroup (a restart would close it); use Apps.open/run/launch:\n" + "\n".join(found)


def test_the_lint_sees_a_process_that_runs_an_app(tmp_path):
    cases = {
        "assigned.qml": 'Process { id: annotate }\nfunction f() { annotate.command = ["satty", "--filename", src]; annotate.running = true; }\n',
        "declared.qml": 'Process {\n    id: opener\n    command: ["xdg-open", root.path]\n}\n',
        "created.qml": 'const p = jumper.createObject(root, { command: ["systemd-run", "--user", "--", "xdg-open", u] });\n',
    }
    for name, body in cases.items():
        f = tmp_path / name
        f.write_text(body)
        assert apps_opened_in_the_shell([f]), name
    data = tmp_path / "data.qml"
    data.write_text('return { name: "Zoom", command: ["xdg-open", "zoommtg://x"] };\nApps.run(h.command);\n')
    assert not apps_opened_in_the_shell([data]), "a handler's argv handed to Apps.run is not a launch"


def test_a_link_opened_in_an_app_from_the_clipboard_outlives_the_shell():
    src = (REPO / "shell/services/Clipboard.qml").read_text()
    body = src[src.index("function openWith("):src.index("function editIn(")]
    assert "Apps.run(h.command)" in body
    assert "createObject" not in body, "mpv, Cider, Vesktop and Zoom would close with the next shell restart"


def test_apps_never_writes_what_it_opens_into_the_journal():
    src = (REPO / "shell/services/Apps.qml").read_text()
    assert '"--description=kuwai: opened from the shell"' in src
    assert '"--slice=app.slice"' in src
    assert '"--property=StandardOutput=null", "--property=StandardError=null"' in src, "an app's own output (URLs, tokens) stays out of the journal"


def env_line(value):
    script = REPO / "bin/kuwai-shell"
    fn = re.search(r"^env_value\(\) \{.*?^\}", script.read_text(), re.S | re.M).group(0)
    return subprocess.run(["bash", "-c", fn + '\nenv_value K "$1"', "x", value], capture_output=True, text=True).stdout


def test_the_environment_file_quotes_what_it_writes():
    assert env_line('/a b/"c"\\d') == 'K="/a b/\\"c\\"\\\\d"\n'
    assert env_line("two\nlines") == ""


def stub(path, body):
    path.write_text("#!/bin/bash\n" + body + "\n")
    path.chmod(0o755)


@pytest.mark.parametrize(("migration", "update"), [
    ("exit 0", ""), ("exec sleep 60", ""), ("exit 0", "hung"), ("exit 0", "healthy"),
])
def test_the_client_imports_hyprland_and_restarts_the_unit(tmp_path, migration, update):
    root = tmp_path / "kuwai"
    (root / "bin").mkdir(parents=True)
    (root / "lib").mkdir()
    (root / "shell").mkdir()
    shutil.copy(REPO / "shell/qml-cache.sh", root / "shell/qml-cache.sh")
    shutil.copy(REPO / "bin/kuwai-shell", root / "bin/kuwai-shell")
    shutil.copy(REPO / "lib/hyde.sh", root / "lib/hyde.sh")
    stub(root / "bin/kuwai-migrate", migration)
    stub(root / "bin/kuwai", "exit 0")
    rt = tmp_path / "run"
    (rt / "kuwai").mkdir(parents=True)
    (rt / "hypr/live").mkdir(parents=True)
    sock = socket.socket(socket.AF_UNIX)
    sock.bind(str(rt / "hypr/live/.socket.sock"))
    stray = subprocess.Popen(["sleep", "60"])
    calls = tmp_path / "calls"
    fake = tmp_path / "fakebin"
    fake.mkdir()
    log_dir = rt / "quickshell/by-id/new"
    stub(fake / "systemctl", f"""echo "systemctl $*" >>{calls}
case "$*" in
  "--user cat kuwai-shell.service") exit 0 ;;
  "--user show -p MainPID --value kuwai-shell.service") echo 4242 ;;
  "--user show-environment") echo HYPRLAND_INSTANCE_SIGNATURE=old; cat {tmp_path}/manager-env 2>/dev/null ;;
  "--user restart kuwai-shell.service")
    mkdir -p {log_dir}
    printf 'Launching config: "%s/shell/shell.qml"\\nConfiguration Loaded\\n' {root} >{log_dir}/log.qslog ;;
esac
exit 0""")
    stub(fake / "qs", f"echo '{json.dumps([{'pid': 4242}, {'pid': stray.pid}])}'")
    stub(fake / "busctl", "echo 'u 4242'")
    stub(fake / "dbus-update-activation-environment",
         f'echo "import $*" >>{calls}; echo "KUWAI_ENV_STAMP=$KUWAI_ENV_STAMP" >{tmp_path}/manager-env')
    stub(fake / "hyprctl", f'''echo "hyprctl $*" >>{calls}
cmd=${{2#*\\[==\\[}}; cmd=${{cmd%\\]==\\]*}}
eval "$cmd"''')
    shutil.copy(REPO / "bin/kuwai-session-env", root / "bin/kuwai-session-env")
    env = {**os.environ, "PATH": f"{fake}:{os.environ['PATH']}", "XDG_RUNTIME_DIR": str(rt),
           "HOME": str(tmp_path), "XDG_STATE_HOME": str(tmp_path / "state"), "XDG_CACHE_HOME": str(tmp_path / "cache"),
           "XDG_CONFIG_HOME": str(tmp_path / "config"), "HYPRLAND_INSTANCE_SIGNATURE": "live",
           "KUWAI_SHELL_ENV": "QV4_MM_STATS=1", "SHAZAM_DUP_WINDOW": "0"}
    env.pop("KUWAI_SHELL_LEGACY", None)
    env.pop("KUWAI_HANDOFF_ID", None)
    if update:
        (root / ".git").mkdir()
        (root / ".git/kuwai-update-pending").touch()
        env["KUWAI_SHELL_SETTLE"] = "0.1"
        ipc = "exit 124" if update == "hung" else "echo unlocked"
        stub(fake / "qs", f'if [ "$1" = ipc ]; then {ipc}; else echo \'[]\'; fi')
    try:
        began = time.monotonic()
        r = subprocess.run([root / "bin/kuwai-shell"], env=env, capture_output=True, text=True, timeout=30)
        if update:
            assert (r.returncode == 0) == (update == "healthy"), r.stderr
            return
        assert r.returncode == 0, r.stderr
        assert time.monotonic() - began < 15, "a hung migration delays the shell by its deadline at most"
        lines = calls.read_text().splitlines()
        imported = next(i for i, line in enumerate(lines) if line.startswith("import "))
        restarted = lines.index("systemctl --user restart kuwai-shell.service")
        assert imported < restarted, "Hyprland's environment goes in before the shell starts"
        assert any(line.startswith("hyprctl dispatch hl.dsp.exec_cmd(") for line in lines[:imported]), "through Hyprland"
        assert "HYPRLAND_INSTANCE_SIGNATURE" in lines[imported].split() and "SHAZAM_DUP_WINDOW" in lines[imported].split()
        assert lines.index("systemctl --user reset-failed kuwai-shell.service kuwai-shell-broken.service") < restarted
        written = (rt / "kuwai/shell.env").read_text()
        assert f'KUWAI_SHELL_ROOT="{root}"' in written and 'KUWAI_SHELL_ENV="QV4_MM_STATS=1"' in written
        stray.wait(timeout=5)
        assert stray.returncode == -9, "a shell started outside the unit is stopped"
    finally:
        stray.kill()
        sock.close()


@pytest.mark.parametrize("dies", [False, True], ids=["slow", "died"])
def test_without_the_unit_a_slow_shell_is_waited_for_and_a_dead_one_replaced(tmp_path, dies):
    root, rt, fake = tmp_path / "kuwai", tmp_path / "run", tmp_path / "fakebin"
    for folder in (root / "bin", root / "lib", root / "shell", rt / "kuwai", fake):
        folder.mkdir(parents=True)
    shutil.copy(REPO / "bin/kuwai-shell", root / "bin/kuwai-shell")
    shutil.copy(REPO / "lib/hyde.sh", root / "lib/hyde.sh")
    shutil.copy(REPO / "shell/qml-cache.sh", root / "shell/qml-cache.sh")
    stub(root / "bin/kuwai-migrate", "exit 0")
    stub(root / "bin/kuwai", "exit 0")
    launches, asked, log_dir = tmp_path / "launches", tmp_path / "asked", rt / "quickshell/by-id/new"
    shell = subprocess.Popen(["sleep", "60"])
    stub(fake / "systemctl", '[ "$2" = cat ] && exit 1; exit 0')
    stub(fake / "pkill", "exit 1")
    stub(fake / "pgrep", "exit 1")
    stub(fake / "sleep", "exec /usr/bin/sleep 0.002")
    stub(fake / "qs", f"""started=$(wc -l 2>/dev/null <{launches} || echo 0)
if [ "$1" = list ]; then
  if [ "$started" -gt {int(dies)} ]; then echo '[{{"pid": {shell.pid}}}]'; else echo '[]'; fi
  exit 0
fi
echo launch >>{launches}
mkdir -p {log_dir}
printf 'Launching config: "%s/shell/shell.qml"\\n' {root} >{log_dir}/log.qslog""")
    stub(fake / "busctl", f"""[ -e {launches} ] || exit 1
echo >>{asked}
[ "$(wc -l <{asked})" -gt 100 ] && echo 'u {shell.pid}'""")
    env = {**os.environ, "PATH": f"{fake}:{os.environ['PATH']}", "XDG_RUNTIME_DIR": str(rt), "HOME": str(tmp_path),
           "XDG_STATE_HOME": str(tmp_path / "state"), "XDG_CACHE_HOME": str(tmp_path / "cache"),
           "XDG_CONFIG_HOME": str(tmp_path / "config")}
    env.pop("HYPRLAND_INSTANCE_SIGNATURE", None)
    try:
        r = subprocess.run([root / "bin/kuwai-shell"], env=env, capture_output=True, text=True, timeout=60)
        assert r.returncode == 0, r.stderr
        assert len(launches.read_text().splitlines()) == 1 + dies
        assert shell.poll() is None, "the shell that is still starting is left alone"
        assert (rt / "kuwai/shell.pid").read_text().strip() == str(shell.pid)
    finally:
        shell.kill()
        shell.wait()


def test_the_session_environment_goes_over_whole_but_for_a_few(tmp_path):
    fake = tmp_path / "fakebin"
    fake.mkdir()
    out = tmp_path / "args"
    stub(fake / "dbus-update-activation-environment", f'printf "%s\\n" "$@" >{out}; echo "$KUWAI_ENV_STAMP" >>{out}')
    stub(fake / "systemctl", f'printf "%s\\n" "$*" >>{tmp_path / "systemctl"}')
    env = {"PATH": f"{fake}:/usr/bin:/bin", "HOME": str(tmp_path), "LIBVA_DRIVER_NAME": "nvidia",
           "HYPRLAND_CONFIG": "/x/hyprland.lua", "MULTI": "a\nb", "WAYLAND_DISPLAY": "wayland-1"}
    subprocess.run([REPO / "bin/kuwai-session-env", "12;rm"], env=env, check=True)
    got = out.read_text().split()
    assert "--systemd" in got and "LIBVA_DRIVER_NAME" in got and "WAYLAND_DISPLAY" in got
    assert "HYPRLAND_CONFIG" not in got, "Hyprland 0.57 reads it as its config: never hand it to other programs"
    assert "MULTI" not in got and "PWD" not in got
    assert got[-1] == "0", "a stamp that isn't digits becomes 0"


def test_startup_exports_through_the_same_helper():
    src = (REPO / "hypr/kuwai/startup.lua").read_text()
    assert 'K.bin .. "/kuwai-session-env"' in src
    assert src.index("kuwai-session-env") < src.index("kuwai-shell")


def test_the_password_prompt_prefers_roots_copy():
    cmd = " ".join(unit("kuwai-auth.service")["ExecStart"])
    assert cmd.index("/usr/local/share/kuwai/shell-auth") < cmd.index("KUWAI_ROOT")
    assert '[ -f "$p/shell.qml" ]' in cmd


def test_the_fallback_always_says_why():
    source = (REPO / "bin/kuwai-shell").read_text()
    body = source.split("fall_back() {", 1)[1].split("\n}", 1)[0]
    assert "why=${why:-" in body
    assert body.index("why=${why:-") < body.index("notify_critical")


def test_what_the_shell_opens_goes_before_the_session_under_memory_pressure():
    for path in ("shell/services/Apps.qml", "bin/kuwai-feeds"):
        assert '"--property=OOMScoreAdjust=500"' in (REPO / path).read_text(), path
    assert "OOMScoreAdjust" not in "".join(unit("kuwai-shell.service")), "the shell keeps the manager's default"


def test_app_launches_scrub_preview_roots():
    src = (REPO / "shell/services/Apps.qml").read_text()
    unset = re.search(r'UnsetEnvironment=([^"]+)', src).group(1).split()
    for name in ("KUWAI_ROOT", "KUWAI_SHELL_ROOT"):
        assert name in unset
        assert f"{name}: null" in src
    assert src.count("environment: scrub") == 3


def test_an_update_restarts_only_the_helpers_whose_files_changed(tmp_path):
    fake, calls, helper = tmp_path / "bin", tmp_path / "calls", tmp_path / "helper"
    fake.mkdir()
    helper.write_text("x")
    text = (REPO / "bin/kuwai-shell").read_text()
    parts = "\n".join(re.search(rf"^{name}\(\) \{{.*?^\}}", text, re.M | re.S)[0] for name in ("outdated", "start_fresh"))

    def ran(began, **mtime):
        os.utime(helper, (mtime["at"], mtime["at"]))
        calls.write_text("")
        stub(fake / "systemctl", f'case "$*" in *ActiveEnterTimestamp*) echo "{began}" ;; *) echo "$*" >>{calls} ;; esac')
        subprocess.run(["bash", "-c", parts + '\nstart_fresh a.service "$1"', "bash", helper],
                       env={"PATH": f"{fake}:/usr/bin:/bin"}, check=True)
        return calls.read_text().splitlines()
    assert ran("@1000", at=2000) == ["--user try-restart a.service", "--user start a.service"]
    assert ran("@2000", at=1000) == ["--user start a.service"]
    assert ran("", at=2000) == ["--user start a.service"], "one that isn't running just starts"


def test_the_shell_keeps_its_compiled_shaders_apart_from_the_browsers(tmp_path):
    fake, seen = tmp_path / "bin", tmp_path / "seen"
    fake.mkdir()
    stub(fake / "qs", f'env >{seen}')
    text = (REPO / "bin/kuwai-shell").read_text()
    store = re.search(r"^GL_STORE=.*$", text, re.M)[0]
    body = re.search(r"^run\(\) \{.*?^\}", text, re.M | re.S)[0]
    quiet = "private_dirs() { :; }; stop_dunst() { :; }; qml_cache() { :; }"
    subprocess.run(["bash", "-c", f'{store}\n{quiet}\n{body}\nKUWAI=/ SHELL_DIR=/ QML_LINKS=/ QML_STORE=/ RT="$1"\nmkdir -p "$RT/kuwai"\nrun',
                    "bash", tmp_path], env={"PATH": f"{fake}:/usr/bin:/bin", "HOME": str(tmp_path), "__GLX_VENDOR_LIBRARY_NAME": "nvidia"}, check=True)
    own = tmp_path / ".cache/kuwai/gl"
    assert f"__GL_SHADER_DISK_CACHE_PATH={own}" in seen.read_text().splitlines()
    assert "__GLX_VENDOR_LIBRARY_NAME" not in seen.read_text(), "it draws with EGL; X11's half of the driver is 4 MB for nothing"
    assert own.stat().st_mode & 0o777 == 0o700
    assert text.count('__GL_SHADER_DISK_CACHE_PATH=') == 2, "the unit and the legacy start"
    apps = (REPO / "shell/services/Apps.qml").read_text()
    assert apps.count("__GL_SHADER_DISK_CACHE_PATH: null") == apps.count("MALLOC_CONF: null") == 2


@pytest.mark.parametrize("source", ["unit", "kuwai", "kuwai-system", "kuwai-verify"])
def test_the_prompt_starts_afresh_at_once_and_only_when_it_asks(tmp_path, source):
    if source == "unit":
        line = unit("kuwai-auth.service")["ExecStart"][0]
    elif source == "kuwai":
        src = (REPO / "bin/kuwai").read_text()
        wanted = "\n".join(re.findall(r"^AUTH_(?:PINNED|RUN)=.*$", src, re.M))
        line = subprocess.check_output(["bash", "-c", wanted + '\nprintf %s "$AUTH_RUN"'], text=True)
    else:
        line = re.search(r'"ExecStart=(/bin/sh -c [^"]*)"', (REPO / "bin" / source).read_text())[1]
    assert "/usr/local/share/kuwai/shell-auth" in line
    fake = tmp_path / "qs"
    fake.write_text(f'#!/bin/sh\necho "$@" >> {tmp_path}/runs\n[ "$(wc -l < {tmp_path}/runs)" = 3 ] && exit 3\nexit 9\n')
    fake.chmod(0o755)
    argv = shlex.split(line.replace("/usr/bin/qs", str(fake)).replace("%h", str(tmp_path)))
    assert argv[:2] == ["/bin/sh", "-c"] and len(argv) == 3
    assert subprocess.run(argv, env={"PATH": "/usr/bin:/bin"}, timeout=10).returncode == 3
    assert len((tmp_path / "runs").read_text().splitlines()) == 3
    fake.write_text("#!/bin/sh\nexit 0\n")
    assert subprocess.run(argv, env={"PATH": "/usr/bin:/bin"}, timeout=10).returncode == 0, "a stray stop is systemd's to restart"
