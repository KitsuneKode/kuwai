import importlib.util
import io
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys

import pytest

ROOT = Path(__file__).resolve().parents[1]
spec = importlib.util.spec_from_file_location("koipond", ROOT / "lib/koipond/render.py")
pond = importlib.util.module_from_spec(spec)
spec.loader.exec_module(pond)

CODEC = ["-c:v", "libx265", "-preset", "ultrafast", "-crf", "12", "-pix_fmt", "yuv420p10le",
         "-x265-params", "log-level=error"]

FAKE_BROWSER = r'''
import io, json, os, re, sys, time, urllib.request
from PIL import Image
url = sys.argv[-1]
config = json.loads(re.search(r"window.capture=(\{.*?\})</script>", urllib.request.urlopen(url).read().decode()).group(1))
with open(os.environ["FAKE_POND_LOG"], "a") as log:
    log.write(f"{config['start']}\n")
launches = len(open(os.environ["FAKE_POND_LOG"]).read().split())
hang, times = (int(x) for x in os.environ.get("FAKE_POND_HANG", "-1:0").split(":"))
def post(path, body):
    urllib.request.urlopen(urllib.request.Request(url + path, data=body, method="POST")).read()
png = io.BytesIO(); Image.new("RGB", (config["width"], config["height"]), "red").save(png, format="PNG")
raw = bytes((0, 0, 255, 255)) * (config["width"] * config["height"])
for i in range(config["frames"]):
    if i < config["start"]:
        continue
    if i == hang and launches <= times:
        time.sleep(3600)
    post(f"frame/{i}", png.getvalue() if i < config["fade"] else raw)
'''


def frames_in(path):
    probe = subprocess.check_output(["ffprobe", "-v", "error", "-count_frames", "-show_streams", "-of", "json", path])
    video, = json.loads(probe)["streams"]
    return video


def mean_rgb(path, at=None):
    seek = ["-ss", str(at)] if at is not None else []
    out = subprocess.check_output(["ffmpeg", "-v", "error", *seek, "-i", path, "-frames:v", "1", "-vf", "scale=1:1",
                                   "-pix_fmt", "rgb24", "-f", "rawvideo", "-"])
    return tuple(out[:3])


@pytest.fixture
def small(tmp_path, monkeypatch):
    monkeypatch.setattr(pond, "CHUNK_SECONDS", 1)
    monkeypatch.setattr(pond, "STALL_SECONDS", 1.5)
    browser = tmp_path / "browser"
    browser.write_text(f"#!{sys.executable}\n{FAKE_BROWSER}")
    browser.chmod(0o755)
    monkeypatch.setenv("FAKE_POND_LOG", str(tmp_path / "launches"))
    work = tmp_path / "work"
    work.mkdir()
    config = dict(width=64, height=48, look="natural", seed=7, fps=30, frames=180, fade=45)
    return config, browser, work


def starts(tmp_path):
    return [int(x) for x in (tmp_path / "launches").read_text().split()]


def test_interrupted_render_reaps_encoder_and_removes_partial_output(small, monkeypatch):
    config, browser, work = small
    encoder = subprocess.Popen([sys.executable, "-c", "import time; time.sleep(60)"],
                               stdin=subprocess.PIPE, start_new_session=True)
    partial = work / "chunk-000.day.part"
    partial.touch()

    def interrupt(_config, _script, _browser, _work, _start, sink, _kill, _report):
        sink.__self__.movie = encoder
        raise SystemExit(143)

    monkeypatch.setattr(pond, "capture", interrupt)
    try:
        with pytest.raises(SystemExit):
            pond.render(config, b"", str(browser), work, CODEC)
        assert encoder.poll() is not None
        assert not partial.exists()
    finally:
        if encoder.poll() is None:
            encoder.kill()
            encoder.wait()
        encoder.stdin.close()


def test_invalid_seed_is_rejected_before_fetch(tmp_path):
    result = subprocess.run([ROOT / "bin/kuwai-wall", "koipond", "--seed", "-1"],
                            env={**os.environ, "HOME": str(tmp_path)}, capture_output=True, timeout=5)
    assert result.returncode == 2 and b"--seed must be" in result.stderr


