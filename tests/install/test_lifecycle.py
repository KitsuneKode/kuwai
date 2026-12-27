"""Installer regressions exercise install.sh, using only temporary homes and tools."""
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys

import pytest

ROOT = Path(__file__).resolve().parents[2]
UNITS = ('kuwai-auth.service', 'kuwai-clipboard.service', 'kuwai-feeds.service')


@pytest.fixture
def install_env(tmp_path):
    repo = tmp_path / 'repo'
    repo.mkdir()
    shutil.copy2(ROOT / 'install.sh', repo / 'install.sh')
    (repo / 'lib').mkdir()
    for name in ('platform.sh', 'omarchy.sh'):
        shutil.copy2(ROOT / 'lib' / name, repo / 'lib' / name)
    (repo / 'bin').mkdir()
    helper = ROOT / 'bin/kuwai_install.py'
    if helper.exists():
        shutil.copy2(helper, repo / 'bin/kuwai_install.py')
    shutil.copy2(ROOT / 'bin/kuwai-home', repo / 'bin/kuwai-home')
    shutil.copytree(ROOT / 'home', repo / 'home')
    if (ROOT / 'packages').is_dir():
        shutil.copytree(ROOT / 'packages', repo / 'packages')
    (repo / 'hypr/templates').mkdir(parents=True)
    (repo / 'hypr/templates/hyprland.lua').write_text('-- installed entry\n')
    shutil.copy2(ROOT / 'hypr/templates/overlay.lua', repo / 'hypr/templates/overlay.lua')
    (repo / 'systemd').mkdir()
    for unit in UNITS:
        (repo / 'systemd' / unit).write_text('[Unit]\nDescription=fixture\n[Install]\nWantedBy=default.target\n')
    home = tmp_path / 'home'
    home.mkdir()
    stable = home / '.local/share/kuwai'
    (stable / 'hypr').mkdir(parents=True)
    (stable / 'hypr/init.lua').write_text('-- fixture\n')
    tools = tmp_path / 'tools'
    tools.mkdir()
    for name in ('Hyprland', 'qs', 'cliphist', 'wl-copy', 'jq', 'grim', 'slurp',
                 'brightnessctl', 'pw-play', 'wpctl', 'notify-send', 'curl',
                 'setpriv', 'gdbus', 'luac', 'playerctl', 'git', 'file', 'fc-list'):
        p = tools / name
        p.write_text('#!/bin/sh\nexit 0\n')
        p.chmod(0o755)
    for line in (ROOT / 'packages/core.txt').read_text().splitlines():
        cmd = line.split(':', 1)[0].strip()
        if cmd and not line.startswith('#') and not shutil.which(cmd) and not (tools / cmd).exists():
            (tools / cmd).write_text('#!/bin/sh\nexit 0\n')
            (tools / cmd).chmod(0o755)
    (tools / 'Hyprland').write_text('#!/bin/sh\necho Hyprland 0.57.2\n')
    (tools / 'pacman').write_text('#!/bin/sh\n[ "$1" = -Q ] && exit 0\nexit 1\n')
    (tools / 'pacman').chmod(0o755)
    (tools / 'fc-list').write_text('#!/bin/sh\nprintf "Inter\\nSymbols Nerd Font\\n"\n')
    for name in ('kuwai', 'kuwai-doctor'):
        p = repo / 'bin' / name
        p.write_text('#!/bin/sh\nexit 0\n')
        p.chmod(0o755)
    service_state = tmp_path / 'services.json'
    service_state.write_text(json.dumps({u: 'disabled' for u in UNITS}))
    systemctl = tools / 'systemctl'
    systemctl.write_text(f'''#!{sys.executable}
import json, os, sys
p = os.environ['TEST_SERVICES']
s = json.load(open(p))
a = [v for v in sys.argv[1:] if not v.startswith('--')]
if a[0] == 'show-environment' and os.environ.get('TEST_NO_BUS'):
    sys.exit(1)
if a[0] == 'enable' and a[1] == os.environ.get('TEST_FAIL_ENABLE'):
    sys.exit(1)
if a[0] == 'is-enabled':
    print(s.get(a[1], 'disabled'))
    sys.exit(0 if s.get(a[1]) == 'enabled' else 1)
if os.environ.get('TEST_NOT_LOADED') and a[0] == 'stop':
    sys.exit(5)
if os.environ.get('TEST_NOT_LOADED') and a[0] == 'disable' and '--now' in sys.argv:
    s[a[1]] = 'disabled'
    with open(p, 'w') as f: json.dump(s, f)
    sys.exit(5)
if a[0] in ('enable', 'disable'):
    s[a[1]] = 'enabled' if a[0] == 'enable' else 'disabled'
    with open(p, 'w') as f: json.dump(s, f)
''')
    systemctl.chmod(0o755)
    env = dict(HOME=str(home), PATH=str(tools) + ':/usr/bin:/bin', TMPDIR=str(tmp_path),
               DBUS_SESSION_BUS_ADDRESS='unix:path=/nonexistent', DBUS_SYSTEM_BUS_ADDRESS='unix:path=/nonexistent',
               TEST_SERVICES=str(service_state), XDG_CONFIG_HOME=str(home / '.config'),
               XDG_DATA_HOME=str(home / '.local/share'), XDG_STATE_HOME=str(home / '.local/state'))

    class Install:
        cfg = home / '.config'
        entry = cfg / 'kuwai/hypr/hyprland.lua'

        def run(self, *args):
            result = subprocess.run(['bash', str(repo / 'install.sh'), *args], env=env,
                                    text=True, capture_output=True)
            assert result.returncode == 0, result.stdout + result.stderr
            return result.stdout + result.stderr

    inst = Install()
    inst.home, inst.repo, inst.env, inst.services = home, repo, env, service_state
    return inst


