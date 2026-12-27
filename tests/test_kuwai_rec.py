"""Recording commands must not signal stale PIDs or lose paths with spaces."""
import json
import os
from pathlib import Path
import re
import signal
import subprocess

import pytest

ROOT = Path(__file__).resolve().parents[1]


@pytest.fixture
def recorder(tmp_path):
    tools = tmp_path / 'tools'
    tools.mkdir()
    state = tmp_path / 'state/kuwai/recording'
    state.parent.mkdir(parents=True)
    marker = tmp_path / 'started'
    inputs = tmp_path / 'ffmpeg-inputs'
    helper = tools / 'gpu-screen-recorder'
    helper.write_text('''#!/usr/bin/python3
import json, os, signal, sys
from pathlib import Path
if os.environ.get('FAIL_START'): sys.exit(1)
with open(os.environ['REC_TEST_STARTED'], 'a') as f: f.write(str(os.getpid()) + '\\n')
def write_atomic(path, payload):
    tmp = f'{path}.tmp.{os.getpid()}'
    Path(tmp).write_text(json.dumps(payload))
    os.replace(tmp, path)
if os.environ.get('REC_TEST_ARGS'):
    write_atomic(os.environ['REC_TEST_ARGS'], sys.argv[1:])
if '--list-monitors' in sys.argv:
    print('DP-3|2560x1440')
    sys.exit(0)
if '--list-audio-devices' in sys.argv:
    print('default_output')
    sys.exit(0)
if '--list-application-audio' in sys.argv:
    sys.exit(0)
out = Path(sys.argv[sys.argv.index('-o') + 1])
if not out.is_dir():
    out.write_bytes(b'recording')
sigs = []
def note(signum, _):
    sigs.append(signum)
    if os.environ.get('REC_TEST_SIGS'):
        write_atomic(os.environ['REC_TEST_SIGS'], sigs)
def stop(*_):
    if not out.is_dir():
        out.write_bytes(b'finalized')
    sys.exit(0)
signal.signal(signal.SIGINT, stop)
signal.signal(signal.SIGTERM, stop)
signal.signal(signal.SIGUSR1, note)
signal.signal(signal.SIGUSR2, note)
signal.signal(signal.SIGRTMIN + 2, note)
signal.alarm(120)
while True: signal.pause()
''')
    helper.chmod(0o755)
    ffmpeg = tools / 'ffmpeg'
    ffmpeg.write_text('''#!/usr/bin/python3
import json, os, sys
from pathlib import Path
Path(os.environ['REC_TEST_INPUTS']).write_text(json.dumps(sys.argv[sys.argv.index('-i') + 1]))
Path(sys.argv[-1]).write_bytes(b'thumbnail')
''')
    ffmpeg.chmod(0o755)
    hypr = tools / 'hyprctl'
    hypr.write_text('#!/bin/sh\nprintf \'[{"name":"DP-1","focused":true}]\'\n')
    hypr.chmod(0o755)
    notify = tools / 'notify-send'
    notify.write_text('#!/bin/sh\nexit 0\n')
    notify.chmod(0o755)
    env = dict(os.environ, PATH=f'{tools}:/usr/bin:/bin', HOME=str(tmp_path),
               XDG_STATE_HOME=str(state.parent.parent), XDG_VIDEOS_DIR=str(tmp_path / 'videos with spaces'),
               REC_TEST_STARTED=str(marker), REC_TEST_INPUTS=str(inputs))
    def run(*args):
        return subprocess.run([str(ROOT / 'bin/kuwai-rec'), *args], env=env,
                              capture_output=True, text=True, timeout=8)
    yield run, state, marker, inputs, env
    if marker.exists():
        for pid in marker.read_text().splitlines():
            try: os.kill(int(pid), signal.SIGTERM)
            except ProcessLookupError: pass


def test_stale_state_never_signals_an_unrelated_live_process(recorder, tmp_path):
    run, state, _, _, _ = recorder
    process = subprocess.Popen(['/usr/bin/sleep', '30'])
    try:
        state.write_text(f'{process.pid} 123 {tmp_path}/old.mp4 DP-1\n')
        result = run('stop')
        assert result.returncode == 0, result.stderr
        assert process.poll() is None
        assert not state.with_name('recording-saved').exists()
    finally:
        process.terminate()
        process.wait(timeout=3)


