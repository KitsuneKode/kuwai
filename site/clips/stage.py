"""A test desktop dressed for a clip: its windows, its pretend agent and player, its camera and its pointer."""
import json
import os
import secrets
import shutil
import socket
import subprocess
import sys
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


class Stage:
    def __init__(self, width, height, scale=1.5, share_privacy=False):
        self.id = "f" + secrets.token_hex(2)
        self.w, self.h, self.scale = round(width / scale), round(height / scale), scale
        self.at = (self.w * 0.5, self.h * 0.86)
        self.captions, self.start = [], None
        self.open(f"{width}x{height}@60:{scale}")
        self.run = Path(f"/run/user/{os.getuid()}/ksb/{self.id}")
        self.home = Path(f"{self.run}.d/home")
        self.lua(f'kuwai.feature("screenshare_privacy", {str(share_privacy).lower()})')
        self.ipc("test", "quiet", "on")
        self.free_fonts()
        self.jail("python3", HERE / "hand.py", "/run/k/hand.sock", "/run/k/wayland-1")
        self.until("the hand", lambda: (self.run / "hand.sock").exists())
        line = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        line.connect(str(self.run / "hand.sock"))
        self.hand = line.makefile("rw")

    here = HERE

    def open(self, monitor, patience=300):
        """Three sandboxes run at most on a machine; wait for a place."""
        end = time.monotonic() + patience
        while True:
            reply = self.cli("start", "--worktree", ROOT, "--id", self.id, "--film", "--monitors", monitor,
                             "--ttl", "10m", "--hard-ttl", "20m", timeout=90, check=False)
            if reply.get("ok"):
                return
            if (reply.get("error") or {}).get("code") != "too_many_sandboxes" or time.monotonic() > end:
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
        end = time.monotonic() + seconds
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

    def only_apps(self, *keep):
        """The launcher lists sample apps, not what this machine has installed."""
        mine = self.home / ".local/share/applications"
        mine.mkdir(parents=True, exist_ok=True)
        for entry in Path("/usr/share/applications").rglob("*.desktop"):
            if entry.stem not in keep:
                name = str(entry.relative_to("/usr/share/applications")).replace("/", "-")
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
            time.sleep(each)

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
        time.sleep(0.07)
        self.order(do="release")

    def hold(self, seconds):
        self.order(do="press")
        time.sleep(seconds)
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
        self.jail("python3", HERE / "film.py", "/run/k/take.mkv", "/run/k/cut", "/run/k/wayland-1")
        started = self.run / "cut.started"
        self.until("the camera", started.exists)
        time.sleep(0.05)
        self.start = json.loads(started.read_text())["monotonic"]

    def hold_until(self, seconds):
        time.sleep(max(0, self.start + seconds - time.monotonic()))

    def say(self, words):
        self.captions.append([round(time.monotonic() - self.start, 3), words])

    def cut(self, into):
        end = round(time.monotonic() - self.start, 3)
        (self.run / "cut").touch()
        done = self.run / "cut.done"
        self.until("the film", done.exists, 60)
        report = json.loads(done.read_text())
        if "error" in report:
            raise StageError(report["error"])
        shutil.move(self.run / "take.mkv", into)
        return dict(report, captions=self.captions, end=end)