def test_install_replaces_symlink_without_touching_target_and_restores_link(install_env):
    i = install_env
    original = i.home / 'dotfiles.lua'
    original.write_text('-- my original\n')
    i.entry.parent.mkdir(parents=True)
    i.entry.symlink_to(original)
    i.run()
    assert original.read_text() == '-- my original\n'
    assert not i.entry.is_symlink()
    i.run('--uninstall')
    assert i.entry.is_symlink()
    assert i.entry.readlink() == original


def test_overlay_restores_the_stock_session_and_sleep_unit(install_env):
    i = install_env
    i.env['KUWAI_PLATFORM'] = 'omarchy'
    entry = i.cfg / 'hypr/hyprland.lua'
    unit = i.cfg / 'systemd/user/omarchy-sleep-lock.service'
    wallpaper = i.cfg / 'systemd/user/owed.service'
    hook = i.cfg / 'omarchy/hooks/theme-set.d/40-kuwai'
    entry.parent.mkdir(parents=True)
    unit.parent.mkdir(parents=True)
    entry.write_text('-- stock session\n')
    unit.symlink_to('/usr/lib/systemd/user/omarchy-sleep-lock.service')
    i.run()
    assert i.entry.is_file() and entry.read_text() == (ROOT / 'hypr/templates/overlay.lua').read_text()
    assert unit.readlink() == Path('/dev/null') and hook.is_symlink()
    assert wallpaper.readlink() == Path('/dev/null')
    i.run()
    i.run('--uninstall')
    assert entry.read_text() == '-- stock session\n'
    assert unit.readlink() == Path('/usr/lib/systemd/user/omarchy-sleep-lock.service')
    assert not wallpaper.exists() and not wallpaper.is_symlink()
    assert not hook.is_symlink()


def test_reinstall_restores_first_regular_original(install_env):
    i = install_env
    i.entry.parent.mkdir(parents=True)
    i.entry.write_text('-- first original\n')
    i.run()
    (i.repo / 'hypr/templates/hyprland.lua').write_text('-- upgraded entry\n')
    i.run()
    i.run('--uninstall')
    assert i.entry.read_text() == '-- first original\n'


def test_absent_owned_paths_removed_and_user_settings_kept(install_env):
    i = install_env
    i.run()
    (i.cfg / 'kuwai/hypr/user.lua').write_text('-- custom settings\n')
    i.run('--uninstall')
    assert not i.entry.exists()
    assert not any((i.cfg / 'systemd/user' / u).is_symlink() for u in UNITS)
    assert (i.cfg / 'kuwai/hypr/user.lua').read_text() == '-- custom settings\n'


def test_environmentd_puts_local_bin_on_the_session_path_and_uninstall_removes_it(install_env):
    i = install_env
    dropin = i.cfg / 'environment.d/kuwai.conf'
    out = i.run()
    assert dropin.is_symlink()
    assert dropin.read_text() == 'PATH=${HOME}/.local/bin${PATH:+:${PATH}}\n'
    assert ".local/bin isn't on your PATH" in out
    i.run('--uninstall')
    assert not dropin.exists() and not dropin.is_symlink()


def test_uninstall_preserves_user_edits_as_conflict(install_env):
    i = install_env
    i.entry.parent.mkdir(parents=True)
    i.entry.write_text('-- first original\n')
    i.run()
    i.entry.write_text('-- subsequent user edit\n')
    output = i.run('--uninstall')
    assert i.entry.read_text() == '-- subsequent user edit\n'
    assert 'conflict' in output.lower()


def test_original_unit_enablement_survives_reinstall(install_env):
    i = install_env
    i.services.write_text(json.dumps({UNITS[0]: 'enabled', UNITS[1]: 'disabled', UNITS[2]: 'enabled'}))
    i.run()
    i.run()
    i.run('--uninstall')
    recorded = json.loads(i.services.read_text())
    assert {u: recorded.get(u) for u in UNITS[:3]} == {UNITS[0]: 'enabled', UNITS[1]: 'disabled', UNITS[2]: 'enabled'}
    assert all(v == 'disabled' for u, v in recorded.items() if u not in UNITS[:3]), recorded


def test_custom_xdg_paths_restore_originals(install_env):
    i = install_env
    i.cfg = i.home.parent / 'custom config'
    i.entry = i.cfg / 'kuwai/hypr/hyprland.lua'
    i.env['XDG_CONFIG_HOME'] = str(i.cfg)
    i.env['XDG_STATE_HOME'] = str(i.home.parent / 'custom state')
    i.env['XDG_DATA_HOME'] = str(i.home.parent / 'custom data')
    stable = Path(i.env['XDG_DATA_HOME']) / 'kuwai/hypr'
    stable.mkdir(parents=True)
    (stable / 'init.lua').write_text('-- fixture\n')
    i.entry.parent.mkdir(parents=True)
    i.entry.write_text('-- custom original\n')
    i.run()
    i.run('--uninstall')
    assert i.entry.read_text() == '-- custom original\n'


def test_dry_run_writes_nothing(install_env):
    i = install_env
    def snapshot():
        return {str(p): (p.readlink() if p.is_symlink() else p.read_bytes() if p.is_file() else None)
                for p in i.home.parent.rglob('*')}
    before = snapshot()
    i.run('--dry-run')
    i.run('--uninstall', '--dry-run')
    assert snapshot() == before


def _legacy_backup(i, stamp, content):
    """What the previous installer left: <state>/backup/<time>/ with a MANIFEST of $HOME-relative paths."""
    d = Path(i.env['XDG_STATE_HOME']) / 'kuwai/backup' / stamp
    rel = i.entry.relative_to(i.home)
    (d / rel).parent.mkdir(parents=True)
    (d / rel).write_text(content)
    (d / 'MANIFEST').write_text(f'{rel}\n')


