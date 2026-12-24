"""No live locking: every session command resolves to a temporary stub."""
import os
from pathlib import Path
import subprocess

ROOT=Path(__file__).resolve().parents[2]

def run_lock(tmp_path, shell_ready):
    stubs=tmp_path/'bin'; stubs.mkdir()
    for name,body in {
        'qs': 'case "$*" in *"call lock state"*) echo locked;; *) exit '+('0' if shell_ready else '1')+';; esac',
        'pidof':'exit 0',  # A process can persist without acquiring the lock.
        'hyprlock':'exit 0', 'setsid':'exit 0', 'sleep':'exit 0'
    }.items():
        p=stubs/name;p.write_text('#!/bin/sh\n'+body+'\n');p.chmod(0o755)
    env=dict(os.environ,PATH=str(stubs)+':/usr/bin:/bin',HOME=str(tmp_path),XDG_CONFIG_HOME=str(tmp_path/'config'))
    return subprocess.run([str(ROOT/'bin/kuwai'),'lock','--wait'],env=env,capture_output=True,text=True,timeout=20)


def test_wait_does_not_certify_a_living_fallback_process_as_a_ready_lock(tmp_path):
    result=run_lock(tmp_path,False)
    assert result.returncode != 0
    assert 'readiness' in result.stderr


def test_wait_accepts_the_shell_lock_acknowledgement(tmp_path):
    result=run_lock(tmp_path,True)
    assert result.returncode == 0,result.stderr


def run_fallback(tmp_path, says_locked):
    stubs = tmp_path / 'bin'; stubs.mkdir()
    rt = tmp_path / 'run'; rt.mkdir(mode=0o700)
    fifo = tmp_path / 'hold'
    os.mkfifo(fifo)
    line = 'echo "[LOG] onLockLocked called"' if says_locked else 'echo "[LOG] waiting"'
    for name, body in {
        'qs': 'exit 1',
        'pidof': '[ -s "$XDG_RUNTIME_DIR/kuwai/hyprlock.pid" ]',
        'setsid': '[ "$1" = -f ] && shift; "$@" </dev/null >/dev/null 2>&1 &',
        'hyprlock': f'{line}\nread -t 3 x <>{fifo}',
    }.items():
        p = stubs / name; p.write_text('#!/bin/bash\n' + body + '\n'); p.chmod(0o755)
    env = dict(os.environ, PATH=str(stubs) + ':/usr/bin:/bin', HOME=str(tmp_path), XDG_RUNTIME_DIR=str(rt),
               XDG_CONFIG_HOME=str(tmp_path / 'config'))
    try:
        return subprocess.run([str(ROOT / 'bin/kuwai'), 'lock', '--wait'], env=env, capture_output=True, text=True, timeout=10)
    finally:
        pid = (rt / 'kuwai/hyprlock.pid').read_text().strip() if (rt / 'kuwai/hyprlock.pid').exists() else ''
        if pid.isdigit():
            try: os.kill(int(pid), 15)
            except ProcessLookupError: pass


def test_wait_accepts_the_fallback_once_hyprland_confirms_its_lock(tmp_path):
    result = run_fallback(tmp_path, True)
    assert result.returncode == 0, result.stderr


def test_wait_refuses_a_fallback_that_never_confirms(tmp_path):
    result = run_fallback(tmp_path, False)
    assert result.returncode != 0
    assert 'readiness' in result.stderr


def test_a_successful_fallback_unlock_clears_the_session_marker(tmp_path):
    stubs = tmp_path / "bin"
    stubs.mkdir()
    runtime = tmp_path / "runtime"
    (runtime / "kuwai").mkdir(parents=True)
    marker = runtime / "kuwai/locked-test"
    marker.touch()
    for name, body in {"pidof": "exit 1", "hyprlock": "exit 0", "setsid": 'shift; exec "$@"'}.items():
        path = stubs / name
        path.write_text(f"#!/bin/sh\n{body}\n")
        path.chmod(0o755)
    result = subprocess.run(
        ["bash", "-c", '. "$1"; fallback_lock_start', "bash", ROOT / "lib/fallback-lock.sh"],
        env=dict(PATH=f"{stubs}:/usr/bin:/bin", HOME=str(tmp_path),
                 XDG_RUNTIME_DIR=str(runtime), HYPRLAND_INSTANCE_SIGNATURE="test"),
        capture_output=True, text=True, timeout=5,
    )
    assert result.returncode == 0, result.stderr
    assert not marker.exists()
