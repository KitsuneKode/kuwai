#!/usr/bin/env python3
"""A viewer of the private desktop's screen, and what it was shown.

Runs inside a kuwai-sandbox-session. It asks for the next changed frame the way
a screen share does, so a still picture sends nothing, and it looks at every
frame it gets. Private things are drawn in magenta, which nothing else uses:
one magenta frame is one uncovered frame.

    kuwai_share_probe.py OUT_DIR [--actions a,b] [--stills 0.3,1] [--counts 4,2] [--fresh N] [--portal]
"""
import argparse
import json
import mmap
import os
import select
import shutil
import socket
import struct
import subprocess
import sys
import threading
import time
import zlib
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import kuwai_vinput as vinput  # noqa: E402
from kuwai_sandbox_session import shell_command  # noqa: E402

CHAT = "signal"
PLAIN = "probe-plain"
SHADES = ("ff00ff", "ff10e0", "f000d0")
SHELL = os.environ.get("KUWAI_PROBE_SHELL", "")


def private_mask(np, pixels, swapped):
    a = pixels[..., 0].astype(np.int16)
    g = pixels[..., 1].astype(np.int16)
    b = pixels[..., 2].astype(np.int16)
    if swapped:
        a, b = b, a
    return (a > 90) & (b > 90) & (np.minimum(a, b) - g > 70)


def solid(mask):
    rows = mask[:-2] & mask[1:-1] & mask[2:]
    return int((rows[:, :-2] & rows[:, 1:-1] & rows[:, 2:]).sum())


def write_png(path, rgb):
    h, w, _ = rgb.shape
    raw = b"".join(b"\x00" + rgb[y].tobytes() for y in range(h))

    def chunk(kind, data):
        return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data))
    Path(path).write_bytes(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0)) + chunk(b"IDAT", zlib.compress(raw, 1)) + chunk(b"IEND", b""))


class Viewer(vinput._WaylandClient):
    """zwlr_screencopy with copy_with_damage: one frame per change, none while still."""

    def __init__(self, socket_path, on_frame):
        self.on_frame = on_frame
        self.stopped = False
        self.buffer = None
        super().__init__(socket_path)

    def _init_protocol(self):
        self.sock.sendall(vinput._wl_msg(1, 1, struct.pack("<I", 2)))
        self._roundtrip()
        self.output = self._bind("wl_output", 1)
        self.shm = self._bind("wl_shm", 1)
        self.manager = self._bind("zwlr_screencopy_manager_v1", 3)
        self._roundtrip()

    def _events(self):
        while not self.stopped:
            while len(self.buf) >= 8:
                oid, op, size = struct.unpack_from("<IHH", self.buf, 0)
                if len(self.buf) < size:
                    break
                payload, self.buf = self.buf[8:size], self.buf[size:]
                if oid == 1 and op == 0:
                    raise vinput.VirtualPointerError("wl_display error: " + repr(payload))
                yield oid, op, payload
            if not select.select([self.sock], [], [], 0.1)[0]:
                continue
            chunk = self.sock.recv(65536)
            if not chunk:
                return
            self.buf += chunk

    def _make_buffer(self, fmt, w, h, stride):
        fd = os.memfd_create("viewer", os.MFD_CLOEXEC)
        os.ftruncate(fd, stride * h)
        pool, buf = self._alloc_id(), self._alloc_id()
        socket.send_fds(self.sock, [vinput._wl_msg(self.shm, 0, struct.pack("<Ii", pool, stride * h))], [fd])
        self.sock.sendall(vinput._wl_msg(pool, 0, struct.pack("<IiiiiI", buf, 0, w, h, stride, fmt)))
        self.map = mmap.mmap(fd, stride * h)
        os.close(fd)
        self.buffer, self.shape = buf, (fmt, w, h, stride)

    def run(self):
        import numpy as np
        events = self._events()
        while not self.stopped:
            frame = self._alloc_id()
            self.sock.sendall(vinput._wl_msg(self.manager, 0, struct.pack("<IiI", frame, 0, self.output)))
            shape = None
            for oid, op, payload in events:
                if oid != frame:
                    continue
                if op == 0:
                    shape = struct.unpack("<IIII", payload)
                elif op == 6:
                    if self.buffer is None or self.shape != shape:
                        self._make_buffer(*shape)
                    self.sock.sendall(vinput._wl_msg(frame, 2, struct.pack("<I", self.buffer)))
                elif op == 2:
                    at = time.monotonic()
                    fmt, w, h, stride = self.shape
                    pixels = np.frombuffer(self.map, np.uint8).reshape(h, stride)[:, : w * 4].reshape(h, w, 4)
                    self.on_frame(at, pixels, fmt not in (0, 1))
                    break
                elif op == 3:
                    time.sleep(0.01)
                    break
            self.sock.sendall(vinput._wl_msg(frame, 1))