def test_upgrade_from_legacy_backups_restores_the_oldest(install_env):
    i = install_env
    _legacy_backup(i, '20260101-000000', '-- the real original\n')
    _legacy_backup(i, '20260601-000000', '-- an earlier kuwai entry\n')
    i.entry.parent.mkdir(parents=True)
    i.entry.write_text('-- an earlier kuwai entry, v2\n')
    i.run()
    i.run('--uninstall')
    assert i.entry.read_text() == '-- the real original\n'


def test_uninstall_with_only_legacy_backups(install_env):
    i = install_env
    _legacy_backup(i, '20260101-000000', '-- the real original\n')
    _legacy_backup(i, '20260601-000000', '-- an earlier kuwai entry\n')
    i.entry.parent.mkdir(parents=True)
    i.entry.write_text('-- whatever kuwai left\n')
    i.run('--uninstall')
    assert i.entry.read_text() == '-- the real original\n'


def _fonts(install_env, families):
    tools = Path(install_env.env['PATH'].split(':')[0])
    stub = tools / 'fc-list'
    stub.write_text('#!/bin/sh\ncat <<"EOF"\n' + '\n'.join(families) + '\nEOF\n')
    stub.chmod(0o755)
    return install_env.run('--dry-run')


def test_fonts_inter_is_the_face_and_needs_no_aur(install_env):
    out = _fonts(install_env, ['Inter', 'Inter Display', 'Symbols Nerd Font Mono,Symbols Nerd Font'])
    assert '✓ font: Inter' in out and '✓ font: Symbols Nerd Font' in out
    assert 'AUR' not in out and 'apple-fonts' not in out
    assert 'bundled Geist is the default; SF Pro is used automatically if you install it yourself' in out


def test_fonts_missing_inter_is_offered_from_the_repos_without_stopping(install_env):
    out = _fonts(install_env, ['DejaVu Sans'])
    assert 'missing font: Inter (package inter-font' in out
    assert 'sudo pacman -S --needed' in out and 'inter-font' in out


def test_fonts_sf_pro_stands_in_for_inter_when_installed(install_env):
    out = _fonts(install_env, ['SF Pro Text', 'SF Pro Display', 'SF Pro Rounded', 'Symbols Nerd Font'])
    assert 'missing font: Inter' not in out
    assert 'SF Pro (found: the shell uses it ahead of bundled Geist)' in out


def _without_python(install_env):
    """A PATH with the fixture's tools and every system command but python."""
    nopy = install_env.home.parent / 'nopython'
    nopy.mkdir()
    for d in ('/usr/bin', '/bin'):
        for name in os.listdir(d) if os.path.isdir(d) else []:
            if name.startswith('python') or (nopy / name).is_symlink() or (nopy / name).exists():
                continue
            (nopy / name).symlink_to(os.path.join(d, name))
    tools = install_env.env['PATH'].split(':')[0]
    return {'PATH': tools + ':' + str(nopy)}


def test_uninstall_without_python_and_nothing_installed_says_so(install_env):
    env = dict(install_env.env, **_without_python(install_env))
    r = subprocess.run(['bash', str(install_env.repo / 'install.sh'), '--uninstall'], env=env, text=True, capture_output=True)
    assert r.returncode == 0, r.stdout + r.stderr
    assert 'Nothing to put back' in r.stdout


def test_install_without_a_user_session_links_and_says_how_to_enable(install_env):
    tools = Path(install_env.env['PATH'].split(':')[0])
    (tools / 'systemctl').write_text('#!/bin/sh\necho "Failed to connect to user scope bus" >&2\nexit 1\n')
    install_env.env['KUWAI_SYSROOT'] = str(install_env.home.parent / 'sysroot')
    out = install_env.run()
    assert 'no user session' in out and 'systemctl --user enable' in out
    assert (install_env.home / '.config/systemd/user/kuwai-auth.service').is_symlink()


def test_the_glyph_font_is_the_package_that_has_it():
    text = (ROOT / 'packages/fonts.txt').read_text()
    assert 'Symbols Nerd Font:ttf-nerd-fonts-symbols' in text
    assert 'Theme.fontGlyph' not in text
    assert '"Symbols Nerd Font"' in (ROOT / 'shell/config/Theme.qml').read_text()


def test_install_no_services_skips_unit_links(install_env):
    out = install_env.run('--no-services')
    assert 'skipped (--no-services)' in out
    assert not any((install_env.cfg / 'systemd/user' / u).exists() for u in UNITS)


def test_install_print_missing_lists_missing_packages_only(install_env):
    core = install_env.repo / 'packages/core.txt'
    core.write_text(core.read_text() + 'kuwai-no-such-bin-xyz:kuwai-missing-pkg\n')
    out = install_env.run('--print-missing')
    assert 'kuwai-missing-pkg' in out.splitlines()


def _doctor_fails(i):
    p = i.repo / 'bin/kuwai-doctor'
    p.write_text('#!/bin/sh\necho "session check failed"\nexit 1\n')
    p.chmod(0o755)
    for k in ('WAYLAND_DISPLAY', 'HYPRLAND_INSTANCE_SIGNATURE'):
        i.env.pop(k, None)


def test_a_headless_install_succeeds_and_leaves_the_session_checks_for_login(install_env):
    i = install_env
    _doctor_fails(i)
    out = i.run()
    assert 'session check failed' not in out
    assert 'kuwai doctor' in out


def test_inside_the_session_a_failing_check_still_fails_the_install(install_env):
    i = install_env
    _doctor_fails(i)
    i.env['HYPRLAND_INSTANCE_SIGNATURE'] = 'fixture'
    r = subprocess.run(['bash', str(i.repo / 'install.sh')], env=i.env, text=True, capture_output=True)
    assert r.returncode != 0


