"""Screenshot names must survive concurrent captures and cancelled selection."""
from pathlib import Path
from urllib.parse import quote
import json
import os
import subprocess
import pytest

ROOT = Path(__file__).resolve().parents[1]

@pytest.fixture
def capture(tmp_path):
    tools = tmp_path / 'tools'
    tools.mkdir()
    commands = {
        'date': '#!/bin/sh\necho 20261118_010000\n',
        'hyprctl': '#!/bin/sh\ncase "$*" in *monitors*) echo \'[{"activeWorkspace":{"id":1},"specialWorkspace":{"id":0}}]\';; *) echo \'[]\';; esac\n',
        'slurp': '#!/bin/sh\n[ "${CANCEL:-0}" = 1 ] && exit 1\necho "10,10 100x100"\n',
        'grim': '#!/usr/bin/python3\nimport os,sys,time\nfrom pathlib import Path\ntime.sleep(.1)\nPath(sys.argv[-1]).write_text(os.environ["CAPTURE_TEXT"])\n',
        'wl-copy': '#!/bin/sh\ncat >/dev/null\n',
    }
    for name, source in commands.items():
        p=tools/name; p.write_text(source); p.chmod(0o755)
    env=dict(os.environ, HOME=str(tmp_path), XDG_RUNTIME_DIR=str(tmp_path/'run'), XDG_PICTURES_DIR=str(tmp_path/'pictures with spaces'), PATH=f'{tools}:/usr/bin:/bin')
    return env, tmp_path/'pictures with spaces/Screenshots'


def test_concurrent_same_second_screenshots_do_not_overwrite_each_other(capture):
    env, directory = capture
    runs=[subprocess.Popen([str(ROOT/'bin/kuwai-shot'),'quick'],env=dict(env,CAPTURE_TEXT=text),stdout=subprocess.PIPE,stderr=subprocess.PIPE) for text in ('first','second')]
    for run in runs:
        _,error=run.communicate(timeout=5)
        assert run.returncode==0,error
    files=list(directory.glob('*.png'))
    assert len(files)==2
    assert sorted(p.read_text() for p in files)==['first','second']


def test_cancelled_capture_leaves_no_empty_screenshot(capture):
    env, directory = capture
    result=subprocess.run([str(ROOT/'bin/kuwai-shot'),'quick'],env=dict(env,CANCEL='1'),capture_output=True,timeout=5)
    assert result.returncode==0,result.stderr
    assert not list(directory.glob('*.png'))


@pytest.mark.parametrize('mode,want', [('monitor', ['shot', '-o', 'DP-2']), ('all', ['shot'])])
def test_whole_screen_modes_need_only_grim(capture, tmp_path, mode, want):
    env, directory = capture
    tools = tmp_path / 'tools'
    (tools / 'hyprctl').write_text('#!/bin/sh\necho \'[{"name":"eDP-1","focused":false},{"name":"DP-2","focused":true}]\'\n')
    (tools / 'grim').write_text('#!/usr/bin/python3\nimport sys\nfrom pathlib import Path\nPath(sys.argv[-1]).write_text(" ".join(["shot"] + sys.argv[1:-1]))\n')
    (tools / 'satty').write_text('#!/bin/sh\nexit 0\n')
    for t in ('hyprctl', 'grim', 'satty'):
        (tools / t).chmod(0o755)
    r = subprocess.run([str(ROOT / 'bin/kuwai-shot'), mode], env=env, capture_output=True, text=True, timeout=10)
    assert r.returncode == 0, r.stderr
    files = list(directory.glob('*.png'))
    assert len(files) == 1
    assert files[0].read_text().split() == want


def test_locked_session_skips_interactive_picker_and_satty(capture, tmp_path):
    env, directory = capture
    tools = tmp_path / 'tools'
    run = tmp_path / 'run'
    (run / 'kuwai').mkdir(parents=True)
    (run / 'kuwai/locked-sig1').touch()
    satty_hit = tmp_path / 'satty.hit'
    slurp_hit = tmp_path / 'slurp.hit'
    (tools / 'hyprctl').write_text('#!/bin/sh\necho \'[{"name":"DP-2","focused":true}]\'\n')
    (tools / 'slurp').write_text(f'#!/bin/sh\necho hit > {slurp_hit}\necho "10,10 100x100"\n')
    (tools / 'satty').write_text(f'#!/bin/sh\necho hit > {satty_hit}\n')
    for t in ('hyprctl', 'slurp', 'satty'):
        (tools / t).chmod(0o755)

    locked_env = dict(env, XDG_RUNTIME_DIR=str(run), HYPRLAND_INSTANCE_SIGNATURE='sig1', CAPTURE_TEXT='locked-shot')

    r_area = subprocess.run([str(ROOT / 'bin/kuwai-shot'), 'area'], env=locked_env, capture_output=True, text=True, timeout=5)
    assert r_area.returncode == 0
    assert not slurp_hit.exists()
    assert not list(directory.glob('*.png'))

    r_mon = subprocess.run([str(ROOT / 'bin/kuwai-shot'), 'monitor'], env=locked_env, capture_output=True, text=True, timeout=5)
    assert r_mon.returncode == 0
    assert len(list(directory.glob('*.png'))) == 1
    assert not satty_hit.exists()