class PortalViewer:
    """A call's side of a share: a ScreenCast session with the portal's backend, read from its PipeWire node."""

    window = ""

    def __init__(self, _socket_path, on_frame):
        import gi
        gi.require_version("Gst", "1.0")
        gi.require_version("GstApp", "1.0")
        from gi.repository import Gio, GLib, Gst, GstApp  # noqa: F401
        self.gio, self.glib, self.gst = Gio, GLib, Gst
        Gst.init(None)
        self.on_frame, self.stopped, self.pipe = on_frame, False, None
        Path("/run/k/pick-answer").write_text(f"class {self.window}" if self.window else "[SELECTION]/screen:" + os.environ.get("KUWAI_PROBE_OUTPUT", "HEADLESS-1"))
        self.bus = Gio.bus_get_sync(Gio.BusType.SESSION, None)
        self.path = f"/org/freedesktop/portal/desktop/session/probe/s{time.monotonic_ns()}"
        self.sock = self

    def call(self, method, sig, *args):
        handle = f"/org/freedesktop/portal/desktop/request/probe/r{time.monotonic_ns()}"
        params = self.glib.Variant(sig, (handle, self.path, "probe", *args))
        return self.bus.call_sync("org.freedesktop.impl.portal.desktop.hyprland", "/org/freedesktop/portal/desktop",
                                  "org.freedesktop.impl.portal.ScreenCast", method, params, None, 0, 20000, None).unpack()

    def run(self):
        import numpy as np
        V = self.glib.Variant
        self.call("CreateSession", "(oosa{sv})", {})
        self.call("SelectSources", "(oosa{sv})", {"types": V("u", 3), "cursor_mode": V("u", 1)})
        code, results = self.call("Start", "(oossa{sv})", "", {})
        if code != 0 or not results.get("streams"):
            raise OSError(f"portal answered {code} {results}")
        node = results["streams"][0][0]
        self.pipe = self.gst.parse_launch(f"pipewiresrc path={node} always-copy=true ! video/x-raw ! videoconvert ! video/x-raw,format=BGRx ! appsink name=out sync=false max-buffers=8 drop=false")
        sink = self.pipe.get_by_name("out")
        self.pipe.set_state(self.gst.State.PLAYING)
        while not self.stopped:
            sample = sink.try_pull_sample(100 * self.gst.MSECOND)
            message = self.pipe.get_bus().pop_filtered(self.gst.MessageType.ERROR)
            if message:
                raise OSError(str(message.parse_error()))
            if not sample:
                continue
            caps = sample.get_caps().get_structure(0)
            w, h = caps.get_value("width"), caps.get_value("height")
            ok, data = sample.get_buffer().map(self.gst.MapFlags.READ)
            if ok:
                self.on_frame(time.monotonic(), np.frombuffer(data.data, np.uint8).reshape(h, w, 4), False)
                sample.get_buffer().unmap(data)

    def close(self):
        if self.pipe:
            self.pipe.set_state(self.gst.State.NULL)
        try:
            self.bus.call_sync("org.freedesktop.impl.portal.desktop.hyprland", self.path, "org.freedesktop.impl.portal.Session", "Close", None, None, 0, 5000, None)
        except self.glib.Error:
            pass