def test_a_path_no_legacy_backup_knew_keeps_its_current_file(install_env):
    i = install_env
    d = Path(i.env['XDG_STATE_HOME']) / 'kuwai/backup/20260101-000000'
    (d / '.config/waybar').mkdir(parents=True)
    (d / '.config/waybar/config').write_text('{}\n')
    (d / 'MANIFEST').write_text('.config/waybar/config\n')
    i.entry.parent.mkdir(parents=True)
    i.entry.write_text('-- mine, never managed by the old installer\n')
    i.run()
    i.run('--uninstall')
    assert i.entry.read_text() == '-- mine, never managed by the old installer\n'


def test_reinstall_keeps_your_edit_and_leaves_the_new_entry_beside_it(install_env):
    i = install_env
    i.run()
    i.entry.write_text('-- installed entry\n-- my edit\n')
    (i.repo / 'hypr/templates/hyprland.lua').write_text('-- upgraded entry\n')
    out = i.run()
    assert i.entry.read_text() == '-- installed entry\n-- my edit\n'
    assert (i.entry.parent / 'hyprland.lua.kuwai-new').read_text() == '-- upgraded entry\n'
    assert 'hyprland.lua.kuwai-new' in out


def test_a_hyprland_lua_kuwai_did_not_write_is_never_touched(install_env):
    i = install_env
    own = i.cfg / 'hypr/hyprland.lua'
    own.parent.mkdir(parents=True)
    own.write_text('-- omarchy\n')
    (i.cfg / 'hypr/monitors.lua').write_text('-- omarchy monitors\n')
    out = i.run()
    assert own.read_text() == '-- omarchy\n'
    assert (i.cfg / 'hypr/monitors.lua').read_text() == '-- omarchy monitors\n'
    assert i.entry.read_text() == '-- installed entry\n'
    assert (i.cfg / 'kuwai/hypr/monitors.lua').exists() and (i.cfg / 'kuwai/hypr/user.lua').exists()
    assert 'not kuwai' in out
    i.run('--uninstall')
    assert own.read_text() == '-- omarchy\n'
    assert not i.entry.exists()


def test_untouched_stubs_go_with_uninstall(install_env):
    i = install_env
    i.run()
    i.run('--uninstall')
    assert not (i.cfg / 'kuwai/hypr/monitors.lua').exists()
    assert not (i.cfg / 'kuwai/hypr/user.lua').exists()


def test_an_older_install_keeps_its_layout_until_asked(install_env):
    i = install_env
    old = i.cfg / 'hypr/hyprland.lua'
    old.parent.mkdir(parents=True)
    old.write_text('-- KUWAI_ROOT an older kuwai entry\n')
    out = i.run()
    assert old.read_text() == '-- installed entry\n'
    assert not i.entry.exists()
    assert '--separate-session' in out


def _old_installer_wrote(i, original):
    old = i.cfg / 'hypr/hyprland.lua'
    old.parent.mkdir(parents=True)
    old.write_text(original)
    orig = [sys.executable, str(i.repo / 'bin/kuwai_install.py'), '--state', str(Path(i.env['XDG_STATE_HOME']) / 'kuwai')]
    subprocess.run([*orig, 'remember', str(old)], env=i.env, check=True)
    old.write_text('-- installed entry\n')
    subprocess.run([*orig, 'installed', str(old)], env=i.env, check=True)
    (i.cfg / 'hypr/user.lua').write_text('-- my binds\n')
    return old


def test_separate_session_gives_hypr_back(install_env):
    i = install_env
    old = _old_installer_wrote(i, '-- omarchy\n')
    i.run()
    assert old.read_text() == '-- installed entry\n' and not i.entry.exists()
    i.run('--separate-session')
    assert old.read_text() == '-- omarchy\n'
    assert i.entry.read_text() == '-- installed entry\n'
    assert (i.cfg / 'kuwai/hypr/user.lua').read_text() == '-- my binds\n'
    assert (i.cfg / 'hypr/user.lua').read_text() == '-- my binds\n'
    i.run()
    assert old.read_text() == '-- omarchy\n'
    i.run('--uninstall')
    assert old.read_text() == '-- omarchy\n'
    assert not i.entry.exists()


def test_the_login_entry_is_offered_without_a_terminal(install_env):
    i = install_env
    (i.repo / 'system').mkdir()
    shutil.copy2(ROOT / 'system/session', i.repo / 'system/session')
    shutil.copy2(ROOT / 'system/kuwai.desktop', i.repo / 'system/kuwai.desktop')
    shutil.copy2(ROOT / 'system/release.sh', i.repo / 'system/release.sh')
    shutil.copy2(ROOT / 'bin/kuwai-session', i.repo / 'bin/kuwai-session')
    i.env['KUWAI_SYSROOT'] = str(i.home.parent / 'sysroot')
    out = i.run()
    assert "root's checked copy of a signed release" in out and 'kuwai setup' in out
    assert 'sudo ' + str(i.repo / 'system/session') + ' --trust-clone' in out
    subprocess.run([str(i.repo / 'system/session'), '--trust-clone'], env=i.env, check=True, capture_output=True)
    assert '"kuwai" is on the login screen' in i.run()


def test_a_stand_in_root_adds_the_login_entry_without_sudo(install_env, tmp_path):
    i = install_env
    (i.repo / 'system').mkdir()
    for rel in ('system/session', 'system/kuwai.desktop', 'system/release.sh', 'bin/kuwai-session'):
        shutil.copy2(ROOT / rel, i.repo / rel)
    sysroot = i.home.parent / 'sysroot'
    i.env['KUWAI_SYSROOT'] = str(sysroot)
    log = tmp_path / 'ran.log'
    roots = sysroot / 'usr/local/lib/kuwai/current/system'
    roots.mkdir(parents=True)
    (roots / 'session').write_text(f'#!/bin/sh\necho "root\'s copy $*" >> {log}\n')
    (roots / 'session').chmod(0o755)
    stubs = tmp_path / 'stubs'
    stubs.mkdir()
    (stubs / 'sudo').write_text(f'#!/bin/sh\necho "sudo $*" >> {log}\nexit 1\n')
    (stubs / 'sudo').chmod(0o755)
    i.env['PATH'] = f"{stubs}:{i.env['PATH']}"
    i.run()
    assert log.read_text().splitlines() == ["root's copy "], "a stand-in root needs no sudo, and no terminal to ask for it"