@pytest.mark.parametrize('mask,want', [(0o022, 0o644), (0o077, 0o600)])
def test_saved_shot_takes_the_session_file_mode(capture, mask, want):
    env, directory = capture
    r = subprocess.run([str(ROOT / 'bin/kuwai-shot'), 'quick'], env=dict(env, CAPTURE_TEXT='pixels'), capture_output=True, timeout=5,
                       preexec_fn=lambda: os.umask(mask))
    assert r.returncode == 0, r.stderr
    files = list(directory.glob('*.png'))
    assert len(files) == 1
    assert files[0].stat().st_mode & 0o777 == want


@pytest.mark.parametrize('mode,expected', [
    ('area', 'shot freeze'), ('annotate', 'shot annotate'), ('quick', 'shot quick'), ('freeze', 'shot freeze'),
    ('window', 'shot window'), ('ocr', 'shot ocr'), ('monitor', 'shot monitor'), ('all', 'shot all'),
    ('delay', 'shot delay 3 monitor'), ('scroll', 'shot scroll'),
])
def test_reaper_takes_each_shot_when_installed(capture, tmp_path, mode, expected):
    env, directory = capture
    log = tmp_path / 'reaper.log'
    fake = tmp_path / 'tools' / 'reaper-studio'
    fake.write_text(f'#!/bin/sh\necho "$*" >> "{log}"\n'); fake.chmod(0o755)
    env = {k: v for k, v in env.items() if k not in ('KUWAI_REAPER_DIR', 'KUWAI_SHOT_ENGINE')}
    r = subprocess.run([str(ROOT / 'bin/kuwai-shot'), mode], env=env, capture_output=True, text=True, timeout=5)
    assert r.returncode == 0
    assert log.read_text().strip() == expected
    assert not directory.exists() or not any(directory.iterdir())


def test_reaper_is_not_started_for_interactive_shots_while_locked(capture, tmp_path):
    env, _ = capture
    log = tmp_path / 'reaper.log'
    fake = tmp_path / 'tools' / 'reaper-studio'
    fake.write_text(f'#!/bin/sh\necho "$*" >> "{log}"\n'); fake.chmod(0o755)
    run = tmp_path / 'run'
    (run / 'kuwai').mkdir(parents=True)
    (run / 'kuwai' / 'locked-sig1').touch()
    env = {k: v for k, v in env.items() if k not in ('KUWAI_REAPER_DIR', 'KUWAI_SHOT_ENGINE')}
    env.update(XDG_RUNTIME_DIR=str(run), HYPRLAND_INSTANCE_SIGNATURE='sig1')
    subprocess.run([str(ROOT / 'bin/kuwai-shot'), 'area'], env=env, capture_output=True, timeout=5)
    assert not log.exists()
    subprocess.run([str(ROOT / 'bin/kuwai-shot'), 'all'], env=env, capture_output=True, timeout=5)
    assert log.read_text().strip() == 'shot all'


def test_grim_engine_keeps_the_old_path(capture, tmp_path):
    env, directory = capture
    log = tmp_path / 'reaper.log'
    fake = tmp_path / 'tools' / 'reaper-studio'
    fake.write_text(f'#!/bin/sh\necho "$*" >> "{log}"\n'); fake.chmod(0o755)
    r = subprocess.run([str(ROOT / 'bin/kuwai-shot'), 'quick'], env=dict(env, KUWAI_SHOT_ENGINE='grim', CAPTURE_TEXT='pixels'), capture_output=True, timeout=5)
    assert r.returncode == 0 and not log.exists()
    assert [p.read_text() for p in directory.iterdir()] == ['pixels']


def fake_bus(tools, log):
    (tools / 'gdbus').write_text(f'#!/bin/sh\nfor a in "$@"; do printf "%s\\n" "$a"; done >> {log}\necho "(uint32 7,)"\n')
    (tools / 'gdbus').chmod(0o755)


def notify_args(log):
    args = log.read_text().split('\n') if log.exists() else []
    at = args.index('org.freedesktop.Notifications.Notify') if 'org.freedesktop.Notifications.Notify' in args else -1
    return args[at + 1:at + 8] if at >= 0 else []


