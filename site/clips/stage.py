"""A test desktop dressed for a clip: its windows, its pretend agent and player, its camera and its pointer."""
import datetime
import json
import os
import secrets
import shutil
import socket
import struct
import subprocess
import sys
import tempfile
import threading
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "lib"))
from kuwai_sandbox_session import ctl_request

CLI = ROOT / "bin/kuwai-sandbox-session"
HERE = Path(__file__).resolve().parent
WALLS = Path(os.environ.get("KUWAI_CLIP_WALLS", "/var/tmp/kw-site/wall"))
OUT = "HEADLESS-1"


class StageError(RuntimeError):
    pass


HOME_NETWORK = "192.168.77.20", "192.168.77.30"


class Clock:
    """The desktop's own time. It starts at an hour of your choice and can run slower than ours, so every frame gets drawn."""
    PAGE = struct.Struct("<IIqqq")

    def __init__(self, hour=None, day=0):
        self.slow, self.turn, self.page = 1, 0, None
        self.start = self.at = time.monotonic_ns()
        self.wall = time.time_ns() - self.at
        self.day = datetime.datetime(2027, 1, 12) + datetime.timedelta(days=day)
        if hour:
            self.set(hour)

    def wall_at(self, hour):
        hours, minutes, seconds = map(float, hour.split(":"))
        return int(self.day.timestamp()) * 10 ** 9 + round((hours * 3600 + minutes * 60 + seconds) * 1e9) - self.now_ns()

    def set(self, hour):
        self.wall = self.wall_at(hour)
        if self.page:
            self.write()

    def until(self, hour):
        """Seconds of the desktop's own time until this hour."""
        return (self.wall_at(hour) - self.wall) / 1e9

    def make(self, folder):
        subprocess.run(["gcc", "-O2", "-shared", "-fPIC", "-o", folder / "clock.so", HERE / "slow.c", "-ldl"], check=True)
        self.page = folder / "clock"
        self.write()

    def write(self):
        with open(self.page, "r+b" if self.page.exists() else "wb") as page:
            for step in (1, 2):
                page.seek(0)
                page.write(self.PAGE.pack(self.turn + step, self.slow, self.start, self.at, self.wall))
                page.flush()
            self.turn += 2

    def now_ns(self):
        return self.at + (time.monotonic_ns() - self.start) // self.slow

    def turn_to(self, hour):
        """Lets a minute pass for every program at once and leaves the clock at this hour, so a timer set for the next minute starts anew."""
        self.at += 61 * 10 ** 9
        self.set(hour)

    def pace(self, slow):
        self.at, self.start = self.now_ns(), time.monotonic_ns()
        self.slow = slow
        if self.page:
            self.write()