def test_uninstall_never_touches_units_kuwai_did_not_record(install_env):
    i = install_env
    i.services.write_text(json.dumps({u: 'enabled' for u in UNITS}))
    i.run('--uninstall')
    assert json.loads(i.services.read_text()) == {u: 'enabled' for u in UNITS}


def test_a_unit_without_an_install_section_is_not_enabled(install_env):
    i = install_env
    (i.repo / 'systemd/kuwai-shell.service').write_text('[Unit]\nDescription=static\n')
    i.run()
    s = json.loads(i.services.read_text())
    assert s.get('kuwai-shell.service') != 'enabled'
    assert s['kuwai-auth.service'] == 'enabled'


def test_collectors_start_only_when_asked_and_the_answer_is_kept(install_env):
    i = install_env
    i.run()
    s = json.loads(i.services.read_text())
    assert s.get('kuwai-clipboard.service') != 'enabled' and s.get('kuwai-feeds.service') != 'enabled'
    conf = i.home / '.config/kuwai/collect.conf'
    assert conf.read_text().split() == ['clipboard=off', 'feeds=off']
    i.run('--clipboard')
    assert json.loads(i.services.read_text())['kuwai-clipboard.service'] == 'enabled'
    i.run()
    assert 'clipboard=on' in conf.read_text().split(), 'a later run keeps the earlier answer'
    assert json.loads(i.services.read_text()).get('kuwai-feeds.service') != 'enabled'



def test_offline_install_reads_enablement_from_the_links(install_env):
    i = install_env
    wants = i.cfg / 'systemd/user/default.target.wants'
    wants.mkdir(parents=True)
    (wants / UNITS[0]).symlink_to('/nowhere')
    i.env['TEST_NO_BUS'] = '1'
    i.run()
    rec = json.loads((Path(i.env['XDG_STATE_HOME']) / 'kuwai/original/manifest.json').read_text())
    assert rec['units'][UNITS[0]] == 'enabled' and rec['units'][UNITS[1]] == 'disabled'
    i.run('--uninstall')
    assert (wants / UNITS[0]).readlink() == Path('/nowhere')


def test_a_failed_unit_restore_keeps_the_record_to_retry(install_env):
    i = install_env
    i.services.write_text(json.dumps({UNITS[0]: 'enabled'}))
    i.run()
    i.env['TEST_FAIL_ENABLE'] = UNITS[0]
    r = subprocess.run(['bash', str(i.repo / 'install.sh'), '--uninstall'], env=i.env, text=True, capture_output=True)
    assert r.returncode != 0 and 'again' in r.stdout
    assert (Path(i.env['XDG_STATE_HOME']) / 'kuwai/original/manifest.json').exists()
    del i.env['TEST_FAIL_ENABLE']
    i.run('--uninstall')
    assert json.loads(i.services.read_text())[UNITS[0]] == 'enabled'
    assert not i.entry.exists()


def test_uninstall_disables_units_that_were_never_started(install_env):
    """systemd removes the link, then can't stop a unit it never loaded (exit 5): that is not a failed restore."""
    i = install_env
    i.run()
    i.env['TEST_NOT_LOADED'] = '1'
    r = subprocess.run(['bash', str(i.repo / 'install.sh'), '--uninstall'], env=i.env, text=True, capture_output=True)
    assert r.returncode == 0, r.stdout + r.stderr
    assert 'again' not in r.stdout
    assert not i.entry.exists()


def test_a_planted_link_never_redirects_a_new_config(install_env, tmp_path):
    i = install_env
    target = tmp_path / 'outside' / 'victim'
    target.parent.mkdir()
    d = i.home / '.config/kuwai/hypr'
    d.mkdir(parents=True, exist_ok=True)
    (d / 'monitors.lua').symlink_to(target)
    i.run()
    assert not target.exists(), "the empty monitors.lua is never written through a link"


def test_a_fresh_install_without_hyde_gets_a_wallpaper_once(install_env):
    """The VM's first login was a flat grey desktop: no HyDE, so no wallpaper."""
    import hashlib
    digest = hashlib.sha256(b'JPEG').hexdigest()
    themes = install_env.repo / 'themes/kuwai-night'
    themes.mkdir(parents=True)
    (themes / 'wallpapers.tsv').write_text(f'# name\turl\tpin\n01-night\thttps://example.invalid/night.jpg\tsha256:{digest}\n')
    (themes / 'CREDITS.txt').write_text('credits\n')
    tools = Path(install_env.env['PATH'].split(':')[0])
    (tools / 'curl').write_text('#!/bin/sh\nwhile [ $# -gt 0 ]; do [ "$1" = -o ] && { printf JPEG > "$2"; }; shift; done\n')
    (tools / 'file').write_text('#!/bin/sh\necho image/jpeg\n')
    state = install_env.home / '.local/state/kuwai'
    out = install_env.run()
    assert "kuwai Night's wallpaper (01-night)" in out
    assert (state / 'wallpaper').resolve() == (state / 'wallpapers/01-night.jpg').resolve()
    assert (state / 'wallpapers/CREDITS.txt').exists()
    again = install_env.run()
    assert 'yours, kept' in again