PAGE = r"""<!doctype html><title>call</title><script>
const get = async p => (await fetch(p, {cache: "no-store"})).text();
async function share() {
  const mine = await navigator.mediaDevices.getDisplayMedia({video: {frameRate: 60}, audio: false});
  const a = new RTCPeerConnection(), b = new RTCPeerConnection();
  a.onicecandidate = e => e.candidate && b.addIceCandidate(e.candidate);
  b.onicecandidate = e => e.candidate && a.addIceCandidate(e.candidate);
  const theirs = new Promise(done => b.ontrack = e => done(e.track));
  a.addTrack(mine.getVideoTracks()[0], mine);
  await a.setLocalDescription(await a.createOffer());
  await b.setRemoteDescription(a.localDescription);
  await b.setLocalDescription(await b.createAnswer());
  await a.setRemoteDescription(b.localDescription);
  const track = await theirs, frames = new MediaStreamTrackProcessor({track, maxBufferSize: 90}).readable.getReader();
  let canvas, ctx, on = true;
  get("/ended").then(() => { on = false; mine.getTracks().forEach(t => t.stop()); a.close(); b.close(); });
  while (on) {
    const {value, done} = await frames.read();
    if (done || !value) break;
    const w = Math.round(value.displayWidth / 2), h = Math.round(value.displayHeight / 2);
    if (!canvas || canvas.width !== w || canvas.height !== h) { canvas = new OffscreenCanvas(w, h); ctx = canvas.getContext("2d", {willReadFrequently: true}); }
    ctx.drawImage(value, 0, 0, w, h);
    value.close();
    await fetch(`/frame/${w}/${h}`, {method: "POST", body: ctx.getImageData(0, 0, w, h).data});
  }
}
(async () => { for (;;) { await get("/start"); try { await share(); } catch (e) { await fetch("/failed", {method: "POST", body: String(e)}); } } })();
</script>"""


class BrowserViewer:
    """A real call: Chrome shares the screen through the desktop's portal and another peer receives it."""

    server, now, begin = None, None, None

    def __init__(self, _socket_path, on_frame):
        import http.server
        self.on_frame, self.stopped, self.sock, self.wrong = on_frame, False, self, ""
        self.over = threading.Event()
        cls = BrowserViewer
        if not cls.server:
            Path("/run/k/pick-answer").write_text("[SELECTION]/screen:" + os.environ.get("KUWAI_PROBE_OUTPUT", "HEADLESS-1"))
            cls.begin = threading.Semaphore(0)

            class Call(http.server.BaseHTTPRequestHandler):
                protocol_version = "HTTP/1.1"

                def log_message(self, *_):
                    pass

                def say(self, body=b"ok", kind="text/plain"):
                    self.send_response(200)
                    self.send_header("Content-Type", kind)
                    self.send_header("Content-Length", str(len(body)))
                    self.end_headers()
                    self.wfile.write(body)

                def do_GET(self):
                    if self.path == "/start":
                        cls.begin.acquire()
                    elif self.path == "/ended" and cls.now:
                        cls.now.over.wait()
                    self.say(PAGE.encode() if self.path == "/" else b"ok", "text/html" if self.path == "/" else "text/plain")

                def do_POST(self):
                    import numpy as np
                    body = self.rfile.read(int(self.headers["Content-Length"]))
                    view = cls.now
                    if self.path == "/failed":
                        view.wrong = body.decode()[:200]
                    elif view and not view.stopped:
                        w, h = (int(x) for x in self.path.split("/")[2:4])
                        view.on_frame(time.monotonic(), np.frombuffer(body, np.uint8).reshape(h, w, 4), True)
                    self.say()

            cls.server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Call)
            threading.Thread(target=cls.server.serve_forever, daemon=True).start()
            url = f"http://127.0.0.1:{cls.server.server_port}/"
            subprocess.run(["pkill", "-f", "user-data-dir=/run/k/call"])
            subprocess.Popen(["/opt/google/chrome/chrome", "--no-sandbox", "--ozone-platform=wayland", "--no-first-run", "--no-default-browser-check", "--user-data-dir=/run/k/call",
                              "--use-fake-ui-for-media-stream", "--allow-loopback-in-peer-connection", "--disable-features=GetDisplayMediaRequiresUserActivation", "--disable-renderer-backgrounding",
                              "--disable-backgrounding-occluded-windows", "--disable-background-timer-throttling", f"--app={url}"],
                             stdout=open("/run/k/chrome.log", "w"), stderr=subprocess.STDOUT, start_new_session=True, env={**os.environ, "XDG_SESSION_TYPE": "wayland", "XDG_CURRENT_DESKTOP": "Hyprland"})
            wait_for(lambda: any("127.0.0.1" in w.get("class", "") for w in windows()), 20)

    def run(self):
        BrowserViewer.now = self
        BrowserViewer.begin.release()
        while not self.stopped:
            if self.wrong:
                raise OSError(self.wrong)
            time.sleep(0.05)

    def close(self):
        self.over.set()