@pytest.mark.parametrize('args', [('DP-1', 'unknown', '60'), ('DP-1', 'none', '0'),
                                  ('DP-1', 'none', 'abc'), ('--help', 'none', '60')])
def test_invalid_recording_options_are_rejected_before_launch(recorder, args):
    run, _, marker, _, _ = recorder
    result = run('start', *args)
    assert result.returncode != 0
    assert not marker.exists()


def test_stop_uses_the_complete_path_and_publishes_a_finalized_recording(recorder):
    run, state, _, inputs, _ = recorder
    started = run('start', 'DP-1', 'none', '30')
    assert started.returncode == 0, started.stderr
    stopped = run('stop')
    assert stopped.returncode == 0, stopped.stderr
    path = Path(json.loads(inputs.read_text()))
    assert path.read_bytes() == b'finalized'
    assert 'videos with spaces' in str(path)
    fields = state.with_name('recording-saved').read_text().rstrip('\n').split('\t')
    assert fields[2] == str(path)
    assert not state.exists()


def test_concurrent_starts_launch_only_one_recorder(recorder):
    _, _, marker, _, env = recorder
    commands = [subprocess.Popen([str(ROOT / 'bin/kuwai-rec'), 'start', 'DP-1', 'none', '30'],
                                env=env, stdout=subprocess.PIPE, stderr=subprocess.PIPE) for _ in range(2)]
    for command in commands:
        stdout, stderr = command.communicate(timeout=5)
        assert command.returncode == 0, stderr
    assert len(marker.read_text().splitlines()) == 1


def test_dead_recorder_state_is_cleared_without_claiming_it_was_saved(recorder):
    run, state, marker, _, _ = recorder
    assert run('start', 'DP-1', 'none', '30').returncode == 0
    os.kill(int(marker.read_text().strip()), signal.SIGKILL)
    result = run('status')
    assert result.stdout.strip() == 'idle'
    assert not state.exists()
    assert not state.with_name('recording-saved').exists()


def test_failed_state_publication_stops_our_new_recorder(recorder):
    run, state, marker, _, env = recorder
    tool = Path(env['PATH'].split(':')[0]) / 'mv'
    tool.write_text('#!/bin/sh\nexit 1\n')
    tool.chmod(0o755)
    result = run('start', 'DP-1', 'none', '30')
    assert result.returncode != 0
    assert not state.exists()
    pid = int(marker.read_text().strip())
    stat = Path(f'/proc/{pid}/stat')
    import time
    for _ in range(30):
        if not stat.exists() or stat.read_text().split(') ', 1)[1].startswith('Z'): break
        time.sleep(0.05)
    else:
        pytest.fail('state publication failed but the recorder kept running')


def test_presets_120fps_pause_status_json_and_capabilities(recorder, tmp_path):
    run, _, _, _, env = recorder
    args_file = tmp_path / 'gsr-args.json'
    sigs_file = tmp_path / 'gsr-sigs.json'
    env['REC_TEST_ARGS'] = str(args_file)
    env['REC_TEST_SIGS'] = str(sigs_file)

    caps = run('capabilities')
    assert caps.returncode == 0, caps.stderr
    cap_data = json.loads(caps.stdout)
    assert cap_data['backend'] == 'gpu-screen-recorder'
    assert cap_data['fps'] == [30, 60, 120]
    assert set(cap_data['presets']) == {'share', 'sharp', 'showcase', 'hdr'}

    started = run('start', 'DP-1', 'system', '120', 'showcase')
    assert started.returncode == 0, started.stderr
    argv = json.loads(args_file.read_text())
    assert '-k' in argv and argv[argv.index('-k') + 1] == 'av1'
    assert '-pixfmt' in argv and argv[argv.index('-pixfmt') + 1] == 'yuv444'
    assert '-cr' in argv and argv[argv.index('-cr') + 1] == 'full'
    assert '-ac' in argv and argv[argv.index('-ac') + 1] == 'flac'
    assert '-fm' in argv and argv[argv.index('-fm') + 1] == 'cfr'
    assert argv[argv.index('-o') + 1].endswith('.mkv')

    st = json.loads(run('status', '--json').stdout)
    assert st['state'] == 'recording' and st['preset'] == 'showcase' and st['fps'] == 120 and st['paused'] is False

    assert run('pause').returncode == 0
    st2 = json.loads(run('status', '--json').stdout)
    assert st2['paused'] is True
    assert signal.SIGUSR2 in json.loads(sigs_file.read_text())
    assert run('stop').returncode == 0


