"""A notification sent while the shell restarts waits for it; a stopped shell is never started by one."""
from pathlib import Path
import os
import subprocess
import time

ROOT = Path(__file__).resolve().parents[2]


def fakes(tmp_path, state, owner_after=None):
    tools = tmp_path / 'tools'
    tools.mkdir()
    flag = tmp_path / 'owner'
    stamp = tmp_path / 'started'
    stamp.write_text(str(time.time()))
    after = '' if owner_after is None else str(owner_after)
    (tools / 'busctl').write_text(
        '#!/usr/bin/python3\nimport sys,time\nfrom pathlib import Path\n'
        f'after="{after}"\n'
        f'if Path("{flag}").exists() or (after and time.time()-float(Path("{stamp}").read_text())>=float(after)): sys.exit(0)\n'
        'sys.exit(1)\n')
    (tools / 'systemctl').write_text(f'#!/bin/sh\necho {state}\n')
    for p in tools.iterdir():
        p.chmod(0o755)
    env = {'PATH': f'{tools}:/usr/bin:/bin', 'HOME': str(tmp_path)}
    return env, flag


def run(env):
    t = time.monotonic()
    r = subprocess.run([str(ROOT / 'bin/kuwai-notify-wait')], env=env, capture_output=True, timeout=30)
    return r.returncode, time.monotonic() - t


def test_owner_present_goes_through(tmp_path):
    env, flag = fakes(tmp_path, 'active')
    flag.touch()
    assert run(env)[0] == 0


def test_waits_through_a_restart(tmp_path):
    env, _ = fakes(tmp_path, 'activating', owner_after=0.6)
    code, took = run(env)
    assert code == 0 and took >= 0.5


def test_stopped_shell_is_left_stopped(tmp_path):
    env, _ = fakes(tmp_path, 'inactive')
    code, took = run(env)
    assert code == 1 and took < 2


def test_activation_file_points_at_the_waiter_and_install_places_it():
    svc = (ROOT / 'systemd/org.freedesktop.Notifications.service').read_text()
    assert 'Name=org.freedesktop.Notifications' in svc
    assert 'SystemdService=kuwai-notify-wait.service' in svc
    unit = (ROOT / 'systemd/kuwai-notify-wait.service').read_text()
    assert 'Type=oneshot' in unit and 'bin/kuwai-notify-wait' in unit and '[Install]' not in unit
    install = (ROOT / 'install.sh').read_text()
    assert 'kuwai-notify-wait.service' in install
    assert 'dbus-1/services/org.freedesktop.Notifications.service' in install
