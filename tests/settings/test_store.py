"""Real settings entry points, isolated XDG roots; no shell/session invocation."""
import importlib.machinery
import importlib.util
import json
import os
from pathlib import Path
import subprocess
import pytest

ROOT = Path(__file__).resolve().parents[2]

@pytest.fixture
def store(tmp_path):
    cfg = tmp_path / 'config'
    path = cfg / 'kuwai/settings.json'
    path.parent.mkdir(parents=True)
    path.write_text('{"clock24":false,"hoverDelay":0,"future":{"kept":[null,[]]}}\n')
    env = dict(os.environ, HOME=str(tmp_path), XDG_CONFIG_HOME=str(cfg))
    def run(*args, cli=False):
        return subprocess.run([str(ROOT/'bin'/('kuwai' if cli else 'kuwai-settings')), *args], env=env, text=True, capture_output=True)
    return path, env, run

@pytest.mark.parametrize('key,value', [('unknownSetting','true'),('idleOwner','typo'),('clock24','0'),('textScale','9'),('hoverDelay','-1'),('favoriteThemes','null'),('sleepAt','25:90')])
def test_cli_rejects_invalid_patch_without_touching_file(store,key,value):
    path, _, run = store
    before = path.read_bytes()
    result = run('set',key,value,cli=True)
    assert result.returncode != 0, result.stdout
    assert path.read_bytes() == before


def test_roundtrip_false_zero_arrays_unknown_and_reset(store):
    path, _, run = store
    assert run('set','favoriteThemes','[]').returncode == 0
    doc = json.loads(path.read_text())
    assert doc['clock24'] is False and doc['hoverDelay'] == 0
    assert doc['future'] == {'kept':[None,[]]}
    assert doc['_schemaVersion'] == 1
    assert path.stat().st_mode & 0o777 == 0o600
    assert run('reset','clock24').returncode == 0
    assert 'clock24' not in json.loads(path.read_text())
    assert json.loads(run('get','clock24').stdout) is True


def test_cooperative_writers_merge_distinct_fields(store):
    path, env, _ = store
    procs = [subprocess.Popen([str(ROOT/'bin/kuwai-settings'),'set',key,value], env=env, stdout=subprocess.PIPE, stderr=subprocess.PIPE) for key,value in [('showSeconds','true'),('workspaceCount','7')]]
    for p in procs:
        _, err = p.communicate(timeout=8)
        assert p.returncode == 0, err
    doc = json.loads(path.read_text())
    assert doc['showSeconds'] is True and doc['workspaceCount'] == 7
    assert doc['future']['kept'] == [None,[]]

@pytest.mark.parametrize('content', ['{broken', '[]', '{"clock24":"false"}', '{"_schemaVersion":99,"clock24":true}'])
def test_invalid_or_future_document_is_not_replaced(store,content):
    path, _, run = store
    path.write_text(content)
    assert run('set','showSeconds','true').returncode != 0
    assert path.read_text() == content


def test_migration_dry_run_and_backup_are_lossless(store):
    path, _, run = store
    before = '{"clock24":"bad","hoverDelay":0,"future":[null,[]]}'
    path.write_text(before)
    preview = run('migrate','--dry-run')
    assert preview.returncode == 0, preview.stderr
    assert 'clock24' in json.loads(preview.stdout)['invalid']
    assert path.read_text() == before
    migrated = run('migrate')
    assert migrated.returncode == 0, migrated.stderr
    report = json.loads(migrated.stdout)
    assert Path(report['backup']).read_text() == before
    doc = json.loads(path.read_text())
    assert 'clock24' not in doc and doc['hoverDelay'] == 0 and doc['future'] == [None,[]]


def test_interrupted_replace_keeps_original(store,monkeypatch):
    path, _, _ = store
    loader = importlib.machinery.SourceFileLoader('settings_fixture',str(ROOT/'bin/kuwai-settings'))
    spec = importlib.util.spec_from_loader('settings_fixture',loader)
    mod = importlib.util.module_from_spec(spec); loader.exec_module(mod)
    before = path.read_bytes()
    def fail(*args):
        raise OSError('fixture disk failure')
    monkeypatch.setattr(mod.os,'replace',fail)
    with pytest.raises(OSError):
        mod.atomic_write(path,b'{"clock24":true}\n',before)
    assert path.read_bytes() == before
    assert not list(path.parent.glob('*.tmp'))