def test_low_memory_is_refused_in_plain_words(tmp_path, monkeypatch):
    meminfo = tmp_path / "meminfo"
    meminfo.write_text("MemTotal: 24000000 kB\nMemAvailable: 1048576 kB\nSwapFree: 524288 kB\n")
    assert pond.free_memory(meminfo) == 1.5 * pond.GIB
    monkeypatch.setattr(pond, "free_memory", lambda: 3 * pond.GIB)
    monkeypatch.setattr(sys, "argv", ["koipond"])
    with pytest.raises(pond.Refusal, match=r"Not enough free memory to render the pond: 3.0 GB free, 4.5 GB needed"):
        pond.main()


def test_chunks_cover_the_loop_once_and_end_on_the_seam():
    chunks = pond.plan(4500, 90, 600)
    assert chunks[0][0] == 90 and chunks[-1] == (4410, 4500, True)
    assert all(b == c for (_, b, _), (c, _, _) in zip(chunks, chunks[1:]))
    assert all(b - a <= 600 for a, b, _ in chunks)


def test_laptop_profile_joins_a_33_fps_h264_day_and_night_loop(small):
    config, browser, work = small
    config.update(profile="laptop-165", fps=33, frames=132, fade=49)
    codec = pond.encoder("laptop-165")
    parts = pond.render(config, b"", str(browser), work, codec)
    for index, name in enumerate(("day", "night")):
        path = work / f"{name}.mp4"
        pond.join([part[index] for part in parts], path, profile="laptop-165")
        video = frames_in(path)
        assert (video["codec_name"], video["codec_tag_string"], video["pix_fmt"]) == ("h264", "avc1", "yuv420p")
        assert video["r_frame_rate"] == "33/1"
        assert video["nb_read_frames"] == "83"


def test_a_stalled_chunk_is_retried_alone_and_the_loop_joins_whole(small, tmp_path, monkeypatch):
    config, browser, work = small
    monkeypatch.setenv("FAKE_POND_HANG", "80:1")
    parts = pond.render(config, b"", str(browser), work, CODEC)
    assert starts(tmp_path) == [0, 75]
    assert "chunk 1: Stalled in waiting for the browser (frame 80)" in (work / "attempts.log").read_text()
    day, night = tmp_path / "day.mp4", tmp_path / "night.mp4"
    pond.join([p[0] for p in parts], day)
    pond.join([p[1] for p in parts], night)
    for path in day, night:
        video = frames_in(path)
        assert (video["nb_read_frames"], video["r_frame_rate"], video["codec_tag_string"]) == ("135", "30/1", "hvc1")
        assert (video["color_primaries"], video["color_transfer"], video["color_space"]) == ("bt709",) * 3
    assert mean_rgb(day)[2] > 225 and mean_rgb(day, 4.45)[0] > 225


def test_a_render_that_gives_up_resumes_from_its_last_good_chunk(small, tmp_path, monkeypatch):
    config, browser, work = small
    monkeypatch.setenv("FAKE_POND_HANG", "110:3")
    with pytest.raises(RuntimeError, match="Gave up after 2 retries"):
        pond.render(config, b"", str(browser), work, CODEC)
    assert starts(tmp_path) == [0, 105, 105]
    assert sorted(p.name for p in work.glob("chunk-*.mkv")) == [
        "chunk-000.day.mkv", "chunk-000.night.mkv", "chunk-001.day.mkv", "chunk-001.night.mkv"]
    assert not list(work.glob("*.part"))
    pond.render(config, b"", str(browser), work, CODEC)
    assert starts(tmp_path) == [0, 105, 105, 105]


def test_the_night_film_is_low_key_but_keeps_the_koi(tmp_path):
    config = dict(width=64, height=48, fps=30, fade=45)
    day, night = tmp_path / "day.mkv", tmp_path / "night.mkv"
    half = bytes((240, 240, 240, 255)) * 32 + bytes((40, 130, 130, 255)) * 32
    subprocess.run(pond.chunk_command(config, CODEC, False, None, day, night), input=half * 48 * 10,
                   check=True, capture_output=True)
    crop = ["-vf", "crop=8:8:{}:20,scale=1:1"]

    def sample(path, x):
        return tuple(subprocess.check_output(["ffmpeg", "-v", "error", "-i", path, "-frames:v", "1",
                                              crop[0], crop[1].format(x), "-pix_fmt", "rgb24", "-f", "rawvideo", "-"]))

    koi_day, koi_night = sample(day, 12), sample(night, 12)
    water_day, water_night = sample(day, 44), sample(night, 44)
    assert sum(water_night) < 0.6 * sum(water_day)
    assert min(koi_night) > 80 and sum(koi_night) > 3 * sum(water_night)


