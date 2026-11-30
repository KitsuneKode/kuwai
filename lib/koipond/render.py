import argparse
import contextlib
import fcntl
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
SOURCE = Path(__file__).with_name("capture.jsx")
CACHE = Path(os.environ.get("XDG_CACHE_HOME", Path.home() / ".cache"))
LIBRARY = Path.home() / "Pictures/live-wallpapers"
SAVERS = Path.home() / ".local/share/kuwai-data/screensavers"


def run(*args, **kwargs):
    subprocess.run(args, check=True, stdin=subprocess.DEVNULL, stdout=sys.stderr, **kwargs)


def bundle(cache):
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
    result = subprocess.run([esbuild, "--bundle", "--loader=tsx", "--jsx=automatic",
                             "--define:process.env.NODE_ENV=\"production\"", "--minify"],
                            cwd=source, input=SOURCE.read_bytes(), stdout=subprocess.PIPE, check=True,
                            env={**os.environ, "NODE_PATH": str(demo / "node_modules")})
    return result.stdout


def encoder():
    gpu = ["-c:v", "hevc_nvenc", "-preset", "p6", "-rc", "vbr", "-cq", "19", "-b:v", "0",
           "-profile:v", "main10", "-pix_fmt", "p010le"]
    probe = subprocess.run(["ffmpeg", "-nostdin", "-loglevel", "error", "-f", "lavfi", "-i",
                            "color=size=256x256", "-frames:v", "1", *gpu, "-f", "null", "-"],
                           stderr=subprocess.DEVNULL)
    return gpu if probe.returncode == 0 else ["-c:v", "libx265", "-preset", "slow", "-crf", "18",
                                               "-profile:v", "main10", "-pix_fmt", "yuv420p10le"]


def encode_command(config, head, output, codec):
    fps, frames, fade = (config[key] for key in ("fps", "frames", "fade"))
    size = f"{config['width']}x{config['height']}"
    convert = "scale=out_color_matrix=bt709:out_range=tv,format=yuv444p10le"
    filters = (f"[0:v]vflip,{convert}[rest];[1:v]{convert}[head];"
               f"[rest][head]xfade=duration={fade/fps}:offset={(frames-2*fade)/fps},format=yuv420p10le")
    return ["ffmpeg", "-y", "-nostdin", "-v", "error", "-filter_complex_threads", "2",
            "-f", "rawvideo", "-pixel_format", "rgba", "-video_size", size, "-framerate", str(fps), "-i", "-",
            "-f", "image2pipe", "-c:v", "png", "-framerate", str(fps), "-i", str(head),
            "-filter_complex", filters, "-an", *codec, "-colorspace", "bt709", "-color_primaries", "bt709",
            "-color_trc", "bt709", "-bsf:v", "hevc_metadata=colour_primaries=1:transfer_characteristics=1:matrix_coefficients=1:video_full_range_flag=0",
            "-tag:v", "hvc1", "-movflags", "+faststart", "-f", "mp4", str(output)]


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


def capture(config, script, browser, work, output):
    token = "/" + secrets.token_urlsafe(24) + "/"
    page = ('<!doctype html><style>*{margin:0}body{overflow:hidden}</style><div id="pond"></div>'
            f'<script>window.capture={json.dumps(config)}</script><script src="pond.js"></script>').encode()
    frame = 0
    progress = -1
    deadline = time.monotonic() + 90
    codec = encoder()
    head = work / "opening.pngs"
    order = threading.Lock()
    failures = []
    stage = ["Chromium stopped producing frames"]
    with contextlib.ExitStack() as stack:
        opening = stack.enter_context(head.open("wb"))
        movie = None

        class Handler(BaseHTTPRequestHandler):
            def log_message(self, *args):
                pass

            def setup(self):
                super().setup()
                self.connection.settimeout(60)

            def reply(self, content, mime):
                self.send_response(200)
                self.send_header("Content-Type", mime)
                self.send_header("Content-Length", str(len(content)))
                self.end_headers()
                self.wfile.write(content)

            def do_GET(self):
                if self.path == token:
                    self.reply(page, "text/html")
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
                nonlocal frame, progress, deadline, movie
                length = int(self.headers.get("Content-Length", 0))
                if self.path == token + "error":
                    raise RuntimeError(self.rfile.read(min(length, 512)).decode(errors="replace"))
                if self.path != token + f"frame/{frame}":
                    self.send_error(404)
                    return
                raw_size = config["width"] * config["height"] * 4
                if frame < config["fade"]:
                    if not 0 < length <= raw_size * 2:
                        raise ValueError("Invalid opening frame")
                    dest = opening
                else:
                    if length != raw_size:
                        raise ValueError("Incomplete frame")
                    if movie is None:
                        opening.close()
                        movie = stack.enter_context(child(encode_command(config, head, output, codec), stdin=subprocess.PIPE))
                    dest = movie.stdin
                data = self.rfile.read(length)
                if len(data) != length:
                    raise EOFError("Frame interrupted")
                stage[0] = "The encoder stopped taking frames"
                dest.write(data)
                stage[0] = "Chromium stopped producing frames"
                frame += 1
                pct = frame * 99 // config["frames"]
                if pct != progress:
                    progress = pct
                    print(json.dumps({"progress": pct}), flush=True)
                deadline = time.monotonic() + 90
                self.reply(b"", "text/plain")

        class Server(ThreadingHTTPServer):
            daemon_threads = True
            block_on_close = False

            def handle_error(self, request, client_address):
                pass

        server = stack.enter_context(Server(("127.0.0.1", 0), Handler))
        server.timeout = 1
        url = f"http://127.0.0.1:{server.server_port}{token}"
        log = stack.enter_context((work / "chrome.log").open("w+"))
        chrome = stack.enter_context(child([browser, "--headless", "--ozone-platform=headless", "--enable-gpu",
            "--ignore-gpu-blocklist", "--disable-software-rasterizer", "--no-first-run",
            "--disable-background-networking", "--disable-extensions", "--disable-sync",
            "--disable-background-timer-throttling", "--disable-renderer-backgrounding",
            "--disable-backgrounding-occluded-windows", "--disable-hang-monitor", "--force-color-profile=srgb",
            f"--user-data-dir={work / 'profile'}", url], stdout=subprocess.DEVNULL, stderr=log))
        try:
            while frame < config["frames"]:
                if failures:
                    raise failures[0]
                if chrome.poll() is not None or time.monotonic() > deadline:
                    raise RuntimeError(stage[0])
                server.handle_request()
            with order:
                if failures:
                    raise failures[0]
        except (OSError, RuntimeError, ValueError, EOFError) as error:
            log.seek(0)
            tail = [line.strip() for line in log.read().splitlines() if line.strip()][-6:]
            raise RuntimeError("\n".join([f"{error} (frame {frame})", *tail])) from None
        movie.stdin.close()
        if movie.wait() != 0:
            raise RuntimeError("Loop encoding failed")


