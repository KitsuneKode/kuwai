import argparse
import contextlib
import fcntl
import hashlib
import json
import os
from pathlib import Path
import secrets
import shutil
import signal
import subprocess
import sys
import tempfile
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

REVISION = "c651e3f4b17ed8900469607b3fade7da2722fc3f"
UPSTREAM = "https://github.com/Himanshu-Sangshetti/koipond.git"
LOOKS = {"natural": 7, "garden": 17, "lagoon": 31, "ink": 43}
PROFILES = {
    "quality": ("2560x1440", 60),
    "balanced": ("1920x1080", 30),
    "laptop-165": ("1920x1080", 33),
}
SOURCE = Path(__file__).with_name("capture.jsx")
CACHE = Path(os.environ.get("XDG_CACHE_HOME", Path.home() / ".cache"))
LIBRARY = Path.home() / "Pictures/live-wallpapers"
SAVERS = Path.home() / ".local/share/kuwai-data/screensavers"
CHUNK_SECONDS = 10
STALL_SECONDS = 60
RETRIES = 2
KEEP_DAYS = 7
GIB = 1 << 30
CONVERT = "scale=out_color_matrix=bt709:out_range=tv,format=yuv444p10le"
NIGHT = ("vignette=angle=PI/6:eval=init,format=rgb48le,"
         "colorchannelmixer=rr=0.8268:rg=0.1573:rb=0.0159:gr=0.0468:gg=0.9373:gb=0.0159:br=0.0468:bg=0.1573:bb=0.7959,"
         "curves=master='0/0 0.2/0.05 0.45/0.16 0.7/0.33 1/0.55':red='0/0 0.5/0.45 1/0.9':blue='0/0.015 0.5/0.54 1/1'")
TAGS = ["-colorspace", "bt709", "-color_primaries", "bt709", "-color_trc", "bt709"]
METADATA = "colour_primaries=1:transfer_characteristics=1:matrix_coefficients=1:video_full_range_flag=0"
CHROME_FLAGS = ["--headless", "--ozone-platform=headless", "--enable-gpu", "--ignore-gpu-blocklist",
                "--disable-software-rasterizer", "--no-first-run", "--disable-background-networking",
                "--disable-extensions", "--disable-sync", "--disable-background-timer-throttling",
                "--disable-renderer-backgrounding", "--disable-backgrounding-occluded-windows",
                "--disable-hang-monitor", "--disable-component-update", "--renderer-process-limit=1",
                "--js-flags=--max-old-space-size=512", "--force-color-profile=srgb"]


class Refusal(RuntimeError):
    pass


class Stall(RuntimeError):
    def __init__(self, message, frame):
        super().__init__(f"{message} (frame {frame})")
        self.frame = frame


def run(*args, **kwargs):
    subprocess.run(args, check=True, stdin=subprocess.DEVNULL, stdout=sys.stderr, **kwargs)


def emit(**fields):
    print(json.dumps(fields), flush=True)


def build_tools(cache):
    source = cache / "source" / REVISION
    source.mkdir(parents=True, exist_ok=True)
    revision = subprocess.run(["git", "-C", source, "rev-parse", "HEAD"], capture_output=True, text=True)
    if revision.stdout.strip() != REVISION:
        run("git", "init", "-q", source)
        run("git", "-C", source, "fetch", "--depth=1", UPSTREAM, REVISION)
        run("git", "-C", source, "checkout", "--detach", REVISION)
    demo = source / "demo"
    esbuild = demo / "node_modules/.bin/esbuild"
    installed = demo / ".kuwai-dependencies"
    if not (installed.is_file() and esbuild.is_file()):
        run("npm", "ci", "--ignore-scripts", "--no-fund", "--no-audit", cwd=demo)
        installed.touch()
    return esbuild, source, {**os.environ, "NODE_PATH": str(demo / "node_modules")}


def bundle(cache, entry=SOURCE, aliases=()):
    esbuild, source, env = build_tools(cache)
    result = subprocess.run([esbuild, "--bundle", "--loader=tsx", "--jsx=automatic",
                             "--define:process.env.NODE_ENV=\"production\"", "--minify", *aliases],
                            cwd=source, input=entry.read_bytes(), stdout=subprocess.PIPE, check=True, env=env)
    return result.stdout