PICKER = r"""#!/bin/sh
read -r how what < /run/k/pick-answer
[ "$how" = class ] || exec cat /run/k/pick-answer
id=$(printf '%s' "$XDPH_WINDOW_SHARING_LIST" | sed 's/\[HA>\]/\n/g' | grep -F "[HC>]$what[HT>]" | head -n 1)
printf '[SELECTION]/window:%s\n' "${id%%\[HC>\]*}"
"""
PORTAL = r"""mkdir -p ~/.config/hypr
printf 'screencopy {\n  custom_picker_binary = /run/k/pick\n}\n' > ~/.config/hypr/xdph.conf
export XDG_CURRENT_DESKTOP=Hyprland
pipewire >/run/k/pw.log 2>&1 &
sleep 0.5
wireplumber >/run/k/wp.log 2>&1 &
sleep 1
/usr/lib/xdg-desktop-portal-hyprland -v >/run/k/xdph.log 2>&1 &
sleep 1
"""
FRONT = r"""mkdir -p ~/.config/xdg-desktop-portal
printf '[preferred]\ndefault=hyprland\n' > ~/.config/xdg-desktop-portal/portals.conf
export XDG_CURRENT_DESKTOP=Hyprland
/usr/lib/xdg-desktop-portal -v >/run/k/xdp.log 2>&1 &
sleep 1
"""


def start_portal():
    pick = Path("/run/k/pick")
    pick.write_text(PICKER)
    pick.chmod(0o755)
    subprocess.run(["sh", "-c", PORTAL])


def restart_shell():
    subprocess.run(["pkill", "-x", "qs"])
    wait_for(lambda: subprocess.run(["pgrep", "-x", "qs"], capture_output=True).returncode != 0, 4)
    shell = subprocess.Popen(shell_command(Path(SHELL).parent, "/run/k"), stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True)
    Path("/run/k/kuwai/shell.pid").write_text(f"{shell.pid}\n")


