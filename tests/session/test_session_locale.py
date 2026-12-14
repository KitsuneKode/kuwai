"""The login launchers hand Hyprland the user's locale, so every bind starts in it."""
import os
from pathlib import Path
import subprocess

import pytest

ROOT = Path(__file__).resolve().parents[2]
LAUNCHERS = ['kuwai-session', 'session-start']


def launcher(tmp_path, name):
    if name == 'kuwai-session':
        return ROOT / 'bin/kuwai-session'
    copy = tmp_path / 'session-start'
    text = (ROOT / 'greeter/session-start').read_text()
    copy.write_text(text.replace('/usr/local/bin/kuwai-session', str(tmp_path / 'no-installed-launcher')))
    copy.chmod(0o755)
    return copy


def run(tmp_path, name, conf=None, **extra):
    home = tmp_path / 'home'
    (home / '.config/kuwai/hypr').mkdir(parents=True, exist_ok=True)
    (home / '.config/kuwai/hypr/hyprland.lua').write_text('-- kuwai\n')
    if conf is not None:
        (home / '.config/locale.conf').write_text(conf)
    tools = tmp_path / 'tools'
    tools.mkdir(exist_ok=True)
    (tools / 'start-hyprland').write_text("#!/bin/sh\nenv | grep -E '^(LANG|LANGUAGE|LC_[A-Z_]+)=' | sort\n")
    (tools / 'systemd-cat').write_text('#!/bin/sh\nshift 2\nif [ "$#" = 0 ]; then cat >/dev/null; else exec "$@"; fi\n')
    for t in tools.iterdir():
        t.chmod(0o755)
    env = {'HOME': str(home), 'PATH': f'{tools}:/usr/bin:/bin', **extra}
    r = subprocess.run([str(launcher(tmp_path, name))], env=env, capture_output=True, text=True, timeout=10)
    assert r.returncode == 0, r.stderr
    return dict(line.split('=', 1) for line in r.stdout.splitlines())


@pytest.mark.parametrize('name', LAUNCHERS)
def test_the_users_locale_conf_reaches_hyprland(tmp_path, name):
    conf = 'LANG=en_IN.UTF-8\n  export LC_TIME="en_GB.UTF-8"  \nLANGUAGE=\'en_IN:en\'\n# LC_PAPER=fr_FR.UTF-8\n'
    got = run(tmp_path, name, conf)
    assert got == {'LANG': 'en_IN.UTF-8', 'LC_TIME': 'en_GB.UTF-8', 'LANGUAGE': 'en_IN:en'}


@pytest.mark.parametrize('name', LAUNCHERS)
def test_a_variable_already_set_is_never_overridden(tmp_path, name):
    got = run(tmp_path, name, 'LANG=en_IN.UTF-8\nLC_NUMERIC=en_IN.UTF-8\n', LC_NUMERIC='C')
    assert got == {'LANG': 'en_IN.UTF-8', 'LC_NUMERIC': 'C'}


@pytest.mark.parametrize('name', LAUNCHERS)
def test_a_session_that_has_lang_reads_no_file(tmp_path, name):
    got = run(tmp_path, name, 'LANG=de_DE.UTF-8\nLC_TIME=de_DE.UTF-8\n', LANG='en_US.UTF-8')
    assert got == {'LANG': 'en_US.UTF-8'}


@pytest.mark.parametrize('name', LAUNCHERS)
def test_lines_that_are_not_locale_settings_are_never_run_or_exported(tmp_path, name):
    marker = tmp_path / 'ran'
    conf = f'LANG=en_IN.UTF-8\nPATH=/evil\nLC_A;touch {marker}=x\n$(touch {marker})\nLC_MESSAGES=\nLD_PRELOAD=/evil.so\n'
    got = run(tmp_path, name, conf)
    assert got == {'LANG': 'en_IN.UTF-8'}
    assert not marker.exists()


@pytest.mark.parametrize('name', LAUNCHERS)
def test_without_a_user_file_the_system_locale_conf_is_used(tmp_path, name):
    system = Path('/etc/locale.conf')
    want = {}
    if system.is_file():
        for line in system.read_text().splitlines():
            key, sep, val = line.strip().partition('=')
            if sep and val and (key in ('LANG', 'LANGUAGE') or key.startswith('LC_')):
                want.setdefault(key, val.strip('"\''))
    assert run(tmp_path, name) == want
