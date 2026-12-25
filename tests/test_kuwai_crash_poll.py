"""Regression tests for bin/kuwai-crash-poll JSON parsing, UID filtering, and NDJSON output."""
import json
import os
import stat
import subprocess
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
BIN = ROOT / "bin" / "kuwai-crash-poll"


def make_fake_coredumpctl(bin_dir, entries):
    script = bin_dir / "coredumpctl"
    payload = json.dumps(entries)
    script.write_text(
        "#!/usr/bin/env python3\n"
        "import json, sys\n"
        "args = sys.argv[1:]\n"
        "if '--user' in args:\n"
        "    sys.stderr.write('coredumpctl: unrecognized option --user\\n')\n"
        "    sys.exit(1)\n"
        "if args and args[0] == 'list':\n"
        f"    print({payload!r})\n"
        "elif args and args[0] == 'info':\n"
        "    pid = args[1]\n"
        "    for i in range(1, 26):\n"
        "        print(f'line {i} pid={pid}')\n"
    )
    script.chmod(script.stat().st_mode | stat.S_IEXEC)


def test_crash_poll_filters_uid_emits_ndjson_and_dedupes(tmp_path):
    fake_bin = tmp_path / "bin"
    fake_bin.mkdir()
    uid = os.getuid()
    make_fake_coredumpctl(
        fake_bin,
        [
            {"time": 1001, "pid": 111, "uid": uid, "gid": uid, "sig": 11, "exe": "/usr/bin/app1"},
            {"time": 1002, "pid": 222, "uid": uid + 1, "gid": uid + 1, "sig": 6, "exe": "/usr/bin/other"},
            {"time": 1003, "pid": 333, "uid": uid, "gid": uid, "sig": 6, "exe": "/usr/bin/app2"},
        ],
    )
    env = {
        **os.environ,
        "PATH": f"{fake_bin}:{os.environ['PATH']}",
        "XDG_STATE_HOME": str(tmp_path / "state"),
        "KUWAI_CRASH_POLL_OOM": "0", "KUWAI_CRASH_POLL_GPU": "0",
    }
    first = subprocess.run([str(BIN)], env=env, capture_output=True, text=True, check=True)
    lines = [l for l in first.stdout.splitlines() if l.strip()]
    assert len(lines) == 2
    rows = [json.loads(l) for l in lines]
    assert [r["exe"] for r in rows] == ["/usr/bin/app1", "/usr/bin/app2"]
    assert all("pid=" in r["brief"] for r in rows)

    second = subprocess.run([str(BIN)], env=env, capture_output=True, text=True, check=True)
    assert second.stdout.strip() == ""


def test_a_crash_from_a_session_that_has_ended_is_not_reported(tmp_path):
    fake_bin = tmp_path / "bin"
    fake_bin.mkdir()
    uid = os.getuid()
    (fake_bin / "coredumpctl").write_text(
        "#!/usr/bin/env python3\nimport json, sys\na = sys.argv[1:]\n"
        f"if a[0] == 'list': print(json.dumps([{{'time': 1, 'pid': 808, 'uid': {uid}, 'sig': 6, 'exe': '/usr/bin/Xwayland'}},"
        f" {{'time': 2, 'pid': 909, 'uid': {uid}, 'sig': 11, 'exe': '/usr/bin/qs'}}]))\n"
        "else: print('  Session: ' + ('7' if a[1] == '808' else '9'))\n")
    (fake_bin / "loginctl").write_text("#!/bin/sh\n[ \"$2\" = 9 ]\n")
    for f in ("coredumpctl", "loginctl"):
        (fake_bin / f).chmod(0o755)
    env = {**os.environ, "PATH": f"{fake_bin}:{os.environ['PATH']}", "XDG_STATE_HOME": str(tmp_path / "state"), "KUWAI_CRASH_POLL_OOM": "0", "KUWAI_CRASH_POLL_GPU": "0"}
    out = subprocess.run([str(BIN)], env=env, capture_output=True, text=True, check=True).stdout
    rows = [json.loads(l) for l in out.splitlines() if l.strip()]
    assert [r["exe"] for r in rows] == ["/usr/bin/qs"], "Xwayland ending with a logout is not news at the next login"
    again = subprocess.run([str(BIN)], env=env, capture_output=True, text=True, check=True).stdout
    assert again.strip() == ""