class Stage:
    def __init__(self, width, height, scale=1.5, share_privacy=False, bare=True, hour=None, day=0, slow=1, sound=False):
        self.clock, self.slow = Clock(hour, day), slow
        self.slowed = bool(hour) or slow > 1
        self.id = "f" + secrets.token_hex(2)
        self.w, self.h, self.scale = round(width / scale), round(height / scale), scale
        self.film = width, height
        self.at = (self.w * 0.5, self.h * 0.86)
        self.cases, self.sound = [], sound
        self.captions, self.marks, self.start, self.take = [], {}, None, None
        self.open(f"{width}x{height}@60:{scale}")
        self.run = Path(f"/run/user/{os.getuid()}/ksb/{self.id}")
        self.home = Path(f"{self.run}.d/home")
        self.lua(f'kuwai.feature("screenshare_privacy", {str(share_privacy).lower()})')
        if share_privacy and bare:
            self.lua('hl.window_rule({ name = "film-window", match = { class = ".*" }, no_screen_share = false })')
            self.lua('hl.layer_rule({ name = "film-layer", match = { namespace = ".*" }, no_screen_share = false })')
        self.ipc("test", "quiet", "on")
        self.free_fonts()
        self.jail("python3", HERE / "hand.py", "/run/k/hand.sock", "/run/k/wayland-1")
        self.until("the hand", lambda: (self.run / "hand.sock").exists())
        line = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        line.connect(str(self.run / "hand.sock"))
        self.hand = line.makefile("rw")

    here = HERE

    def now(self):
        return self.clock.now_ns() / 1e9

    def wait(self, seconds):
        time.sleep(max(0, seconds) * self.clock.slow)

    def open(self, monitor, patience=300):
        """Three sandboxes run at most on a machine; wait for a place."""
        end = time.monotonic() + patience
        parts = Path(tempfile.mkdtemp(prefix="kuwai-clock-")) if self.slowed else None
        if parts:
            self.clock.make(parts)
        while True:
            threading.Thread(target=self.only_apps, daemon=True).start()
            if self.sound:
                threading.Thread(target=self.speakers, daemon=True).start()
            reply = self.cli("start", "--worktree", ROOT, "--id", self.id, "--film", "--monitors", monitor, *(["--slow", parts] if parts else []),
                             "--ttl", "20m", "--hard-ttl", "40m", timeout=90, check=False)
            if reply.get("ok"):
                if parts:
                    self.clock.page = Path(f"/run/user/{os.getuid()}/ksb/{self.id}/clock")
                    shutil.rmtree(parts)
                return
            if (reply.get("error") or {}).get("code") not in ("too_many_sandboxes", "shell_failed_to_load") or time.monotonic() > end:
                raise StageError(f"start: {reply.get('error')}")
            time.sleep(3)

    def __enter__(self):
        return self

    def __exit__(self, *_):
        subprocess.run([sys.executable, CLI, "stop", self.id], capture_output=True, timeout=30)

    def cli(self, *args, timeout=20, check=True):
        got = subprocess.run([sys.executable, CLI, *map(str, args)], capture_output=True, text=True, timeout=timeout)
        try:
            reply = json.loads(got.stdout.strip().splitlines()[-1])
        except (ValueError, IndexError) as exc:
            raise StageError(f"{args[0]}: {got.stderr[-300:]}") from exc
        if check and not reply.get("ok"):
            raise StageError(f"{' '.join(map(str, args))}: {reply.get('error')}")
        return reply

    def jail(self, *command, window=False):
        self.cli("launch", self.id, "--timeout", "8" if window else "0.2", "--", *command, check=window)

    def ipc(self, target, fn, *args):
        return self.ask(op="ipc", target=target, fn=fn, args=[str(a) for a in args]).get("out", "")

    def ask(self, **what):
        reply = ctl_request(self.run / "ctl.sock", what)
        if not reply.get("ok"):
            raise StageError(f"{what}: {reply.get('message')}")
        return reply

    def lua(self, code):
        self.jail("hyprctl", "eval", code)

    def until(self, what, ready, seconds=8):
        end = time.monotonic() + seconds * self.clock.slow
        while time.monotonic() < end:
            got = ready()
            if got:
                return got
            time.sleep(0.05)
        raise StageError(f"waited {seconds} s for {what}")

    def free_fonts(self):
        """The fonts a new install has. Apple's may be on this machine, and a film may not use them."""
        rules = self.home / ".config/fontconfig/fonts.conf"
        rules.parent.mkdir(parents=True, exist_ok=True)
        no = "".join(f'<pattern><patelt name="family"><string>{f}</string></patelt></pattern>' for f in self.apple())
        rules.write_text(f'<?xml version="1.0"?>\n<!DOCTYPE fontconfig SYSTEM "fonts.dtd">\n<fontconfig><selectfont><rejectfont>{no}'
                         "</rejectfont></selectfont></fontconfig>\n")
        for key, font in (("fontProfile", "geist"), ("clockFont", "geist"), ("monoFont", "geist-mono")):
            self.jail(ROOT / "bin/kuwai", "set", key, font)

    @staticmethod
    def apple():
        got = subprocess.run(["fc-list", ":", "family"], capture_output=True, text=True, check=True).stdout
        return sorted({name.strip() for row in got.splitlines() for name in row.split(",") if name.strip().startswith(("SF ", "New York", "Apple"))})

    def wallpaper(self, name):
        shutil.copy(WALLS / name, self.home / name)
        self.jail("awww-daemon", "--format", "xrgb")
        time.sleep(0.6)
        self.jail(ROOT / "bin/kuwai", "wall", "set", f"/home/sbx/{name}")

    def window(self, kind, words="", app="clip", title="", size=15):
        page = self.home / f"{app}-{kind}.txt"
        page.write_text(words)
        self.jail("kitty", "--class", app, "--title", title or app, "-o", f"font_size={size}", "-o", "window_padding_width=22",
                  "-o", "font_family=Geist Mono", "-o", "background_opacity=0.82", "-o", "background=#0d0d0f", "-o", "cursor_blink_interval=0",
                  "-o", "confirm_os_window_close=0", "python3", HERE / "pane.py", kind, f"/home/sbx/{page.name}", window=True)

    def shell(self, folder):
        """A real bash prompt with kuwai on its path."""
        self.jail("sh", "-c", f"mkdir -p {folder}", window=False)
        rc = self.home / "clip.bash"
        rc.write_text(f"PATH={ROOT}/bin:$PATH\nPS1='\\[\\e[1m\\]web\\[\\e[0m\\] $ '\ncd {folder}\n")
        self.jail("kitty", "--class", "clip", "--title", "terminal", "-o", "font_size=15", "-o", "window_padding_width=22",
                  "-o", "font_family=Geist Mono", "-o", "cursor_blink_interval=0", "-o", "confirm_os_window_close=0",
                  "bash", "--rcfile", "/home/sbx/clip.bash", window=True)

    def cover(self, name):
        subprocess.run(["magick", WALLS / name, "-gravity", "center", "-crop", "1:1", "-resize", "600x600", self.home / "cover.jpg"], check=True)

    def any_password(self):
        """The sandbox has no accounts. Its own /etc asks for a password and takes whatever is typed; nothing else here is staged."""
        stack = "auth optional pam_unix.so nodelay\nauth sufficient pam_permit.so\naccount required pam_permit.so\n"
        (self.home / "pam").write_text(stack)
        self.jail("sh", "-c", "mkdir -p /etc/pam.d; for n in kuwai-lock login system-auth hyprlock su other; do cp /home/sbx/pam /etc/pam.d/$n; done")

    def sample_screen(self, percent):
        """A test desktop has no monitor to dim, so its brightness service answers with a sample level."""
        found = self.until("the brightness service", lambda: list(self.run.glob("waybar-brightness-*")))[0]
        address = found / "control.sock"
        address.unlink(missing_ok=True)
        server = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        server.bind(str(address))
        server.listen(8)
        level = {"value": percent, "pending": percent, "bus": 1, "error": ""}
        said = json.dumps({"ok": True, "focused": OUT, "view": "focused", "outputs": {OUT: level}, "subscribers": 0}) + "\n"

        def answer():
            while True:
                peer, _ = server.accept()
                with peer:
                    peer.recv(8192)
                    peer.sendall(said.encode())

        threading.Thread(target=answer, daemon=True).start()

    def stand_in(self, pattern, script):
        """One of kuwai's Python helpers answers with made-up news instead of this computer's own."""
        self.cases.append(f"{pattern}) {script};;")
        shim = Path(f"{self.run}.d/shims/python3")
        part = shim.with_suffix(".new")
        part.write_text("#!/bin/sh\ncase \"$*\" in " + " ".join(self.cases) + ' esac; exec /usr/bin/python3 "$@"\n')
        part.chmod(0o755)
        part.rename(shim)

    def sample_news(self):
        for helper in ("update", "slow"):
            self.stand_in(f"*/kuwai-{helper}*", f'shift; exec /usr/bin/python3 {HERE}/pretend.py {ROOT}/bin {helper} "$@"')

        self.stand_in("*/kuwai-system*", """echo '{"drifted": []}'""")

    def speakers(self, patience=20):
        """A loudspeaker that goes nowhere, on a sound server of the sandbox's own."""
        place = Path(f"/run/user/{os.getuid()}/ksb/{self.id}")
        end = time.monotonic() + patience
        while not place.exists() and time.monotonic() < end:
            time.sleep(0.01)
        room = Path(f"{place}.d/home/sound.conf")
        room.parent.mkdir(parents=True, exist_ok=True)
        parts = ("protocol-native", "client-node", "adapter", "metadata", "link-factory", "access")
        room.write_text("context.properties = { core.daemon = true core.name = pipewire-0 }\n"
                        "context.spa-libs = { audio.convert.* = audioconvert/libspa-audioconvert support.* = support/libspa-support }\n"
                        "context.modules = [ " + " ".join(f"{{ name = libpipewire-module-{part} }}" for part in parts) + " ]\n"
                        "context.objects = [ { factory = metadata args = { metadata.name = default metadata.values = [ "
                        '{ key = default.audio.sink type = "Spa:String:JSON" value = { "name": "speakers" } } ] } } '
                        '{ factory = adapter args = { factory.name = support.null-audio-sink node.name = speakers node.description = "Speakers" '
                        "media.class = Audio/Sink audio.position = [ FL FR ] object.linger = true } } ]\n")
        subprocess.run(["setpriv", "--pdeathsig", "TERM", "pipewire", "-c", room], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                       env={"PATH": "/usr/bin", "XDG_RUNTIME_DIR": str(place), "PIPEWIRE_RUNTIME_DIR": str(place)})

    def home_network(self):
        """Sending to the phone happens on a made-up network inside the sandbox's closed one, and there's a phone on it that kuwai has met."""
        real = max((d for d in Path("/sys/class/net").iterdir() if (d / "device").exists()), key=lambda d: (d / "wireless").exists()).name
        link = json.dumps([{"ifname": real, "addr_info": [{"local": HOME_NETWORK[0], "prefixlen": 24}]}])
        shims = Path(f"{self.run}.d/shims")
        join = "; ".join(["ip link set lo up", *(f"ip address add {address}/24 dev lo" for address in HOME_NETWORK)])
        self.stand_in("*\" phone\"", f'exec unshare -Urn sh -c \'export PATH=/usr/bin OPENSSL_CONF=/home/sbx/openssl.cnf; {join}; python3 {HERE}/handset.py /home/sbx/phone {HOME_NETWORK[1]} >/home/sbx/phone.log 2>&1 & '
                      'sleep 0.3; export PATH=/run/sbx-bin:/usr/bin; exec /usr/bin/python3 "$@"\' sh "$@"')
        scripts = {
            "ip": f"case \"$*\" in *address*) echo '{link}';; *) exec /usr/bin/ip \"$@\";; esac",
            "nmcli": 'case "$*" in *GENERAL.CON-UUID*) printf "00000000-0000-4000-8000-000000000001\\nHome\\n";; *) exec /usr/bin/nmcli "$@";; esac',
        }
        (self.home / "openssl.cnf").write_text("[req]\ndistinguished_name = who\n[who]\n")
        for name, script in scripts.items():
            (shims / name).write_text(f"#!/bin/sh\n{script}\n")
            (shims / name).chmod(0o755)

    def only_apps(self, *keep, patience=20):
        """The launcher lists sample apps, not what this machine has installed. It reads them once, as it starts."""
        home = Path(f"/run/user/{os.getuid()}/ksb/{self.id}.d/home")
        end = time.monotonic() + patience
        while not (home / ".config").exists() and time.monotonic() < end:
            time.sleep(0.01)
        mine = home / ".local/share/applications"
        mine.mkdir(parents=True, exist_ok=True)
        for entry in Path("/usr/share/applications").rglob("*.desktop"):
            name = str(entry.relative_to("/usr/share/applications")).replace("/", "-")
            if entry.stem in keep:
                (mine / name).unlink(missing_ok=True)
            else:
                (mine / name).write_text("[Desktop Entry]\nType=Application\nName=Hidden\nExec=true\nNoDisplay=true\n")

    def report(self, target, fn):
        return json.loads(self.ipc(target, fn) or "{}")

    def feed(self, *agents):
        self.ipc("test", "feed", json.dumps({"agents": [dict({"brand": a["agent"], "tab_title": a["title"]}, **a) for a in agents]}))

    def key(self, chord):
        self.ask(op="input", kind="key", chord=chord)

    def text(self, words, each=0.055):
        for letter in words:
            self.ask(op="input", kind="text", text=letter)
            self.wait(each)

    def order(self, **what):
        self.hand.write(json.dumps(what) + "\n")
        self.hand.flush()
        if self.hand.readline() != "ok\n":
            raise StageError("the hand let go")

    def glide(self, x, y, ms=520):
        self.order(do="glide", **{"from": self.at}, to=(x, y), ms=ms, w=self.w, h=self.h)
        self.at = (x, y)

    def click(self):
        self.order(do="press")
        self.wait(0.07)
        self.order(do="release")

    def hold(self, seconds):
        self.order(do="press")
        self.wait(seconds)
        self.order(do="release")

    def island(self):
        return json.loads(self.ipc(f"islandbar-{OUT}", "dump"))

    def spot(self, from_right, down):
        """A point in the open panel. It is always centred, so its right edge and the screen's top place everything."""
        x, _, wide, _ = self.island()["frameBox"]
        left = (self.w - min(self.w, 1120)) / 2
        return left + x + wide - from_right, down

    def capsule(self, name):
        def out():
            found = [p["box"] for p in self.island()["pills"] if p["name"] == name and p["out"] and p["box"]]
            return found and found[0]
        x, y, wide, tall = self.until(f"the {name} capsule", out)
        return (self.w - min(self.w, 1120)) / 2 + x + wide / 2, y + tall / 2

    def roll(self):
        """Slows the desktop to what the camera can follow, then films it straight to a file outside."""
        if self.slow != self.clock.slow:
            self.clock.pace(self.slow)
        os.mkfifo(self.run / "reel")
        self.reel = subprocess.Popen(
            ["nice", "-n", "5", "ffmpeg", "-v", "error", "-y", "-f", "rawvideo", "-pix_fmt", "bgr0", "-s", f"{self.film[0]}x{self.film[1]}",
             "-r", "60", "-i", self.run / "reel", "-c:v", "libx264", "-preset", "ultrafast", "-crf", "6", "-pix_fmt", "yuv444p",
             "-color_range", "pc", self.take], stdin=subprocess.DEVNULL)
        self.jail("python3", HERE / "film.py", "/run/k/reel", "/run/k/cut", "/run/k/wayland-1")
        started = self.run / "cut.started"
        self.until("the camera", started.exists)
        self.wait(0.05)
        self.start = json.loads(started.read_text())["monotonic"]

    def seen(self):
        return self.now() - self.start

    def hold_until(self, seconds):
        self.wait(self.start + seconds - self.now())

    def mark(self, name):
        if self.start:
            self.marks[name] = round(self.seen(), 3)

    def say(self, words):
        self.captions.append([round(self.seen(), 3), words])

    def cut(self):
        end = round(self.seen(), 3)
        (self.run / "cut").touch()
        done = self.run / "cut.done"
        self.until("the film", done.exists, 60)
        report = json.loads(done.read_text())
        self.reel.wait(60)
        if "error" in report:
            raise StageError(report["error"])
        return dict(report, captions=self.captions, marks=self.marks, end=end)