def test_a_wallpaper_that_isnt_an_image_is_not_used(install_env):
    import hashlib
    digest = hashlib.sha256(b'<html>').hexdigest()
    themes = install_env.repo / 'themes/kuwai-night'
    themes.mkdir(parents=True)
    (themes / 'wallpapers.tsv').write_text(f'01-night\thttps://example.invalid/night.jpg\tsha256:{digest}\n')
    (themes / 'CREDITS.txt').write_text('credits\n')
    tools = Path(install_env.env['PATH'].split(':')[0])
    (tools / 'curl').write_text('#!/bin/sh\nwhile [ $# -gt 0 ]; do [ "$1" = -o ] && { printf "<html>" > "$2"; }; shift; done\n')
    (tools / 'file').write_text('#!/bin/sh\necho text/html\n')
    out = install_env.run()
    assert "isn't an image" in out
    assert not (install_env.home / '.local/state/kuwai/wallpaper').exists()


def test_an_unpinned_or_wrong_digest_default_wallpaper_is_not_used(install_env):
    themes = install_env.repo / 'themes/kuwai-night'
    themes.mkdir(parents=True)
    (themes / 'wallpapers.tsv').write_text('01-night\thttps://example.invalid/night.jpg\n')
    (themes / 'CREDITS.txt').write_text('credits\n')
    tools = Path(install_env.env['PATH'].split(':')[0])
    (tools / 'curl').write_text('#!/bin/sh\nwhile [ $# -gt 0 ]; do [ "$1" = -o ] && { printf JPEG > "$2"; }; shift; done\n')
    (tools / 'file').write_text('#!/bin/sh\necho image/jpeg\n')
    out = install_env.run()
    assert 'no checksum pin' in out
    assert not (install_env.home / '.local/state/kuwai/wallpaper').exists()

    (themes / 'wallpapers.tsv').write_text('01-night\thttps://example.invalid/night.jpg\tsha256:' + '0' * 64 + '\n')
    out2 = install_env.run()
    assert "isn't the file kuwai Night lists" in out2
    assert not (install_env.home / '.local/state/kuwai/wallpaper').exists()


@pytest.mark.parametrize("edited", [True, False])
def test_uninstall_cleans_overlay_without_overwriting_edits_or_original_masks(install_env, edited):
    i = install_env
    i.env['KUWAI_PLATFORM'] = 'omarchy'
    entry = i.cfg / 'hypr/hyprland.lua'
    backup = i.cfg / 'kuwai/omarchy-hyprland.lua.bak'
    shim = i.home / '.local/share/kuwai/bin/compat/omarchy-launch-shell'
    dropin = i.cfg / 'systemd/user/kuwai-shell.service.d/50-omarchy-fallback.conf'
    unit = i.cfg / 'systemd/user/owed.service'
    entry.parent.mkdir(parents=True)
    entry.write_text('stock')
    unit.parent.mkdir(parents=True)
    unit.symlink_to('/dev/null')
    i.run()
    dropin.parent.mkdir(parents=True, exist_ok=True)
    dropin.write_text('[Unit]\nOnFailure=omarchy-fallback-shell.service\n')
    i.env['KUWAI_PLATFORM'] = 'arch'
    i.run('--uninstall', '--dry-run')
    assert shim.exists() and dropin.exists() and backup.read_text() == 'stock'
    if edited:
        entry.write_text('edited')
        dropin.write_text('custom')
    i.run('--uninstall')
    i.run('--uninstall')
    assert entry.read_text() == ('edited' if edited else 'stock')
    assert unit.readlink() == Path('/dev/null')
    assert not shim.exists()
    if edited:
        assert dropin.read_text() == 'custom'
    else:
        assert not dropin.exists() and not backup.exists()


def test_overlay_restores_preexisting_launcher_and_dropin(install_env):
    i = install_env
    i.env['KUWAI_PLATFORM'] = 'omarchy'
    shim = i.home / '.local/share/kuwai/bin/compat/omarchy-launch-shell'
    dropin = i.cfg / 'systemd/user/kuwai-shell.service.d/50-omarchy-fallback.conf'
    target = i.home / 'custom-launcher'
    target.write_text('mine')
    shim.parent.mkdir(parents=True)
    shim.symlink_to(target)
    dropin.parent.mkdir(parents=True)
    dropin.write_text('original')
    i.run()
    assert target.read_text() == 'mine'
    assert not shim.is_symlink() and os.access(shim, os.X_OK)
    i.run('--uninstall')
    assert shim.readlink() == target
    assert dropin.read_text() == 'original'


@pytest.mark.parametrize("version", ["0.56.2", "unknown"])
def test_wrong_or_unreadable_version_stops_before_configuration(install_env, version):
    i = install_env
    (Path(i.env["PATH"].split(":")[0]) / "Hyprland").write_text(f"#!/bin/sh\necho Hyprland {version}\n")
    r = subprocess.run([i.repo / "install.sh"], env=i.env, text=True, capture_output=True)
    assert r.returncode and "unchanged" in r.stdout and not i.entry.exists()


def test_package_download_interrupted_before_config(install_env):
    i = install_env
    (i.repo / "packages/core.txt").write_text("not-installed:fixture\n")
    tool = Path(i.env["PATH"].split(":")[0]) / "sudo"
    tool.write_text("#!/bin/sh\necho connection lost >&2\nexit 1\n")
    tool.chmod(0o755)
    r = subprocess.run([i.repo / "install.sh", "--deps"], env=i.env, text=True, capture_output=True)
    assert r.returncode and "desktop files are unchanged" in r.stderr and not i.entry.exists()