def test_a_crash_inside_a_container_is_not_reported(tmp_path):
    fake_bin = tmp_path / "bin"
    fake_bin.mkdir()
    uid = os.getuid()
    (fake_bin / "coredumpctl").write_text(
        "#!/usr/bin/env python3\nimport json, sys\na = sys.argv[1:]\n"
        f"if a[0] == 'list': print(json.dumps([{{'time': 1, 'pid': 501, 'uid': {uid}, 'sig': 6, 'exe': '/usr/bin/Hyprland'}},"
        f" {{'time': 2, 'pid': 502, 'uid': {uid}, 'sig': 11, 'exe': '/usr/bin/qs'}}]))\n"
        "else: print('  Unit: ' + ('docker-dda9bdc3.scope' if a[1] == '501' else 'user@1000.service'))\n")
    (fake_bin / "coredumpctl").chmod(0o755)
    env = {**os.environ, "PATH": f"{fake_bin}:{os.environ['PATH']}", "XDG_STATE_HOME": str(tmp_path / "state"), "KUWAI_CRASH_POLL_OOM": "0", "KUWAI_CRASH_POLL_GPU": "0"}
    out = subprocess.run([str(BIN)], env=env, capture_output=True, text=True, check=True).stdout
    rows = [json.loads(l) for l in out.splitlines() if l.strip()]
    assert [r["exe"] for r in rows] == ["/usr/bin/qs"], "a test container's Hyprland is not your desktop's"


def test_a_crash_in_a_test_desktop_with_its_own_home_is_not_reported(tmp_path):
    fake_bin = tmp_path / "bin"
    fake_bin.mkdir()
    uid, home = os.getuid(), str(tmp_path / "home")
    make_fake_coredumpctl(fake_bin, [
        {"time": 1, "pid": 601, "uid": uid, "sig": 11, "exe": "/usr/bin/hyprland-dialog"},
        {"time": 2, "pid": 602, "uid": uid, "sig": 11, "exe": "/usr/bin/Hyprland"},
        {"time": 3, "pid": 603, "uid": uid, "sig": 11, "exe": "/usr/bin/qs"},
    ])
    fake = fake_bin / "journalctl"
    fake.write_text(
        "#!/usr/bin/env python3\nimport json, sys\n"
        f"homes = {{'COREDUMP_PID=601': 'TERM=x\\nHOME=/home/sbx\\n', 'COREDUMP_PID=602': 'HOME={home}\\n'}}\n"
        "env = homes.get(sys.argv[1])\n"
        "if env: print(json.dumps({'COREDUMP_ENVIRON': env}))\n")
    fake.chmod(0o755)
    env = {**os.environ, "HOME": home, "PATH": f"{fake_bin}:{os.environ['PATH']}", "XDG_STATE_HOME": str(tmp_path / "state"), "KUWAI_CRASH_POLL_OOM": "0"}
    out = subprocess.run([str(BIN)], env=env, capture_output=True, text=True, check=True).stdout
    assert [json.loads(l)["exe"] for l in out.splitlines()] == ["/usr/bin/Hyprland", "/usr/bin/qs"]


def test_crash_history_retains_the_latest_500_entries(tmp_path):
    fake_bin = tmp_path / "bin"
    fake_bin.mkdir()
    make_fake_coredumpctl(fake_bin, [{"time": 650, "pid": 1, "uid": os.getuid(), "sig": 11, "exe": "app"}])
    state = tmp_path / "state/kuwai"
    state.mkdir(parents=True)
    path = state / "crashes-seen.json"
    path.write_text(json.dumps({f"{i}-1-app": True for i in range(1, 601)}))
    env = {**os.environ, "PATH": f"{fake_bin}:{os.environ['PATH']}", "XDG_STATE_HOME": str(state.parent), "KUWAI_CRASH_POLL_OOM": "0", "KUWAI_CRASH_POLL_GPU": "0"}
    subprocess.run([BIN], env=env, capture_output=True, check=True)
    seen = json.loads(path.read_text())
    assert len(seen) == 500
    assert "650-1-app" in seen and "1-1-app" not in seen


