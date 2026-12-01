import json
import os
from pathlib import Path
import subprocess

import pytest

ROOT = Path(__file__).resolve().parents[1]


@pytest.mark.parametrize('terminal,arguments', [('kitty', ['--single-instance', '--instance-group=local', '--directory']),
                                              ('ghostty', []), ('foot', [])])
def test_terminal_launch_does_not_require_nvidia_prime_run(tmp_path, terminal, arguments):
    tools = tmp_path / 'tools'
    tools.mkdir()
    tool = tools / terminal
    tool.write_text('#!/usr/bin/python3\nimport json,sys\nprint(json.dumps(sys.argv[1:]))\n')
    tool.chmod(0o755)
    env = dict(os.environ, HOME=str(tmp_path), PATH=str(tools), KUWAI_TERMINAL=terminal)
    result = subprocess.run(['/bin/bash', str(ROOT / 'bin/kuwai-term')], env=env, capture_output=True, text=True)
    assert result.returncode == 0, result.stderr
    expected = [*arguments, str(tmp_path)] if terminal == 'kitty' else [f'--working-directory={tmp_path}']
    assert json.loads(result.stdout) == expected


@pytest.mark.parametrize('installed,expected', [(['alacritty'], ['--working-directory', '{home}']),
                                                (['foot', 'xterm'], ['--working-directory={home}']),
                                                (['wezterm'], ['start', '--cwd', '{home}'])])
def test_without_kitty_the_first_installed_terminal_opens(tmp_path, installed, expected):
    tools = tmp_path / 'tools'
    tools.mkdir()
    for name in installed:
        tool = tools / name
        tool.write_text('#!/usr/bin/python3\nimport json,sys\nprint(json.dumps(sys.argv[1:]))\n')
        tool.chmod(0o755)
    env = dict(os.environ, HOME=str(tmp_path), PATH=str(tools))
    env.pop('KUWAI_TERMINAL', None)
    result = subprocess.run(['/bin/bash', str(ROOT / 'bin/kuwai-term')], env=env, capture_output=True, text=True)
    assert result.returncode == 0, result.stderr
    assert json.loads(result.stdout) == [a.format(home=tmp_path) for a in expected]


def test_with_no_terminal_it_says_so_instead_of_failing_silently(tmp_path):
    tools = tmp_path / 'tools'
    tools.mkdir()
    (tools / 'notify-send').write_text('#!/bin/sh\necho "$@" > "$HOME/said"\n')
    (tools / 'notify-send').chmod(0o755)
    env = dict(os.environ, HOME=str(tmp_path), PATH=str(tools))
    env.pop('KUWAI_TERMINAL', None)
    result = subprocess.run(['/bin/bash', str(ROOT / 'bin/kuwai-term')], env=env, capture_output=True, text=True)
    assert result.returncode == 1
    assert 'No terminal installed' in (tmp_path / 'said').read_text()


def test_terminal_does_not_wake_dgpu_via_prime_run_by_default(tmp_path):
    tools = tmp_path / 'tools'
    tools.mkdir()
    (tools / 'kitty').write_text('#!/usr/bin/python3\nimport json,sys\nprint(json.dumps(["kitty"] + sys.argv[1:]))\n')
    (tools / 'prime-run').write_text('#!/usr/bin/python3\nimport json,sys\nprint(json.dumps(["prime-run"] + sys.argv[1:]))\n')
    for name in ('kitty', 'prime-run'):
        (tools / name).chmod(0o755)
    env = dict(os.environ, HOME=str(tmp_path), PATH=str(tools), KUWAI_TERMINAL='kitty')
    env.pop('KUWAI_TERM_PRIME', None)
    default = subprocess.run(['/bin/bash', str(ROOT / 'bin/kuwai-term')], env=env, capture_output=True, text=True)
    assert default.returncode == 0, default.stderr
    assert json.loads(default.stdout)[0] == 'kitty'
    opted = subprocess.run(['/bin/bash', str(ROOT / 'bin/kuwai-term'), '--prime'], env=env, capture_output=True, text=True)
    assert opted.returncode == 0, opted.stderr
    assert json.loads(opted.stdout)[:2] == ['prime-run', 'kitty']


def test_terminal_forwards_title_dir_hold_wait_and_command(tmp_path):
    tools = tmp_path / 'tools'
    tools.mkdir()
    work = tmp_path / 'work dir'
    work.mkdir()
    (tools / 'kitty').write_text('#!/usr/bin/python3\nimport json,sys\nprint(json.dumps(sys.argv[1:]))\n')
    (tools / 'kitty').chmod(0o755)
    env = dict(os.environ, HOME=str(tmp_path), PATH=str(tools), KUWAI_TERMINAL='kitty')
    res = subprocess.run(
        ['/bin/bash', str(ROOT / 'bin/kuwai-term'), '--title', 'sweep', '--dir', str(work), '--wait', '--hold', '--', '/usr/bin/sweep', 'ui', str(work)],
        env=env, capture_output=True, text=True,
    )
    assert res.returncode == 0, res.stderr
    argv = json.loads(res.stdout)
    assert '--single-instance' not in argv
    assert argv == ['--title', 'sweep', '--hold', '--directory', str(work), '--', '/usr/bin/sweep', 'ui', str(work)]


def test_launch_and_batch_wrap_with_systemd_run_when_bus_socket_exists(tmp_path):
    import socket

    tools = tmp_path / 'tools'
    tools.mkdir()
    (tools / 'systemd-run').write_text('#!/usr/bin/python3\nimport json,sys\nprint(json.dumps(sys.argv[1:]))\n')
    (tools / 'systemd-run').chmod(0o755)
    rt = tmp_path / 'rt'
    rt.mkdir()
    bus = rt / 'bus'
    sock = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
    prev = os.getcwd()
    try:
        os.chdir(rt)
        sock.bind('bus')
        os.chdir(prev)
        env = dict(os.environ, PATH=f'{tools}:/usr/bin:/bin', XDG_RUNTIME_DIR=str(rt), DBUS_SESSION_BUS_ADDRESS=f'unix:path={bus}')
        res = subprocess.run(['/bin/bash', str(ROOT / 'bin/kuwai-batch'), 'echo', 'hi'], env=env, capture_output=True, text=True)
        assert res.returncode == 0, res.stderr
        argv = json.loads(res.stdout)
        assert '--slice=app-batch.slice' in argv and '--property=CPUWeight=20' in argv and argv[-2:] == ['echo', 'hi']
    finally:
        os.chdir(prev)
        sock.close()