def test_pause_requests_are_idempotent_and_bound_to_the_take(recorder, tmp_path):
    run, state, _, _, env = recorder
    signals = tmp_path / "signals"
    env["REC_TEST_SIGS"] = str(signals)
    assert run("start", "DP-1", "none", "30").returncode == 0
    take = json.loads(run("status", "--json").stdout)
    pid = str(take["pid"])
    assert run("pause", "on", "1").returncode != 0
    assert not signals.exists()
    assert take["canPause"]
    for _ in range(2):
        assert run("pause", "on", pid).returncode == 0
    paused = json.loads(run("status", "--json").stdout)
    assert paused["paused"] and paused["pausedSince"] >= take["since"]
    assert json.loads(signals.read_text()) == [signal.SIGUSR2]
    for _ in range(2):
        assert run("pause", "off", pid).returncode == 0
    resumed = json.loads(run("status", "--json").stdout)
    assert not resumed["paused"] and resumed["pausedTotalMs"] > 0
    assert json.loads(signals.read_text()) == [signal.SIGUSR2] * 2
    assert run("stop").returncode == 0
    assert not state.exists()


def test_replay_buffer_start_save_and_stop(recorder, tmp_path):
    run, _, _, _, env = recorder
    args_file = tmp_path / 'replay-args.json'
    sigs_file = tmp_path / 'replay-sigs.json'
    env['REC_TEST_ARGS'] = str(args_file)
    env['REC_TEST_SIGS'] = str(sigs_file)

    started = run('replay', 'start', 'DP-1', 'system', '60', '90', 'sharp')
    assert started.returncode == 0, started.stderr
    argv = json.loads(args_file.read_text())
    assert '-r' in argv and argv[argv.index('-r') + 1] == '90'
    assert '-replay-storage' in argv and argv[argv.index('-replay-storage') + 1] == 'ram'
    assert json.loads(run('replay', 'status', '--json').stdout)['state'] == 'replay'

    assert run('replay', 'save', '30s').returncode == 0
    import time
    for _ in range(20):
        if sigs_file.exists():
            break
        time.sleep(0.05)
    assert (signal.SIGRTMIN + 2) in json.loads(sigs_file.read_text())
    assert run('replay', 'stop').returncode == 0
    assert json.loads(run('replay', 'status', '--json').stdout)['state'] == 'idle'


SCREENS = [
    {"name": "LEFT", "x": 0, "y": 360, "width": 2560, "height": 1440, "scale": 1.3333334, "transform": 0, "focused": False},
    {"name": "RIGHT", "x": 1920, "y": 0, "width": 2560, "height": 1440, "scale": 1, "transform": 0, "focused": True},
]


def recorder_frame(screens, geometry):
    """What gpu-screen-recorder 6.2 makes of a region: its screen, the pixels read from it, the
    even size of the video, and the part of the video those pixels fill."""
    w, h, x, y = (int(v) for v in re.fullmatch(r"(\d+)x(\d+)\+(-?\d+)\+(-?\d+)", geometry).groups())
    for s in screens:
        pw, ph = (s["width"], s["height"]) if s["transform"] % 2 == 0 else (s["height"], s["width"])
        lw, lh = round(pw / s["scale"]), round(ph / s["scale"])
        if s["x"] <= x + w // 2 <= s["x"] + lw and s["y"] <= y + h // 2 <= s["y"] + lh:
            break
    else:
        raise AssertionError("no screen")
    k = pw / lw
    left, top, wide, high = int((x - s["x"]) * k), int((y - s["y"]) * k), int(w * k), int(h * k)
    video = (wide + wide % 2, high + high % 2)
    fw, fh = video[0], int(video[0] * (high / wide))
    if fh > video[1]:
        fw, fh = int(video[1] * (fw / fh)), video[1]
    return s["name"], (left, top, left + wide, top + high), (pw, ph), video, (fw, fh)


def fit(env, tmp_path, screens, geometry):
    (tmp_path / 'screens.json').write_text(json.dumps(screens))
    hypr = tmp_path / 'tools/hyprctl'
    hypr.write_text(f'#!/bin/sh\nexec /usr/bin/cat {tmp_path}/screens.json\n')
    slurp = tmp_path / 'tools/slurp'
    slurp.write_text(f"#!/bin/sh\necho '{geometry}'\n")
    slurp.chmod(0o755)
    env['REC_TEST_ARGS'] = str(tmp_path / 'args.json')