def encoder(profile):
    if profile != "quality":
        return ["-c:v", "libx264", "-preset", "veryfast", "-crf", "19", "-threads", "3", "-pix_fmt", "yuv420p"]
    gpu = ["-c:v", "hevc_nvenc", "-preset", "p6", "-rc", "vbr", "-cq", "19", "-b:v", "0",
           "-profile:v", "main10", "-pix_fmt", "p010le"]
    probe = subprocess.run(["ffmpeg", "-nostdin", "-loglevel", "error", "-f", "lavfi", "-i",
                            "color=size=256x256", "-frames:v", "1", *gpu, "-f", "null", "-"],
                           stderr=subprocess.DEVNULL)
    return gpu if probe.returncode == 0 else ["-c:v", "libx265", "-preset", "slow", "-crf", "18",
                                               "-profile:v", "main10", "-pix_fmt", "yuv420p10le"]


def needed_memory(width, height):
    return 3 * GIB + GIB * 3 // 2 * width * height // (2560 * 1440)


def free_memory(meminfo="/proc/meminfo"):
    fields = {}
    with open(meminfo) as fp:
        for line in fp:
            key, _, value = line.partition(":")
            fields[key] = int(value.split()[0]) * 1024
    return fields.get("MemAvailable", 0) + fields.get("SwapFree", 0)


def plan(frames, fade, size):
    edges = list(range(fade, frames - fade, size)) + [frames - fade]
    body = [(a, b, False) for a, b in zip(edges, edges[1:])]
    return body + [(frames - fade, frames, True)]


def chunk_command(config, codec, seam, head, day, night):
    fps, fade = config["fps"], config["fade"]
    size = f"{config['width']}x{config['height']}"
    quality = config.get("profile", "quality") == "quality"
    pixel_format = "yuv420p10le" if quality else "yuv420p"
    color_metadata = f"{'hevc' if quality else 'h264'}_metadata={METADATA}"
    if seam:
        mix = f"xfade=duration={fade / fps}:offset=0"
        graph = (f"[0:v]vflip,split[a][b];[1:v]split[c][d];"
                 f"[a]{CONVERT}[ad];[c]{CONVERT}[cd];[ad][cd]{mix},format={pixel_format}[day];"
                 f"[b]{NIGHT},{CONVERT}[bn];[d]{NIGHT},{CONVERT}[dn];[bn][dn]{mix},format={pixel_format}[night]")
        extra = ["-f", "image2pipe", "-c:v", "png", "-framerate", str(fps), "-i", str(head)]
    else:
        graph = (f"[0:v]vflip,split[a][b];[a]{CONVERT},format={pixel_format}[day];"
                 f"[b]{NIGHT},{CONVERT},format={pixel_format}[night]")
        extra = []
    out = []
    for label, path in (("day", day), ("night", night)):
        out += ["-map", f"[{label}]", "-an", *codec, *TAGS, "-bsf:v", color_metadata, "-f", "matroska", str(path)]
    return ["ffmpeg", "-y", "-nostdin", "-v", "error", "-filter_complex_threads", "2",
            "-f", "rawvideo", "-pixel_format", "rgba", "-video_size", size, "-framerate", str(fps), "-i", "-",
            *extra, "-filter_complex", graph, *out]


@contextlib.contextmanager
def child(args, **kwargs):
    proc = subprocess.Popen(args, start_new_session=True, **kwargs)
    try:
        yield proc
    finally:
        if proc.poll() is None:
            os.killpg(proc.pid, signal.SIGTERM)
            try:
                proc.wait(timeout=5)
            except subprocess.TimeoutExpired:
                os.killpg(proc.pid, signal.SIGKILL)
                proc.wait()