def test_the_seam_crossfades_into_the_opening(tmp_path):
    from PIL import Image

    opening = io.BytesIO()
    Image.new("RGB", (96, 64), "red").save(opening, format="PNG")
    head, day, night = tmp_path / "head.pngs", tmp_path / "day.mkv", tmp_path / "night.mkv"
    head.write_bytes(opening.getvalue() * 45)
    config = dict(width=96, height=64, fps=30, fade=45)
    subprocess.run(pond.chunk_command(config, CODEC, True, head, day, night),
                   input=bytes((0, 0, 255, 255)) * (96 * 64 * 45), check=True, capture_output=True)
    assert frames_in(day)["nb_read_frames"] == "45"
    colors = subprocess.check_output(["ffmpeg", "-v", "error", "-i", day, "-vf", "scale=1:1",
                                      "-pix_fmt", "rgb24", "-f", "rawvideo", "-"])
    assert colors[0] < 20 and colors[2] > 225
    assert 75 < colors[3 * 22] < 190 and 75 < colors[3 * 22 + 2] < 190
    assert colors[-3] > 225 and colors[-1] < 20


def test_render_publishes_the_day_loop_and_the_night_film_without_applying(tmp_path, monkeypatch):
    library, cache, savers = [tmp_path / n for n in ("library", "cache", "savers")]
    for key, directory in [("LIBRARY", library), ("CACHE", cache), ("SAVERS", savers)]:
        monkeypatch.setattr(pond, key, directory)
        directory.mkdir()
    (library / "08-other.mp4").touch()
    (savers / "9-koipond-natural-7.mp4").symlink_to(tmp_path / "deleted")
    day, night, thumb, poster = [tmp_path / n for n in ("day", "night", "thumb", "poster")]
    for file in day, night, thumb, poster:
        file.write_bytes(file.name.encode())
    target, film = pond.publish(day, night, thumb, poster, "koipond-natural-7")
    assert target == library / "10-koipond-natural-7.mp4" and target.read_bytes() == b"day"
    assert film == savers / "10-koipond-natural-7.mp4" and film.read_bytes() == b"night" and not film.is_symlink()
    assert (savers / "10-koipond-natural-7.jpg").read_bytes() == b"poster"
    assert (cache / "kuwai/live-thumbs/10-koipond-natural-7.jpg").read_bytes() == b"thumb"
    assert (savers / "9-koipond-natural-7.mp4").is_symlink()


@pytest.mark.parametrize("state", ["rendering", "ready", "failed"])
def test_picker_has_a_rehearsal_for_each_render_outcome(state):
    scenes = json.loads((ROOT / "tests/ui/scenes.json").read_text())["scenes"]
    scene = next(s for s in scenes if s["id"] == "theme/koipond-" + state)
    assert scene["props"]["mode"] == "live"
    if state == "ready":
        assert scene["props"]["live"][0]["path"].endswith(".mp4")
    else:
        assert ["KoiRender", "state", state] in scene["set"]


def test_interactive_pond_v2_interaction_and_render_invariants():
    source = (ROOT / "lib/koipond/interactive.jsx").read_text()
    assert "preserveDrawingBuffer: false" in source
    assert "UNDER_MS = 50" in source
    assert "const POND_FPS = 30;" in source
    assert "SPLASH_COOLDOWN_MS = 140" in source
    assert "WAKE_INTERVAL_MS = 30" in source
    assert "FLOW_MAX = 0.85" in source
    assert "pond.setPointer(" not in source
    assert source.count("getBoundingClientRect()") == 1
    assert "e.button === 2" in source and "pond.feed(p.x, p.y)" in source
    assert "e.button === 0" in source and "pond.splash(p.x, p.y)" in source
    assert 'addEventListener("contextmenu"' in source
    assert 'addEventListener("webglcontextlost"' in source
    assert 'addEventListener("webglcontextrestored"' in source
    mount = source[source.index("function mountPond()"):]
    assert -1 < mount.index("\n  createPond(") < mount.index("const controller = createPondController({")