def turned(scale, transform=0):
    return [dict(SCREENS[0], x=0, y=0, scale=scale, transform=transform)]


@pytest.mark.parametrize('screens,geometry', [
    (SCREENS, '801x601+101+471'),
    (SCREENS, '800x400+1500+500'),
    (SCREENS, '700x500+-40+1000'),
    (SCREENS, '901x333+3000+7'),
    (turned(1.25), '333x777+11+13'),
    (turned(1.5), '333x777+11+13'),
    (turned(1.6), '333x777+11+13'),
    (turned(2), '333x777+11+13'),
    (turned(4 / 3, 1), '333x777+11+13'),
])
def test_a_recorded_region_is_even_full_and_on_one_screen(recorder, tmp_path, screens, geometry):
    run, _, _, _, env = recorder
    fit(env, tmp_path, screens, geometry)
    result = run('start', 'region', 'none')
    assert result.returncode == 0, result.stderr
    sent = json.loads((tmp_path / 'args.json').read_text())
    given = sent[sent.index('-region') + 1]
    _, (left, top, right, bottom), (pw, ph), video, filled = recorder_frame(screens, given)
    assert 0 <= left and 0 <= top and right <= pw and bottom <= ph, 'nothing black from beside the screen'
    assert video == (right - left, bottom - top), 'the size is even as it is'
    assert filled == video, 'no black line at an edge, no scaling'
    run('stop')


def test_the_plain_region_would_have_had_black_edges():
    _, _, _, video, filled = recorder_frame(SCREENS, '801x601+101+471')
    assert video != filled or video != (1068, 801)
    _, (_, _, right, _), (pw, _), _, _ = recorder_frame(SCREENS, '800x400+1400+500')
    assert right > pw


def test_every_size_has_a_fit_within_a_few_pixels(tmp_path):
    source = (ROOT / 'bin/kuwai-rec').read_text()
    body = source[source.index('fit_region() {'):source.index('resolve_window() {')]
    (tmp_path / 'screens.json').write_text(json.dumps(SCREENS))
    (tmp_path / 'hyprctl').write_text(f'#!/bin/sh\nexec /usr/bin/cat {tmp_path}/screens.json\n')
    (tmp_path / 'hyprctl').chmod(0o755)
    asked = [f'{w}x{h}+{x}+{y}' for w, h, x, y in
             [(200 + 37 * i, 150 + 23 * i, 5 + 7 * i, 370 + 3 * i) for i in range(20)]
             + [(201 + 41 * i, 160 + 29 * i, 1925 + 11 * i, 3 + 5 * i) for i in range(20)]]
    out = subprocess.run(['/usr/bin/bash', '-c', body + '\nfor g in "$@"; do fit_region "$g" || exit 1; done', 'sh', *asked],
                         env={'PATH': f'{tmp_path}:/usr/bin'}, capture_output=True, text=True, timeout=30)
    assert out.returncode == 0, out.stderr
    for before, after in zip(asked, out.stdout.split(), strict=True):
        w0, h0 = (int(v) for v in before.split('+')[0].split('x'))
        w1, h1 = (int(v) for v in after.split('+')[0].split('x'))
        assert 0 <= w0 - w1 <= 4 and 0 <= h0 - h1 <= 4, (before, after)
        _, box, _, video, filled = recorder_frame(SCREENS, after)
        assert filled == video == (box[2] - box[0], box[3] - box[1])


@pytest.mark.parametrize('geometry,expected', [
    ('800x400+1500+500', 'LEFT'),
    ('800x400+1850+500', 'RIGHT'),
    ('800x400+0+-500', None),
    ('1x1+100+500', None),
])
def test_the_visible_majority_wins_or_the_recorder_never_starts(recorder, tmp_path, geometry, expected):
    run, _, marker, _, env = recorder
    fit(env, tmp_path, SCREENS, geometry)
    result = run('start', 'region', 'none')
    if expected is None:
        assert result.returncode != 0
        assert not marker.exists()
        return
    assert result.returncode == 0, result.stderr
    sent = json.loads((tmp_path / 'args.json').read_text())
    assert recorder_frame(SCREENS, sent[sent.index('-region') + 1])[0] == expected
    assert run('stop').returncode == 0