@pytest.mark.parametrize('mode', ['quick', 'window', 'monitor', 'all'])
def test_a_saved_shot_says_where_it_is_with_open_and_show_in_folder(capture, tmp_path, mode):
    env, directory = capture
    tools = tmp_path / 'tools'
    log = tmp_path / 'bus.log'
    fake_bus(tools, log)
    (tools / 'hyprctl').write_text('#!/bin/sh\ncase "$*" in *activewindow*) echo \'{"address":"0x1","at":[0,0],"size":[10,10],"fullscreen":1}\';; *monitors*) echo \'[{"name":"DP-2","focused":true,"activeWorkspace":{"id":1},"specialWorkspace":{"id":0}}]\';; *) echo \'[]\';; esac\n')
    (tools / 'satty').write_text('#!/bin/sh\nexit 0\n')
    for t in ('hyprctl', 'satty'):
        (tools / t).chmod(0o755)
    r = subprocess.run([str(ROOT / 'bin/kuwai-shot'), mode], env=dict(env, KUWAI_SHOT_ENGINE='grim', CAPTURE_TEXT='pixels'),
                       capture_output=True, text=True, timeout=10)
    assert r.returncode == 0, r.stderr
    [shot] = list(directory.glob('*.png'))
    app, _, icon, title, body, actions, hints = notify_args(log)
    assert (app, icon, title, body) == ('Screenshot', str(shot), 'Screenshot saved', shot.name)
    assert actions == '["open", "Open", "reveal", "Show in folder"]'
    assert f'"x-kuwai-file": <{json.dumps(str(shot))}>' in hints


def test_a_failed_or_cancelled_shot_says_nothing_was_saved(capture, tmp_path):
    env, _ = capture
    log = tmp_path / 'bus.log'
    fake_bus(tmp_path / 'tools', log)
    subprocess.run([str(ROOT / 'bin/kuwai-shot'), 'quick'], env=dict(env, KUWAI_SHOT_ENGINE='grim', CANCEL='1'), capture_output=True, timeout=5)
    assert notify_args(log) == []


@pytest.fixture
def reveal(tmp_path):
    tools = tmp_path / 'tools'
    tools.mkdir()
    log = tmp_path / 'calls.log'
    (tools / 'xdg-open').write_text(f'#!/bin/sh\nprintf "xdg-open %s\\n" "$1" >> {log}\n')
    (tools / 'xdg-open').chmod(0o755)
    env = {'PATH': f'{tools}:/usr/bin:/bin', 'HOME': str(tmp_path)}
    return tools, log, env


def test_reveal_asks_the_file_manager_with_an_escaped_link(tmp_path, reveal):
    tools, log, env = reveal
    folder = tmp_path / "it's, a ü"
    folder.mkdir()
    shot = folder / 'shot [1].png'
    shot.write_text('x')
    (tools / 'gdbus').write_text(f'#!/bin/sh\nfor a in "$@"; do printf "gdbus %s\\n" "$a"; done >> {log}\n')
    (tools / 'gdbus').chmod(0o755)
    r = subprocess.run([str(ROOT / 'bin/kuwai-reveal'), str(shot)], env=env, capture_output=True, text=True, timeout=10)
    assert r.returncode == 0, r.stderr
    calls = log.read_text().split('\n')
    assert 'gdbus org.freedesktop.FileManager1.ShowItems' in calls
    want = 'file://' + '/'.join(quote(p, safe='-_.~') for p in str(shot).split('/'))
    assert f"gdbus ['{want}']" in calls
    assert "'" not in want and ',' not in want and ' ' not in want
    assert not any(c.startswith('xdg-open') for c in calls)


def test_reveal_without_a_file_manager_opens_the_folder(tmp_path, reveal):
    tools, log, env = reveal
    shot = tmp_path / 'a.png'
    shot.write_text('x')
    (tools / 'gdbus').write_text('#!/bin/sh\nexit 1\n')
    (tools / 'gdbus').chmod(0o755)
    r = subprocess.run([str(ROOT / 'bin/kuwai-reveal'), str(shot)], env=env, capture_output=True, text=True, timeout=10)
    assert r.returncode == 0, r.stderr
    assert log.read_text() == f'xdg-open {tmp_path}\n'


@pytest.mark.parametrize('arg', ['relative.png', '-x', '/nowhere/missing.png'])
def test_reveal_refuses_what_is_not_an_existing_absolute_path(reveal, arg):
    _, log, env = reveal
    r = subprocess.run([str(ROOT / 'bin/kuwai-reveal'), arg], env=env, capture_output=True, text=True, timeout=10)
    assert r.returncode != 0
    assert not log.exists()