class Chunks:
    def __init__(self, config, codec, work, report):
        self.config, self.codec, self.work, self.report = config, codec, work, report
        self.plan = plan(config["frames"], config["fade"], CHUNK_SECONDS * config["fps"])
        self.head = work / "opening.pngs"
        self.opening = None
        self.movie = None
        self.current = None

    def paths(self, index):
        return tuple(self.work / f"chunk-{index:03d}.{label}.mkv" for label in ("day", "night"))

    def done(self, index):
        return all(path.is_file() for path in self.paths(index))

    def resume_at(self):
        if not self.head.is_file():
            return 0
        return next((a for i, (a, _, _) in enumerate(self.plan) if not self.done(i)), None)

    def finished_frames(self):
        if not self.head.is_file():
            return 0
        return self.config["fade"] + sum(b - a for i, (a, b, _) in enumerate(self.plan) if self.done(i))

    def index_of(self, frame):
        return next((i for i, (a, b, _) in enumerate(self.plan) if a <= frame < b), len(self.plan) - 1)

    def feed(self, frame, data):
        fade = self.config["fade"]
        if frame < fade:
            if frame == 0:
                self.opening = (self.work / "opening.pngs.part").open("wb")
            self.opening.write(data)
            if frame == fade - 1:
                self.opening.close()
                self.opening = None
                (self.work / "opening.pngs.part").rename(self.head)
            return
        index = self.index_of(frame)
        a, b, seam = self.plan[index]
        if frame == a:
            day, night = (path.with_suffix(".part") for path in self.paths(index))
            self.current = index
            self.movie = subprocess.Popen(chunk_command(self.config, self.codec, seam, self.head, day, night),
                                          stdin=subprocess.PIPE, start_new_session=True)
        self.movie.stdin.write(data)
        if frame == b - 1:
            self.movie.stdin.close()
            if self.movie.wait() != 0:
                self.movie = None
                raise RuntimeError("The encoder failed")
            self.movie = None
            for path in self.paths(index):
                path.with_suffix(".part").rename(path)
            self.current = None
            self.report(self.finished_frames())

    def kill(self):
        movie = self.movie
        if movie and movie.poll() is None:
            with contextlib.suppress(ProcessLookupError):
                os.killpg(movie.pid, signal.SIGKILL)

    def abort(self):
        if self.opening:
            self.opening.close()
            self.opening = None
        if self.movie:
            self.kill()
            self.movie.wait()
            with contextlib.suppress(OSError):
                self.movie.stdin.close()
            self.movie = None
        for path in self.work.glob("*.part"):
            path.unlink()
        self.current = None


def page(config):
    return ('<!doctype html><style>*{margin:0}body{overflow:hidden}</style><div id="pond"></div><script>'
            'window.__koiManual=true;performance.now=()=>0;'
            f'Math.random=(a=>()=>{{a=a+0x6D2B79F5|0;let t=Math.imul(a^a>>>15,1|a);'
            f't=t+Math.imul(t^t>>>7,61|t)^t;return((t^t>>>14)>>>0)/4294967296}})({config["seed"]});'
            f'window.capture={json.dumps(config)}</script><script src="pond.js"></script>').encode()


def capture(config, script, browser, work, start, sink, kill, report):
    token = "/" + secrets.token_urlsafe(24) + "/"
    html = page({**config, "start": start})
    frame = start
    deadline = time.monotonic() + STALL_SECONDS
    order = threading.Lock()
    failures = []
    stage = ["waiting for the browser"]
    raw_size = config["width"] * config["height"] * 4

    class Handler(BaseHTTPRequestHandler):
        def log_message(self, *args):
            pass

        def setup(self):
            super().setup()
            self.connection.settimeout(STALL_SECONDS)

        def reply(self, content, mime):
            self.send_response(200)
            self.send_header("Content-Type", mime)
            self.send_header("Content-Length", str(len(content)))
            self.end_headers()
            self.wfile.write(content)

        def do_GET(self):
            if self.path == token:
                self.reply(html, "text/html")
            elif self.path == token + "pond.js":
                self.reply(script, "text/javascript")
            else:
                self.send_error(404)

        def do_POST(self):
            with order:
                try:
                    self.take()
                except (OSError, RuntimeError, ValueError, EOFError) as error:
                    failures.append(error)

        def take(self):
            nonlocal frame, deadline
            length = int(self.headers.get("Content-Length", 0))
            if self.path == token + "error":
                raise RuntimeError(self.rfile.read(min(length, 512)).decode(errors="replace"))
            if self.path.startswith(token + "seek/"):
                deadline = time.monotonic() + STALL_SECONDS
                self.reply(b"", "text/plain")
                return
            if self.path != token + f"frame/{frame}":
                self.send_error(404)
                return
            if frame < config["fade"]:
                if not 0 < length <= raw_size * 2:
                    raise ValueError("Invalid opening frame")
            elif length != raw_size:
                raise ValueError("Incomplete frame")
            stage[0] = "a frame upload"
            data = self.rfile.read(length)
            if len(data) != length:
                raise EOFError("Frame interrupted")
            stage[0] = "the encoder"
            sink(frame, data)
            stage[0] = "waiting for the browser"
            frame += 1
            report(frame)
            deadline = time.monotonic() + STALL_SECONDS
            self.reply(b"", "text/plain")

    class Server(ThreadingHTTPServer):
        daemon_threads = True
        block_on_close = False

        def handle_error(self, request, client_address):
            pass

    def cancel_pending_frame():
        if frame < config["frames"]:
            kill()
            if order.acquire(timeout=STALL_SECONDS):
                order.release()

    stall = None
    with contextlib.ExitStack() as stack:
        stack.callback(cancel_pending_frame)
        server = stack.enter_context(Server(("127.0.0.1", 0), Handler))
        server.timeout = 1
        url = f"http://127.0.0.1:{server.server_port}{token}"
        profile = stack.enter_context(tempfile.TemporaryDirectory(dir=work, prefix="profile-"))
        log = stack.enter_context((work / "browser.log").open("w+"))
        chrome = stack.enter_context(child([browser, *CHROME_FLAGS, f"--user-data-dir={profile}", url],
                                           stdout=subprocess.DEVNULL, stderr=log))
        while frame < config["frames"]:
            if failures:
                stall = Stall(str(failures[0]), frame)
            elif chrome.poll() is not None:
                stall = Stall("The browser exited", frame)
            elif time.monotonic() > deadline:
                stall = Stall(f"Stalled in {stage[0]}", frame)
            if stall:
                break
            server.handle_request()
    if stall:
        raise stall