def test_interactive_pond_v2_behavioral_drag_forwarded_and_165hz_pacing():
    bun = shutil.which("bun")
    if not bun:
        pytest.skip("bun not available")
    script = r"""
const src = await Bun.file(process.argv[1]).text();
const start = src.indexOf("function createPondController(");
const end = src.indexOf("\nfunction mountPond()");
if (start < 0 || end <= start) throw new Error("createPondController not found");
const consts = src.slice(src.indexOf("const SPLASH_COOLDOWN_MS"), src.indexOf("const VERT"));
const clampDef = "const clamp = (v, lo, hi) => (v < lo ? lo : v > hi ? hi : v);";
const factory = new Function(consts + "\n" + clampDef + "\n" + src.slice(start, end) + "\nreturn createPondController;")();

let now = 0, nextId = 1, rafCb = null, steps = 0, simT = 0, draws = 0;
const events = [];
const pond = {
  w: 1600, h: 900, pointer: { x: 0, y: 0, inside: false, speed: 0, still: 0 },
  current: { x: 0, y: 0 }, sparks: [],
  splash(x, y) { events.push(["splash", x, y]); },
  feed(x, y) { events.push(["feed", x, y]); },
  ripple(x, y, kind, p) { events.push(["ripple", kind, x, y, p]); },
  step(dt) { steps++; simT += dt; },
  setFishSize() {}, setFishCount() {}, setPadCount() {}, setPetalCount() {},
};
let fishSizeRatio = 0.04;
const ctrl = factory({
  pond,
  getRect: () => ({ left: 0, top: 0, width: 1600, height: 900 }),
  getFishSizeRatio: () => fishSizeRatio,
  setFishSizeRatio: (v) => { fishSizeRatio = v; },
  isContextLost: () => false,
  onLookChange: () => {},
  drawGpuPass: () => { draws++; },
  requestFrame: (cb) => { rafCb = cb; return nextId++; },
  cancelFrame: () => { rafCb = null; },
  nowMs: () => now,
  initialPaused: false,
  initialFps: 30,
  reduced: false,
});

// 1. 165 Hz pacing through production loop() -> ~10.0 sim seconds over 10 wall seconds, every 5th vsync drawn
ctrl.startLoop();
const tick165 = 1000 / 165;
for (let t = tick165; t <= 10000; t += tick165) {
  now = t;
  const cb = rafCb;
  rafCb = null;
  if (cb) cb(t);
}
const simSec = simT;
if (simSec < 9.85 || simSec > 10.15) throw new Error("165Hz sim drift: " + simSec);
if (draws < 320 || draws > 340) throw new Error("165Hz draw count off: " + draws);

// 2. Pause -> 5s gap -> resume should step exactly once on first resumed frame
const stepsBeforePause = steps;
ctrl.koi.set({ paused: true });
if (rafCb !== null) throw new Error("pause did not cancel RAF");
ctrl.koi.set({ paused: false });
now = 15000;
const cbResume = rafCb;
rafCb = null;
cbResume(15000);
if (steps - stepsBeforePause !== 1) throw new Error("resume burst steps: " + (steps - stepsBeforePause));

// 3. Queued hover before pointerdown must not cancel fresh left drag
events.length = 0;
now = 16000;
ctrl.onPointerMove({ clientX: 200, clientY: 200, buttons: 0 });
ctrl.onPointerDown({ clientX: 200, clientY: 200, button: 0, preventDefault() {} });
ctrl.renderFrame(16016, 1 / 60);
ctrl.onPointerMove({ clientX: 260, clientY: 200, buttons: 1 });
ctrl.renderFrame(16060, 1 / 60);
if (!events.some((e) => e[0] === "splash")) throw new Error("missing splash on pointerdown");
if (!events.some((e) => e[0] === "ripple" && e[1] === "wake")) throw new Error("queued hover cancelled left drag");

// 4. Legacy forwarded koi.down -> koi.move (omitted buttons) must emit wake, and passive hover must emit 0 wakes
ctrl.koi.up();
events.length = 0;
now = 17000;
ctrl.koi.move(300, 300);
ctrl.renderFrame(17020, 1 / 60);
ctrl.koi.move(380, 300);
ctrl.renderFrame(17070, 1 / 60);
if (events.length !== 0) throw new Error("passive hover emitted events: " + JSON.stringify(events));
now = 17300;
ctrl.koi.down(400, 300);
ctrl.koi.move(480, 300);
ctrl.renderFrame(17360, 1 / 60);
if (!events.some((e) => e[0] === "ripple" && e[1] === "wake")) throw new Error("forwarded koi.down->koi.move lost drag");

console.log(JSON.stringify({ simSec: +simSec.toFixed(2), draws }));
"""
    result = subprocess.run([bun, "-e", script, str(ROOT / "lib/koipond/interactive.jsx")], capture_output=True, text=True, check=True)
    data = json.loads(result.stdout.strip())
    assert 9.85 <= data["simSec"] <= 10.15
    assert 320 <= data["draws"] <= 340