class Watch:
    kind = Viewer

    def __init__(self, socket_path, out, keep=400):
        self.socket_path, self.out, self.keep = socket_path, Path(out), keep
        self.frames, self.viewer, self.thread = [], None, None
        self.lock = threading.Lock()
        self.label = "start"
        self.saved = 0

    def on_frame(self, at, pixels, swapped):
        import numpy as np
        mask = private_mask(np, pixels, swapped)
        hits = int(mask.sum())
        shown = solid(mask) if hits else 0
        rec = {"at": round(at, 4), "during": self.label, "private": hits, "shown": shown, "leak": shown > 0}
        with self.lock:
            n = len(self.frames)
            self.frames.append(rec)
        if rec["leak"] or self.saved < self.keep:
            small = pixels[::3, ::3, :3]
            if not swapped:
                small = small[..., ::-1]
            name = f"{n:05d}-{'LEAK-' if rec['leak'] else ''}{self.label.replace(' ', '_')}.png"
            write_png(self.out / name, np.ascontiguousarray(small))
            self.saved += 1

    def start(self):
        self.viewer = self.kind(self.socket_path, self.on_frame)
        self.thread = threading.Thread(target=self._run, args=(self.viewer,), daemon=True)
        self.thread.start()

    def _run(self, viewer):
        try:
            viewer.run()
        except Exception as exc:
            if not viewer.stopped:
                with self.lock:
                    self.frames.append({"at": time.monotonic(), "during": self.label, "error": str(exc), "leak": True})

    def stop(self):
        self.viewer.stopped = True
        self.thread.join(2)
        self.viewer.sock.close()


def run(*argv, timeout=5):
    return subprocess.run(argv, capture_output=True, text=True, timeout=timeout)


def ev(lua):
    return run("hyprctl", "eval", lua).stdout.strip()


def ipc(*args):
    try:
        return run("qs", "ipc", "-p", SHELL, "call", *args).stdout
    except subprocess.TimeoutExpired:
        return ""


def shell_ready():
    return '"open"' in ipc("overview", "state")


def mission_control(on):
    if on:
        ev('hl.dispatch(hl.dsp.global("kuwai:overview"))')
    else:
        run("wtype", "-k", "Escape")
    if not wait_for(lambda: json.loads(ipc("overview", "state") or "{}").get("open") is on, 5):
        raise SystemExit(f"Mission Control did not {'open' if on else 'close'}")