def test_full_disk_during_staging_keeps_original_and_can_resume(install_env):
    i = install_env
    i.entry.parent.mkdir(parents=True)
    i.entry.write_text("other desktop")
    tool = Path(i.env["PATH"].split(":")[0]) / "cp"
    tool.write_text("""#!/bin/sh
case "$*" in *hyprland.lua*) echo 'No space left on device' >&2; exit 1;; esac
exec /usr/bin/cp "$@"
""")
    tool.chmod(0o755)
    r = subprocess.run([i.repo / "install.sh"], env=i.env, text=True, capture_output=True)
    assert r.returncode and "No space left" in r.stderr and "rerun" in r.stderr
    assert i.entry.read_text() == "other desktop"
    tool.unlink()
    i.run()
    i.run("--uninstall")
    assert i.entry.read_text() == "other desktop"


def test_unreadable_receipt_is_never_replaced(install_env):
    i = install_env
    receipt = Path(i.env["XDG_STATE_HOME"]) / "kuwai/original/manifest.json"
    receipt.parent.mkdir(parents=True)
    receipt.write_text("{")
    r = subprocess.run([i.repo / "install.sh"], env=i.env, text=True, capture_output=True)
    assert r.returncode and "backup record" in r.stderr
    assert receipt.read_text() == "{" and not i.entry.exists()


def desktop_files(home):
    files = {}
    for p in home.rglob("*"):
        if p.is_symlink():
            files[str(p.relative_to(home))] = ("link", os.readlink(p))
        elif p.is_file():
            files[str(p.relative_to(home))] = (p.stat().st_mode, p.read_bytes())
    return files


def test_every_desktop_file_survives_install_twice_and_uninstall(install_env):
    i = install_env
    for name in ("hypr/hyprland.lua", "fastfetch/config.jsonc", "mpv/mpv.conf", "waybar/config", "chrome-flags.conf",
                 "systemd/user/kuwai-shell.service", "kuwai/notes.md"):
        f = i.cfg / name
        f.parent.mkdir(parents=True, exist_ok=True)
        f.write_bytes(b"personal settings\n")
        f.chmod(0o600)
    (i.cfg / "systemd/user/kuwai-feeds.service").symlink_to("/dev/null")
    (i.cfg / "kuwai/collect.conf.new").symlink_to("../waybar/config")
    before = desktop_files(i.home)
    i.run()
    installed = desktop_files(i.home)
    i.run()
    assert desktop_files(i.home) == installed
    i.run("--uninstall")
    after = desktop_files(i.home)
    additions = after.keys() - before.keys()
    assert {k for k in additions if not k.startswith(".local/state/kuwai/")} == {".config/kuwai/collect.conf"}
    assert {k: v for k, v in after.items() if k not in additions} == before
    assert after[".config/kuwai/collect.conf"][1] == b"clipboard=off\nfeeds=off\n"


def test_uninstall_takes_the_colours_out_of_every_app(install_env):
    i = install_env
    shutil.copy2(ROOT / "bin/kuwai-look", i.repo / "bin/kuwai-look")
    shutil.copytree(ROOT / "lib", i.repo / "lib", dirs_exist_ok=True, ignore=shutil.ignore_patterns("__pycache__"))
    shutil.copytree(ROOT / "themes", i.repo / "themes")
    kitty = i.cfg / "kitty/kitty.conf"
    kitty.parent.mkdir(parents=True)
    kitty.write_text("font_size 11\n")
    (i.cfg / "gtk-3.0").mkdir()
    i.run()
    settled = desktop_files(i.home)
    look = [sys.executable, "-B", str(i.repo / "bin/kuwai-look")]
    done = subprocess.run([*look, "theme", "kuwai-night", "--no-apply"], env=i.env, text=True, capture_output=True)
    assert done.returncode == 0, done.stderr
    assert kitty.read_text() != "font_size 11\n"
    assert (i.cfg / "gtk-3.0/kuwai.css").is_file()
    said = i.run("--uninstall", "--dry-run")
    assert "colours" in said and (i.cfg / "gtk-3.0/kuwai.css").is_file()
    i.run("--uninstall")
    assert kitty.read_text() == "font_size 11\n"
    left = {k for k in desktop_files(i.home).keys() - settled.keys() if not k.startswith((".config/kuwai/", ".local/state/kuwai/", ".cache/"))}
    assert left == set()


@pytest.mark.parametrize("edited", [True, False])
def test_uninstall_restores_video_migrations_and_keeps_later_edits(install_env, edited):
    i = install_env
    for name in ("kuwai-migrations", "kuwai-video"):
        shutil.copy2(ROOT / "bin" / name, i.repo / "bin" / name)
    (i.repo / "migrations").mkdir()
    for name in ("0010-hardware-video-flags.sh", "0011-mpv-quality-profiles.sh"):
        shutil.copy2(ROOT / "migrations" / name, i.repo / "migrations" / name)
    conf = i.cfg / "mpv/mpv.conf"
    conf.parent.mkdir(parents=True)
    conf.write_text("volume=15\n")
    conf.chmod(0o600)
    flags = i.cfg / "chrome-flags.conf"
    flags.write_text("--custom-flag\n")
    dri, drm = i.home.parent / "dri", i.home.parent / "drm"
    dri.mkdir()
    (dri / "renderD128").touch()
    (drm / "renderD128/device").mkdir(parents=True)
    (drm / "renderD128/device/vendor").write_text("0x8086\n")
    (i.repo / "bin/kuwai-video").write_text(
        "#!/usr/bin/env python3\nimport os, runpy\n"
        f"os.environ.update(KUWAI_DEV_DRI={str(dri)!r}, KUWAI_SYS_DRM={str(drm)!r})\n"
        f"runpy.run_path({str(ROOT / 'bin/kuwai-video')!r}, run_name='__main__')\n")
    i.run()
    assert "kuwai-profiles" in conf.read_text()
    assert flags.read_text() != "--custom-flag\n"
    if edited:
        conf.write_text("volume=75\n")
        flags.write_text("--owner-edit\n")
    i.run("--uninstall", "--dry-run")
    assert (conf.parent / "kuwai-profiles.conf").is_file()
    i.run("--uninstall")
    assert conf.read_text() == ("volume=75\n" if edited else "volume=15\n")
    assert conf.stat().st_mode & 0o777 == 0o600
    assert flags.read_text() == ("--owner-edit\n" if edited else "--custom-flag\n")
    assert not (conf.parent / "kuwai-profiles.conf").exists()
    assert not (conf.parent / "scripts/kuwai-profile.lua").exists()