def test_interactive_prepare_builds_csp_page_from_cached_template(tmp_path, monkeypatch):
    sys.path.insert(0, str(ROOT / "lib/koipond"))
    try:
        interactive_spec = importlib.util.spec_from_file_location("koipond_interactive", ROOT / "lib/koipond/interactive.py")
        interactive = importlib.util.module_from_spec(interactive_spec)
        interactive_spec.loader.exec_module(interactive)
    finally:
        sys.path.pop(0)
    monkeypatch.setattr(interactive, "CACHE", tmp_path)
    template = tmp_path / "kw" / "koipond" / "source" / interactive.REVISION / "wallpaper/web/index.html"
    template.parent.mkdir(parents=True)
    template.write_text('<!doctype html><html><head></head><body><div id="root"></div><script type="module" src="./main.tsx"></script></body></html>')
    monkeypatch.setattr(interactive, "bundle", lambda _cache, _entry, _aliases=(): b"window.koi={set(){}};")
    out = interactive.prepare()
    html = out.read_text()
    assert out == interactive.page_path()
    assert "Content-Security-Policy" in html
    assert "window.koi={set(){}};" in html


def test_pond_surface_takes_only_known_frame_rates_over_stdin(monkeypatch):
    import ctypes
    import types

    class Stub:
        def __init__(self, *args, **kwargs):
            pass

        def __getattr__(self, name):
            return Stub()

        def __call__(self, *args, **kwargs):
            return Stub()

    repository = types.SimpleNamespace(Gdk=Stub(), Gio=Stub(), GLib=Stub(), Gtk=Stub(), Gtk4LayerShell=Stub(), WebKit=Stub())
    repository.Gtk.Application = object
    repository.GLib.IOCondition = types.SimpleNamespace(IN=1, HUP=2, ERR=4)
    gi = types.SimpleNamespace(require_version=lambda *a: None, repository=repository)
    monkeypatch.setattr(ctypes, "CDLL", lambda *a, **k: None)
    monkeypatch.setitem(sys.modules, "gi", gi)
    monkeypatch.setitem(sys.modules, "gi.repository", repository)
    spec_ = importlib.util.spec_from_file_location("pond_surface_under_test", ROOT / "lib/koipond/pond_surface.py")
    surface = importlib.util.module_from_spec(spec_)
    spec_.loader.exec_module(surface)

    sent = []
    app = surface.PondApp.__new__(surface.PondApp)
    app.ready, app.paused, app.fps, app.stdin_buf = False, False, surface.FRAME_RATES[0], b""
    app.view = types.SimpleNamespace(evaluate_javascript=lambda script, *a: sent.append(script))
    assert app.fps == 30
    read_fd, write_fd = os.pipe()
    try:
        os.write(write_fd, b"fps 60\nfps 45\nfps x; alert(1)\n")
        assert app.on_stdin(read_fd, 1)
        assert app.fps == 60 and sent == []
        app.ready = True
        app.apply_fps()
        os.write(write_fd, b"fps 30\n")
        assert app.on_stdin(read_fd, 1)
    finally:
        os.close(read_fd)
        os.close(write_fd)
    assert sent == ["window.koi && window.koi.set({fps:60})", "window.koi && window.koi.set({fps:30})"]