def test_compare_before_replace_rejects_an_external_editor(store):
    path, _, _ = store
    loader = importlib.machinery.SourceFileLoader('settings_external_fixture',str(ROOT/'bin/kuwai-settings'))
    spec = importlib.util.spec_from_loader('settings_external_fixture',loader)
    mod = importlib.util.module_from_spec(spec); loader.exec_module(mod)
    before = path.read_bytes()
    external = b'{"clock24":true,"future":"external"}'
    path.write_bytes(external)
    with pytest.raises(ValueError, match='changed externally'):
        mod.atomic_write(path,b'{"clock24":false}\n',before)
    assert path.read_bytes() == external
    assert not list(path.parent.glob('*.tmp'))


@pytest.mark.parametrize('content', ['{"future":NaN}', '{"future":Infinity}'])
def test_nonstandard_json_is_not_silently_rewritten(store,content):
    path, _, run = store
    path.write_text(content)
    assert run('set','showSeconds','true').returncode != 0
    assert path.read_text() == content


@pytest.mark.parametrize('content', ['{"future":1.234567890123456789}', '{"future":1e1000}', '{"future":{"a":1,"a":2}}'])
def test_ambiguous_or_unrepresentable_unknown_data_stays_read_only(store,content):
    path, _, run = store
    path.write_text(content)
    result=run('set','showSeconds','true')
    assert result.returncode != 0
    assert path.read_text() == content


def test_future_large_integer_and_exact_decimal_survive(store):
    path, _, run = store
    path.write_text('{"future":{"id":12345678901234567890123456789,"weight":0.1}}')
    assert run('set','showSeconds','true').returncode == 0
    result=json.loads(path.read_text())['future']
    assert result == {'id':12345678901234567890123456789,'weight':0.1}


def test_empty_xdg_config_home_matches_reader_fallback(tmp_path):
    env=dict(os.environ,HOME=str(tmp_path/'home'),XDG_CONFIG_HOME='')
    result=subprocess.run([str(ROOT/'bin/kuwai'),'set','clock24','false'],env=env,cwd=tmp_path,capture_output=True,text=True)
    assert result.returncode==0,result.stderr
    target=tmp_path/'home/.config/kuwai/settings.json'
    assert target.exists() and json.loads(target.read_text())['clock24'] is False
    assert not (tmp_path/'kuwai/settings.json').exists()


def test_kuwai_get_and_bar_apply_propagate_invalid_read(store,tmp_path):
    path,env,run=store
    path.write_text('{broken')
    assert run('get','clock24',cli=True).returncode!=0
    stubs=tmp_path/'stubs';stubs.mkdir(); marker=tmp_path/'bar-started'
    (stubs/'pgrep').write_text('#!/bin/sh\nexit 1\n')
    (stubs/'setsid').write_text('#!/bin/sh\ntouch "'+str(marker)+'"\n')
    for p in stubs.iterdir():p.chmod(0o755)
    env['PATH']=str(stubs)+':'+env['PATH']
    assert run('bar','apply',cli=True).returncode!=0
    assert not marker.exists()


def test_integral_json_floats_are_valid_and_preserved_by_migration(store):
    path,_,run=store
    path.write_text('{"_schemaVersion":1.0,"idleLockAc":600.0,"hoverDelay":0.0}')
    preview=run('migrate','--dry-run')
    assert preview.returncode==0,preview.stderr
    assert json.loads(preview.stdout)['invalid']==[]
    result=run('set','showSeconds','true')
    assert result.returncode==0,result.stderr
    assert json.loads(path.read_text())['idleLockAc']==600