def tty(cls, shade):
    fifo = f"/run/k/probe-{cls}-{time.monotonic_ns()}"
    os.mkfifo(fifo)
    code = f'printf "\\033[?25l\\033]11;#{shade}\\007"; while :; do read -r c < {fifo} && printf "\\033]11;#%s\\007" "$c"; done'
    proc = subprocess.Popen(["kitty", "--config", "NONE", "-o", "background=#" + shade, "-o", "window_padding_width=0", "-o", "confirm_os_window_close=0", "--class", cls, "sh", "-c", code],
                            stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    return proc, fifo


def windows():
    try:
        return json.loads(run("hyprctl", "-j", "clients").stdout)
    except ValueError:
        return []


def wait_for(ok, seconds=8.0):
    until = time.monotonic() + seconds
    while time.monotonic() < until:
        if ok():
            return True
        time.sleep(0.05)
    return False


class Desk:
    def __init__(self):
        self.shade = 0
        self.chat = self.fifo = None
        self.icon = "/run/k/probe-icon.png"
        import numpy as np
        write_png(self.icon, np.full((96, 96, 3), (255, 0, 255), np.uint8))
        self.n = 0

    def open_chat(self):
        self.chat, self.fifo = tty(CHAT, SHADES[0])
        return wait_for(lambda: any(w.get("class") == CHAT and w.get("mapped") for w in windows()))

    def close_chat(self):
        ev(f"hl.dispatch(hl.dsp.window.close({{ window = 'class:^{CHAT}$' }}))")
        ok = wait_for(lambda: not any(w.get("class") == CHAT for w in windows()))
        self.chat = None
        return ok

    def do(self, action):
        if action == "chat":
            self.shade = (self.shade + 1) % len(SHADES)
            with open(self.fifo, "w") as f:
                f.write(SHADES[self.shade] + "\n")
        elif action == "notify":
            self.n += 1
            run("notify-send", "-a", "Signal", "-u", "critical" if self.n % 2 else "normal", "-i", self.icon, f"Private {self.n}", "a private message")
        elif action == "island":
            ipc("island", "open", ("notifications", "calendar", "agents")[self.n % 3])
            self.n += 1
            time.sleep(0.5)
            ipc("island", "close")
        elif action == "reload":
            run("hyprctl", "reload")
        elif action == "restart":
            restart_shell()
            self.do("chat")
            wait_for(shell_ready, 30)
        elif action == "overview":
            mission_control(True)
            time.sleep(0.8)
            mission_control(False)
        elif action == "shot":
            run(str(Path(SHELL).parent / "bin/kuwai-uncover"), "grim", "-s", "0.2", "/run/k/shot.png")
        elif action == "close":
            self.close_chat()
            time.sleep(0.4)
            self.open_chat()
        else:
            raise SystemExit("unknown action " + action)


def state(key):
    try:
        lines = (Path.home() / ".local/state/kuwai/state").read_text().splitlines()
    except OSError:
        return ""
    return next((x.split("=", 1)[1] for x in lines if x.startswith(key + "=")), "")


def sharing():
    return state("sharing")


def picture(uncover):
    import numpy as np
    out = Path("/run/k/probe-shot.ppm")
    out.unlink(missing_ok=True)
    asked = [str(Path(SHELL).parent / "bin/kuwai-uncover")] if uncover else []
    run(*asked, "grim", "-t", "ppm", str(out))
    data = out.read_bytes()
    head = data.split(b"\n", 3)
    w, h = map(int, head[1].split())
    rgb = np.frombuffer(head[3], np.uint8).reshape(h, w, 3)
    return solid(private_mask(np, rgb, False)) > 1000


def checks(watch, name):
    said = {}
    began = time.monotonic()
    said["idle: nobody watches"] = wait_for(lambda: sharing() == "0" and not state("share_direct") and not state("share_stream"), 75)
    said["seconds until idle"] = round(time.monotonic() - began, 1)
    said["idle: my screenshot shows it"] = picture(True)
    time.sleep(1.2)
    mission_control(True)
    time.sleep(1.2)
    said["idle: Mission Control previews show it"] = picture(True)
    shutil.copy("/run/k/probe-shot.ppm", watch.out / "previews.ppm")
    mission_control(False)
    time.sleep(1.2)
    said["idle: any other capture hides it"] = not picture(False)
    said["idle: still sharing=0"] = sharing() == "0"
    time.sleep(1.2)
    watch.label = "checks"
    watch.start()
    began = time.monotonic()
    said["watched: sharing=1"] = wait_for(lambda: sharing() == "1", 15)
    said["seconds until told"] = round(time.monotonic() - began, 1)
    said["watched: my screenshot hides it"] = not picture(True)
    time.sleep(8)
    said["watched, still for 8 s: sharing=1"] = sharing() == "1"
    said["watched, still for 8 s: my screenshot hides it"] = not picture(True)
    watch.stop()
    if name:
        Path("/proc/self/comm").write_text("python3")
    began = time.monotonic()
    said["after: sharing=0"] = wait_for(lambda: sharing() == "0", 15)
    said["seconds until over"] = round(time.monotonic() - began, 1)
    time.sleep(4)
    said["after: my screenshot shows it"] = picture(True)
    if name:
        Path("/proc/self/comm").write_text(name)
    return said


def ordinary_seen(wl, out):
    tty(PLAIN, SHADES[0])
    wait_for(lambda: any(w.get("class") == PLAIN and w.get("mapped") for w in windows()))
    look = Watch(wl, out, 0)
    look.saved = look.keep
    look.start()
    seen = wait_for(lambda: any(f.get("shown") for f in look.frames), 10)
    look.stop()
    ev(f"hl.dispatch(hl.dsp.window.close({{ window = 'class:^{PLAIN}$' }}))")
    wait_for(lambda: not any(w.get("class") == PLAIN for w in windows()))
    for shot in out.glob("*LEAK*"):
        shot.unlink()
    time.sleep(0.5)
    return seen


def main():
    p = argparse.ArgumentParser()
    p.add_argument("out")
    p.add_argument("--actions", default="notify,chat,island,close")
    p.add_argument("--stills", default="0.3,0.6,1,3,10")
    p.add_argument("--counts", default="1,1,1,1,1")
    p.add_argument("--viewers", type=int, default=1)
    p.add_argument("--fresh", type=int, default=0, help="also start this many new shares over a private window")
    p.add_argument("--film", type=int, default=400)
    p.add_argument("--checks", action="store_true", help="also check my own screenshots and the reported state around a share")
    p.add_argument("--portal", action="store_true", help="view through the screen-share portal and PipeWire")
    p.add_argument("--browser", action="store_true", help="view as the other side of a call in Chrome")
    p.add_argument("--window", default="", help="share only this window through the portal: an app id, or probe-plain for an ordinary one")
    p.add_argument("--called", default="", help="the viewer's process name, as a real recorder's")
    a = p.parse_args()
    out = Path(a.out)
    out.mkdir(parents=True, exist_ok=True)
    wl = os.environ["WAYLAND_DISPLAY"]
    if a.called:
        Path("/proc/self/comm").write_text(a.called)
    if a.portal or a.window or a.browser:
        PortalViewer.window = a.window
        if subprocess.run(["pgrep", "-x", "pipewire"], capture_output=True).returncode:
            start_portal()
            if a.browser:
                subprocess.run(["sh", "-c", FRONT])
            before = state("share_said")
            restart_shell()
            wait_for(lambda: state("share_said") not in ("", before), 30)
            time.sleep(1)
        Watch.kind = BrowserViewer if a.browser else PortalViewer
    desk = Desk()
    if not desk.open_chat():
        raise SystemExit("the private window did not open")
    if a.window == PLAIN:
        tty(PLAIN, "204020")
        wait_for(lambda: any(w.get("class") == PLAIN and w.get("mapped") for w in windows()))
    time.sleep(1.5)
    report = {"transitions": [], "fresh": 0}
    watch = Watch(wl, out, a.film)
    if a.checks:
        report["checks"] = checks(watch, a.called)
    if a.browser:
        report["checks"] = {"the call shows an ordinary window": ordinary_seen(wl, out)}
    for i in range(a.fresh):
        watch.label = f"first frame {i}"
        watch.start()
        time.sleep(0.35 if i % 2 else 0.8)
        watch.stop()
        report["fresh"] += 1
        time.sleep(0.2)
    watch.label = "first frame"
    watch.start()
    others = [Watch(wl, out, 0) for _ in range(a.viewers - 1)]
    for o in others:
        o.start()
    time.sleep(0.4)
    counts = [int(c) for c in a.counts.split(",")]
    for still, count in zip((float(s) for s in a.stills.split(",")), counts):
        for _ in range(count):
            for action in a.actions.split(","):
                for w in [watch, *others]:
                    w.label = f"still {still:g}s then {action}"
                time.sleep(still)
                before = len(watch.frames)
                desk.do(action)
                time.sleep(0.25)
                seen = watch.frames[before:]
                report["transitions"].append({"still": still, "action": action, "frames": len(seen), "leaks": sum(f["leak"] for f in seen)})
    for w in [watch, *others]:
        w.stop()
    desk.close_chat()
    report["frames"] = sum(len(w.frames) for w in [watch, *others])
    report["leaks"] = [f for w in [watch, *others] for f in w.frames if f["leak"]]
    (out / "report.json").write_text(json.dumps(report))
    print(json.dumps({"transitions": len(report["transitions"]), "fresh": report["fresh"], "frames": report["frames"], "leaks": len(report["leaks"]), "error": next((f["error"] for f in report["leaks"] if "error" in f), ""), "fringe": max((f.get("private", 0) for w in [watch, *others] for f in w.frames), default=0), "checks": report.get("checks", {})}))
    (out / "done").write_text("1")


if __name__ == "__main__":
    main()