def render(config, script, browser, work, codec):
    total = config["frames"]
    shown = [-1]

    def report(frames):
        pct = frames * 98 // total
        if pct > shown[0]:
            shown[0] = pct
            emit(progress=pct)

    chunks = Chunks(config, codec, work, report)
    tries = {}
    with (work / "attempts.log").open("a") as history:
        while (start := chunks.resume_at()) is not None:
            report(chunks.finished_frames())
            try:
                capture(config, script, browser, work, start, chunks.feed, chunks.kill, report)
            except Stall as error:
                chunks.abort()
                index = -1 if error.frame < config["fade"] else chunks.index_of(error.frame)
                tries[index] = tries.get(index, 0) + 1
                history.write(f"{time.strftime('%F %T')} chunk {index}: {error}\n")
                history.flush()
                emit(retry=tries[index], chunk=index)
                if tries[index] > RETRIES:
                    raise RuntimeError(f"Gave up after {RETRIES} retries: {error}") from None
            except BaseException:
                chunks.abort()
                raise
    return [chunks.paths(i) for i in range(len(chunks.plan))]


def join(parts, output, *, profile="quality"):
    listing = output.with_suffix(".txt")
    listing.write_text("".join(f"file '{p}'\n" for p in parts))
    run("ffmpeg", "-nostdin", "-v", "error", "-y", "-f", "concat", "-safe", "0", "-i", listing,
        "-c", "copy", "-tag:v", "hvc1" if profile == "quality" else "avc1",
        "-movflags", "+faststart", "-f", "mp4", output)
    listing.unlink()


def work_dir(cache, config, codec):
    key = hashlib.sha256(json.dumps([REVISION, config, codec, NIGHT, CHUNK_SECONDS]).encode()
                         + SOURCE.read_bytes()).hexdigest()[:16]
    root = cache / "work"
    root.mkdir(parents=True, exist_ok=True)
    for old in root.iterdir():
        if old.name != key and old.is_dir() and time.time() - old.stat().st_mtime > KEEP_DAYS * 86400:
            shutil.rmtree(old, ignore_errors=True)
    work = root / key
    work.mkdir(exist_ok=True)
    for stale in [*work.glob("*.part"), *work.glob("profile-*")]:
        shutil.rmtree(stale, ignore_errors=True) if stale.is_dir() else stale.unlink()
    return work


def publish(day, night, thumb, poster, name):
    thumbs = CACHE / "kuwai/live-thumbs"
    thumbs.mkdir(parents=True, exist_ok=True)
    SAVERS.mkdir(parents=True, exist_ok=True)
    with (LIBRARY / ".import.lock").open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        numbers = [int(n) for f in LIBRARY.iterdir() if (n := f.name.partition("-")[0]).isascii() and n.isdigit()]
        number = max(numbers, default=0) + 1
        while True:
            stem = f"{number}-{name}"
            image, still, film = thumbs / (stem + ".jpg"), SAVERS / (stem + ".jpg"), SAVERS / (stem + ".mp4")
            if not any(os.path.lexists(path) for path in (image, still, film, LIBRARY / film.name)):
                break
            number += 1
        target = LIBRARY / film.name
        installed = []
        try:
            for dest, source in ((image, thumb), (still, poster)):
                with dest.open("xb") as fp:
                    installed.append(dest)
                    with source.open("rb") as src:
                        shutil.copyfileobj(src, fp)
            night.rename(film)
            installed.append(film)
            day.rename(target)
        except BaseException:
            for path in reversed(installed):
                path.unlink(missing_ok=True)
            raise
    return target, film