def test_interrupted_install_leaves_later_edits_and_unrelated_files_alone(install_env):
    i = install_env
    i.entry.parent.mkdir(parents=True)
    i.entry.write_text("original")
    state = Path(i.env["XDG_STATE_HOME"]) / "kuwai"
    receipt = state / "original"
    receipt.mkdir(parents=True)
    unrelated = i.home / "other-app"
    unrelated.write_text("other app")
    (receipt / "manifest.tmp").symlink_to(unrelated)
    sentinel = i.entry.with_name(".hyprland.lua.kuwai-restore")
    sentinel.write_text("keep")
    subprocess.run([sys.executable, i.repo / "bin/kuwai_install.py", "--state", state, "remember", i.entry],
                   env=i.env, check=True)
    i.entry.write_text("my edit after a failed install")
    i.run()
    assert i.entry.read_text() == "my edit after a failed install"
    i.run("--uninstall")
    assert i.entry.read_text() == "my edit after a failed install"
    assert unrelated.read_text() == "other app" and sentinel.read_text() == "keep"


@pytest.mark.parametrize("entry", ["manifest.json", "files"])
def test_linked_backup_storage_refused_before_configuration(install_env, entry):
    i = install_env
    receipt = Path(i.env["XDG_STATE_HOME"]) / "kuwai/original"
    receipt.mkdir(parents=True)
    (receipt / entry).symlink_to(i.home / "missing")
    result = subprocess.run([i.repo / "install.sh"], env=i.env, text=True, capture_output=True)
    assert result.returncode and "backup record" in result.stderr
    assert not i.entry.exists() and not (i.home / "missing").exists()


def test_reinstall_preserves_the_actual_preference_files(install_env):
    i = install_env
    i.run()
    state = Path(i.env["XDG_STATE_HOME"]) / "kuwai"
    paths = (state / "channel", state / "dev-root", i.cfg / "kuwai/collect.conf")
    for p in paths:
        os.utime(p, (100, 100))
    i.run()
    assert all(p.stat().st_mtime == 100 for p in paths)
    i.run("--clipboard")
    assert "clipboard=on" in paths[-1].read_text()


@pytest.mark.parametrize("name", ["channel", "dev-root", "collect.conf"])
def test_install_never_writes_through_linked_preferences(install_env, name):
    i = install_env
    source = i.home / "personal"
    source.write_text("unchanged")
    folder = i.cfg if name == "collect.conf" else Path(i.env["XDG_STATE_HOME"])
    link = folder / "kuwai" / name
    link.parent.mkdir(parents=True)
    link.symlink_to(source)
    i.run()
    if name == "collect.conf":
        result = subprocess.run([i.repo / "install.sh", "--clipboard"], env=i.env, text=True, capture_output=True)
        assert result.returncode and "linked file" in result.stderr
    assert source.read_text() == "unchanged" and link.is_symlink()


def test_first_enable_already_targets_the_pinned_prompt(install_env, tmp_path):
    i = install_env
    sysroot = tmp_path / "root"
    i.env["KUWAI_SYSROOT"] = str(sysroot)
    (sysroot / "usr/local/lib/kuwai/current/shell-auth").mkdir(parents=True)
    unit = sysroot / "etc/systemd/user/kuwai-auth.service"
    unit.parent.mkdir(parents=True)
    stable = i.home / ".local/share/kuwai"
    (stable / "bin").mkdir()
    pin = stable / "bin/kuwai"
    pin.write_text(f"""#!/bin/sh
[ "$*" = 'auth pin' ] || exit 0
unlink "$XDG_CONFIG_HOME/systemd/user/kuwai-auth.service"
touch "{unit}"
""")
    pin.chmod(0o755)
    tools = tmp_path / "tools"
    (tools / "sudo").write_text("#!/bin/sh\nexit 99\n")
    (tools / "sudo").chmod(0o755)
    service = tools / "systemctl"
    log = tmp_path / "enabled"
    service.write_text(service.read_text() + f"""
if a[:2] == ['enable', 'kuwai-auth.service']:
    with open('{log}', 'a') as f:
        print('root' if os.path.isfile('{unit}') else 'user', file=f)
""")
    for _ in range(2):
        subprocess.run(["script", "-qefc", "bash ./install.sh --yes --no-clipboard --no-feeds", "/dev/null"], env=i.env,
                       cwd=i.repo, stdin=subprocess.DEVNULL, capture_output=True, timeout=30, check=True)
    assert log.read_text().splitlines() == ["root", "root"]


def test_interrupted_clone_never_occupies_the_live_checkout(install_env, tmp_path):
    i = install_env
    stable = i.home / ".local/share/kuwai"
    stable.rename(tmp_path / "original")
    git = tmp_path / "tools/git"
    git.write_text("""#!/bin/bash
if [ "$1" = clone ]; then
    dest=${!#}
    mkdir -p "$dest/hypr" || exit 1
    echo partial > "$dest/data"
    [ -z "$FAIL_CLONE" ] || exit 1
    echo complete > "$dest/hypr/init.lua"
fi
exit 0
""")
    result = subprocess.run([i.repo / "install.sh"], env=dict(i.env, FAIL_CLONE="1"), capture_output=True)
    assert result.returncode and not stable.exists()
    i.run()
    assert (stable / "hypr/init.lua").read_text().strip() == "complete"