def test_disk_full_during_flush_preserves_previous_settings(store, monkeypatch):
    import errno
    import runpy
    path, _, _ = store
    mod = runpy.run_path(str(ROOT / "bin/kuwai-settings"))
    before = path.read_bytes()

    def no_room(fd):
        raise OSError(errno.ENOSPC, "disk full")

    monkeypatch.setattr(os, "fsync", no_room)
    with pytest.raises(OSError) as failure:
        mod["atomic_write"](path, b'{}', before)
    assert failure.value.errno == errno.ENOSPC
    assert path.read_bytes() == before and not list(path.parent.glob("*.tmp"))


@pytest.mark.parametrize("case", ["ok", "broken", "empty", "future", "newer", "unavailable", "other", "failed"])
def test_restart_recovers_without_losing_the_bad_file(tmp_path, case):
    import shutil
    root = tmp_path / "kuwai"
    cfg = tmp_path / "config/kuwai"
    for d in (root / "bin", root / "lib", root / "shell/config", cfg):
        d.mkdir(parents=True)
    for f in ("bin/kuwai-ctl", "bin/kuwai-settings", "lib/hyde.sh", "shell/config/settings-schema.json"):
        shutil.copy2(ROOT / f, root / f)
    for name, body in {
        "kuwai-shell": 'echo start >> "$HOME/calls"; exit ' + ("1" if case == "failed" else "0"),
        "kuwai-notify": "exit 1" if case == "unavailable" else 'echo "$*" >> "$HOME/messages"',
        "hyprctl": 'echo "$*" >> "$HOME/messages"',
        "busctl": 'echo "u 1234"' if case != "unavailable" else "exit 1",
        "systemctl": "echo 6789" if case == "other" else "echo 1234",
    }.items():
        tool = root / "bin" / name
        tool.write_text("#!/bin/sh\n" + body + "\n")
        tool.chmod(0o700)
    env = {"HOME": str(tmp_path), "XDG_CONFIG_HOME": str(cfg.parent), "KUWAI_NO_GREETER_SYNC": "1",
           "PATH": f"{root}/bin:/usr/bin:/bin", "XDG_RUNTIME_DIR": str(tmp_path)}
    path = cfg / "settings.json"
    if case != "empty":
        subprocess.run([root / "bin/kuwai-settings", "set", "clock24", "false"], env=env, check=True, capture_output=True)
    if case in ("broken", "empty"):
        path.write_bytes(b'{"clock24":')
    if case == "future":
        path.write_text('{"_schemaVersion":99,"clock24":true}')
    if case == "newer":
        path.write_text('{"_schemaVersion":1,"custom":1.234567890123456789}')
    before = path.read_bytes()
    result = subprocess.run([root / "bin/kuwai-ctl", "restart"], env=env, capture_output=True, timeout=8)
    assert (result.returncode == 0) == (case != "failed")
    assert (tmp_path / "calls").read_text().splitlines() == ["start"]
    if case in ("broken", "empty"):
        saved, = cfg.glob("settings.damaged-*.json")
        assert saved.read_bytes() == before and saved.stat().st_mode & 0o777 == 0o600
        assert json.loads(path.read_bytes()).get("clock24", True) == (case == "empty")
    else:
        assert path.read_bytes() == before
    if case == "failed":
        assert not (tmp_path / "messages").exists()
        return
    message, = (tmp_path / "messages").read_text().splitlines()
    assert message.startswith("notify ") == (case == "unavailable")
    hint = {"broken": "restored", "empty": "defaults", "future": "unchanged", "newer": "unchanged",
            "unavailable": "unavailable", "other": "another app"}.get(case, "back")
    assert hint in message.lower() and str(tmp_path) not in message


def test_a_setting_saved_under_its_old_name_is_read_and_moves_on_the_next_change(store):
    path, _, run = store
    path.write_text('{"notchMoth":"lively"}\n')
    assert json.loads(run('get', 'notchFox').stdout) == 'lively'
    assert run('set', 'clock24', 'false').returncode == 0
    doc = json.loads(path.read_text())
    assert doc['notchFox'] == 'lively' and 'notchMoth' not in doc
    assert run('reset', 'notchFox').returncode == 0
    assert json.loads(run('get', 'notchFox').stdout) == 'quiet'