def publish(output, thumb, poster, name):
    thumbs = CACHE / "kuwai/live-thumbs"
    thumbs.mkdir(parents=True, exist_ok=True)
    SAVERS.mkdir(parents=True, exist_ok=True)
    with (LIBRARY / ".import.lock").open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        numbers = [int(n) for f in LIBRARY.iterdir() if (n := f.name.partition("-")[0]).isascii() and n.isdigit()]
        number = max(numbers, default=0) + 1
        while True:
            stem = f"{number}-{name}"
            image, still, link = thumbs / (stem + ".jpg"), SAVERS / (stem + ".jpg"), SAVERS / (stem + ".mp4")
            if not any(os.path.lexists(path) for path in (image, still, link)):
                break
            number += 1
        target = LIBRARY / link.name
        installed = []
        try:
            for dest, source in ((image, thumb), (still, poster)):
                with dest.open("xb") as fp:
                    installed.append(dest)
                    with source.open("rb") as src:
                        shutil.copyfileobj(src, fp)
            link.symlink_to(target)
            installed.append(link)
            output.rename(target)
        except BaseException:
            for path in reversed(installed):
                path.unlink(missing_ok=True)
            raise
    return target


def main():
    parser = argparse.ArgumentParser(prog="kuwai-wall koipond")
    parser.add_argument("--look", choices=LOOKS, default="natural")
    parser.add_argument("--seed", type=int, metavar="N")
    parser.add_argument("--seconds", type=int, default=75, metavar="N")
    parser.add_argument("--res", choices=["1280x720", "1920x1080", "2560x1440", "3840x2160"], default="2560x1440")
    parser.add_argument("--fps", type=int, choices=[30, 60], default=60)
    args = parser.parse_args()
    if args.seed is not None and not 0 <= args.seed < 2**31:
        parser.error("--seed must be between 0 and 2147483647")
    if not 4 <= args.seconds <= 300:
        parser.error("--seconds must be between 4 and 300")
    browser = next((p for name in ("chromium", "chromium-browser", "google-chrome-stable", "google-chrome")
                    if (p := shutil.which(name))), None)
    if not browser:
        parser.error("Install Chromium or Google Chrome to render a pond")
    start = time.monotonic()
    cache = CACHE / "kw/koipond"
    cache.mkdir(parents=True, exist_ok=True)
    width, height = map(int, args.res.split("x"))
    seed = LOOKS[args.look] if args.seed is None else args.seed
    config = dict(width=width, height=height, look=args.look, seed=seed, fps=args.fps,
                  frames=args.seconds * args.fps, fade=args.fps * 3 // 2)
    with (cache / "render.lock").open("a") as lock:
        try:
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError:
            raise RuntimeError("A pond is already rendering") from None
        script = bundle(cache)
        LIBRARY.mkdir(parents=True, exist_ok=True)
        with tempfile.TemporaryDirectory(dir=LIBRARY, prefix=".pond-") as stage, tempfile.TemporaryDirectory(dir=cache, prefix="work-") as temp:
            output, thumb = Path(stage) / "loop.mp4", Path(stage) / "preview.jpg"
            capture(config, script, browser, Path(temp), output)
            poster = Path(stage) / "still.jpg"
            run("ffmpeg", "-nostdin", "-v", "error", "-ss", str((args.seconds - 1.5) / 3), "-i", output,
                "-frames:v", "1", "-q:v", "2", poster,
                "-frames:v", "1", "-vf", "scale=640:-2", "-q:v", "3", thumb)
            target = publish(output, thumb, poster, f"koipond-{args.look}-{seed}")
            print(json.dumps({"progress": 100, "path": str(target), "bytes": target.stat().st_size,
                              "seconds": round(time.monotonic() - start, 1)}), flush=True)


if __name__ == "__main__":
    signal.signal(signal.SIGTERM, lambda *_: sys.exit(143))
    try:
        main()
    except (OSError, RuntimeError, ValueError, EOFError, subprocess.CalledProcessError) as error:
        sys.exit(f"koipond: {error}")
