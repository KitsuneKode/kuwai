"""A short film of a private desktop, for the person to see what an agent did there.

It ends by itself after a minute, when the permission does, and the moment the person takes the desktop over: what they
do there is theirs. The picture is drawn at a steady pace, and a slow frame is shown longer, so time runs true.
"""
import os
import secrets
import subprocess
import threading
import time

FPS = 8
LONGEST_S = 60
MOST_BYTES = 24 * 1024 * 1024
FFMPEG = "/usr/bin/ffmpeg"


class Film:
    def __init__(self, env, folder, capture, interrupted):
        self.env = env
        self.folder = folder
        self.capture = capture
        self.interrupted = interrupted
        self.thread = None
        self.lock = threading.Lock()

    def answer(self, req):
        with self.lock:
            return self._end() if req.get("stop") else self._begin(req)

    def _begin(self, req):
        if self.thread and self.thread.is_alive():
            return {"ok": False, "code": "filming", "message": "a film is being made"}
        if not os.access(FFMPEG, os.X_OK):
            return {"ok": False, "code": "no_recorder", "message": "ffmpeg isn't installed"}
        self.name = f".film-{secrets.token_hex(6)}.mp4"
        self.over, self.frames, self.why = threading.Event(), 0, "stopped"
        self.thread = threading.Thread(target=self._film, args=(req,), daemon=True)
        self.thread.start()
        return {"ok": True, "filming": True}

    def _end(self):
        if not self.thread:
            return {"ok": False, "code": "not_filming", "message": "no film was started"}
        self.over.set()
        self.thread.join(15)
        self.thread = None
        path = os.path.join(self.folder, self.name)
        if not self.frames or not os.path.isfile(path) or not os.path.getsize(path):
            return {"ok": False, "code": "capture_failed", "message": "the film is empty"}
        return {"ok": True, "film": self.name, "seconds": round(self.frames / FPS, 1), "ended": self.why}

    def _film(self, req):
        path = os.path.join(self.folder, self.name)
        maker = subprocess.Popen([FFMPEG, "-loglevel", "error", "-y", "-f", "image2pipe", "-framerate", str(FPS), "-c:v", "ppm", "-i", "-", "-c:v", "libx264", "-preset", "veryfast",
                                  "-crf", "27", "-pix_fmt", "yuv420p", "-vf", "pad=ceil(iw/2)*2:ceil(ih/2)*2", "-movflags", "+faststart", "-fs", str(MOST_BYTES), path],
                                 env=self.env, stdin=subprocess.PIPE, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        began = time.monotonic()
        try:
            while not self.over.is_set():
                if self.interrupted(req):
                    self.why = "the person took over, or the permission ended"
                    break
                if self.frames >= LONGEST_S * FPS:
                    self.why = f"{LONGEST_S} seconds is the longest"
                    break
                picture = self.capture()
                if not picture or self.interrupted(req):
                    continue
                due = max(self.frames + 1, int((time.monotonic() - began) * FPS) + 1)
                for _ in range(min(due, LONGEST_S * FPS) - self.frames):
                    maker.stdin.write(picture)
                    self.frames += 1
                self.over.wait(max(0, began + self.frames / FPS - time.monotonic()))
        except OSError:
            self.why = "the film got too long"
        finally:
            try:
                maker.stdin.close()
            except OSError:
                pass
            try:
                maker.wait(12)
            except subprocess.TimeoutExpired:
                maker.kill()
                maker.wait()