def test_crash_poll_reports_user_oomd_kills_and_dedupes(tmp_path):
    fake_bin = tmp_path / "bin"
    fake_bin.mkdir()
    uid = os.getuid()
    make_fake_coredumpctl(fake_bin, [])
    lines = [
        json.dumps({"__REALTIME_TIMESTAMP": "17000001", "MESSAGE": f"Marked /user.slice/user-{uid}.slice/user@{uid}.service/app.slice/app-com.google.Chrome-12345.scope for killing due to memory pressure"}),
        json.dumps({"__REALTIME_TIMESTAMP": "17000002", "MESSAGE": f"Killed /user.slice/user-{uid}.slice/user@{uid}.service/app.slice/app-com.google.Chrome-12345.scope due to memory pressure"}),
        json.dumps({"__REALTIME_TIMESTAMP": "17000003", "MESSAGE": f"Killed /user.slice/user-{uid + 1}.slice/user@{uid + 1}.service/app.slice/other.scope due to memory pressure"}),
    ]
    jc = fake_bin / "journalctl"
    jc.write_text("#!/usr/bin/env python3\n" + "\n".join(f"print({l!r})" for l in lines) + "\n")
    jc.chmod(0o755)
    env = {**os.environ, "PATH": f"{fake_bin}:{os.environ['PATH']}", "XDG_STATE_HOME": str(tmp_path / "state")}
    first = subprocess.run([str(BIN)], env=env, capture_output=True, text=True, check=True)
    rows = [json.loads(l) for l in first.stdout.splitlines() if l.strip()]
    assert len(rows) == 1
    assert rows[0]["exe"] == "Chrome" and rows[0]["signal"] == "OOM"
    second = subprocess.run([str(BIN)], env=env, capture_output=True, text=True, check=True)
    assert second.stdout.strip() == ""


def test_a_development_build_or_qt_tool_crashing_is_not_an_alert(tmp_path):
    fake_bin = tmp_path / "bin"
    fake_bin.mkdir()
    uid = os.getuid()
    make_fake_coredumpctl(fake_bin, [
        {"time": 1, "pid": 11, "uid": uid, "sig": 6, "exe": "/home/u/Projects/voxtype-fork-take/target/debug/examples/parakeet_load_bench"},
        {"time": 2, "pid": 12, "uid": uid, "sig": 6, "exe": "/home/u/Projects/voxtype-fork-live/target/cpu/release/voxtype"},
        {"time": 3, "pid": 13, "uid": uid, "sig": 6, "exe": "/usr/lib/qt6/bin/qmllint"},
        {"time": 4, "pid": 14, "uid": uid, "sig": 11, "exe": "/usr/bin/kitty"},
        {"time": 5, "pid": 15, "uid": uid, "sig": 6, "exe": "/home/u/.local/lib/voxtype-fork/voxtype"},
    ])
    env = {**os.environ, "PATH": f"{fake_bin}:{os.environ['PATH']}", "XDG_STATE_HOME": str(tmp_path / "state"), "KUWAI_CRASH_POLL_OOM": "0", "KUWAI_CRASH_POLL_GPU": "0"}
    out = subprocess.run([str(BIN)], env=env, capture_output=True, text=True, check=True).stdout
    rows = [json.loads(l) for l in out.splitlines() if l.strip()]
    assert [r["exe"] for r in rows] == ["/usr/bin/kitty", "/home/u/.local/lib/voxtype-fork/voxtype"], \
        "an agent's bench or a Qt lint crash is not your desktop's; the installed fork still is"


def test_a_program_that_keeps_crashing_is_told_once_an_hour(tmp_path):
    fake_bin = tmp_path / "bin"
    fake_bin.mkdir()
    uid = os.getuid()
    crash = lambda pid, exe: {"time": pid, "pid": pid, "uid": uid, "gid": uid, "sig": 5, "exe": exe}
    env = {**os.environ, "PATH": f"{fake_bin}:{os.environ['PATH']}", "XDG_STATE_HOME": str(tmp_path / "state"),
           "KUWAI_CRASH_POLL_OOM": "0", "KUWAI_CRASH_POLL_GPU": "0"}
    clock = lambda at: ((fake_bin / "date").write_text(f"#!/bin/sh\necho {at}\n"), (fake_bin / "date").chmod(0o755))
    poll = lambda: [json.loads(l)["id"] for l in subprocess.run([str(BIN)], env=env, capture_output=True, text=True, check=True).stdout.splitlines()]
    clock(100000)
    make_fake_coredumpctl(fake_bin, [crash(1, "/opt/chrome"), crash(2, "/opt/chrome"), crash(3, "/usr/bin/zen")])
    assert poll() == ["1-1-/opt/chrome", "3-3-/usr/bin/zen"]
    clock(103500)
    make_fake_coredumpctl(fake_bin, [crash(4, "/opt/chrome")])
    assert poll() == []
    clock(103700)
    make_fake_coredumpctl(fake_bin, [crash(4, "/opt/chrome"), crash(5, "/opt/chrome")])
    assert poll() == ["5-5-/opt/chrome"]