def main():
    parser = argparse.ArgumentParser(prog="kuwai wall koipond")
    parser.add_argument("--look", choices=LOOKS, default="natural")
    parser.add_argument("--seed", type=int, metavar="N")
    parser.add_argument("--seconds", type=int, default=75, metavar="N")
    parser.add_argument("--profile", choices=PROFILES, default="quality")
    parser.add_argument("--res", choices=["1280x720", "1920x1080", "2560x1440", "3840x2160"])
    parser.add_argument("--fps", type=int, choices=[30, 33, 60])
    args = parser.parse_args()
    if args.seed is not None and not 0 <= args.seed < 2**31:
        parser.error("--seed must be between 0 and 2147483647")
    if not 4 <= args.seconds <= 300:
        parser.error("--seconds must be between 4 and 300")
    resolution, default_fps = PROFILES[args.profile]
    width, height = map(int, (args.res or resolution).split("x"))
    fps = args.fps or default_fps
    have, need = free_memory(), needed_memory(width, height)
    if have < need:
        raise Refusal(f"Not enough free memory to render the pond: {have / GIB:.1f} GB free, "
                      f"{need / GIB:.1f} GB needed. Close some apps and try again.")
    browser = next((p for name in ("chromium", "chromium-browser", "google-chrome-stable", "google-chrome")
                    if (p := shutil.which(name))), None)
    if not browser:
        raise Refusal("Install Chromium or Google Chrome to render a pond.")
    start = time.monotonic()
    cache = CACHE / "kw/koipond"
    cache.mkdir(parents=True, exist_ok=True)
    seed = LOOKS[args.look] if args.seed is None else args.seed
    config = dict(width=width, height=height, look=args.look, seed=seed, fps=fps,
                  frames=args.seconds * fps, fade=fps * 3 // 2, profile=args.profile)
    with (cache / "render.lock").open("a") as lock:
        try:
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError:
            raise Refusal("A pond is already rendering.") from None
        script = bundle(cache)
        codec = encoder(args.profile)
        work = work_dir(cache, config, codec)
        parts = render(config, script, browser, work, codec)
        LIBRARY.mkdir(parents=True, exist_ok=True)
        SAVERS.mkdir(parents=True, exist_ok=True)
        with tempfile.TemporaryDirectory(dir=LIBRARY, prefix=".pond-") as day_stage, \
                tempfile.TemporaryDirectory(dir=SAVERS, prefix=".pond-") as night_stage:
            day, night = Path(day_stage) / "loop.mp4", Path(night_stage) / "night.mp4"
            join([p[0] for p in parts], day, profile=args.profile)
            join([p[1] for p in parts], night, profile=args.profile)
            thumb, poster = Path(day_stage) / "preview.jpg", Path(night_stage) / "still.jpg"
            at = str((args.seconds - 1.5) / 3)
            run("ffmpeg", "-nostdin", "-v", "error", "-ss", at, "-i", day,
                "-frames:v", "1", "-vf", "scale=640:-2", "-q:v", "3", thumb)
            run("ffmpeg", "-nostdin", "-v", "error", "-ss", at, "-i", night, "-frames:v", "1", "-q:v", "2", poster)
            target, film = publish(day, night, thumb, poster, f"koipond-{args.look}-{seed}")
        shutil.rmtree(work, ignore_errors=True)
        emit(progress=100, path=str(target), night=str(film), bytes=target.stat().st_size,
             night_bytes=film.stat().st_size, seconds=round(time.monotonic() - start, 1))


if __name__ == "__main__":
    signal.signal(signal.SIGTERM, lambda *_: sys.exit(143))
    try:
        main()
    except Refusal as error:
        emit(error=str(error))
        sys.exit(f"koipond: {error}")
    except (OSError, RuntimeError, ValueError, EOFError, subprocess.CalledProcessError) as error:
        sys.exit(f"koipond: {error}")
