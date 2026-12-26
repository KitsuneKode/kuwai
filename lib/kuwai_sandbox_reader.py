"""Orca inside a sandbox, with a voice that writes instead of speaking.

`kuwai-sandbox-session start --reader DIR` shows the sandbox Orca as `tests/reader/fetch.py DIR` unpacked it and
starts it once the shell is up, as a person would with the desktop already running. Orca is run as it is: it talks
to `Voice`, which answers speech-dispatcher's protocol (SSIP) on a private socket and writes one JSON line for each
thing said, and one for each time Orca cut itself short. No sound, no settings, nothing outside the sandbox.
"""
import html
import json
import os
import re
import socket
import threading
import time
from pathlib import Path

ROOT = "/run/orca"
SAID = "said.jsonl"
SOCKET = "voice.sock"
CHARS_A_SECOND = 16.0
START_S = 0.15
SPEAKING_MODULE = "written"
PLAIN = {
    "SET": "200 OK SET",
    "BLOCK": "200 OK BLOCK",
    "PAUSE": "210 OK PAUSED",
    "RESUME": "210 OK RESUMED",
    "HELP": "248 OK HELP SENT",
}
LISTS = {
    "OUTPUT_MODULES": ("250", [SPEAKING_MODULE]),
    "SYNTHESIS_VOICES": ("249", ["written\ten\tnone"]),
    "VOICES": ("249", ["MALE1"]),
}
VALUES = {"OUTPUT_MODULE": SPEAKING_MODULE, "LANGUAGE": "en", "RATE": "0", "PITCH": "0", "VOLUME": "0", "PUNCTUATION": "none", "VOICE_TYPE": "MALE1"}


def plain(text):
    return re.sub(r"\s+", " ", html.unescape(re.sub(r"<[^>]*>", "", text))).strip()


class Voice:
    def __init__(self, folder, clock=time.time):
        self.path = Path(folder) / SAID
        self.socket = str(Path(folder) / SOCKET)
        self.clock = clock
        self.lock = threading.Lock()
        self.number = 0
        self.busy_until = 0.0
        self.path.write_text("", encoding="utf-8")

    def note(self, **line):
        with self.lock:
            with open(self.path, "a", encoding="utf-8") as f:
                f.write(json.dumps({"at": round(self.clock(), 3), **line}, ensure_ascii=False) + "\n")

    def say(self, text, kind="say"):
        self.number += 1
        if text:
            self.busy_until = max(self.clock(), self.busy_until) + START_S + len(text) / CHARS_A_SECOND
            self.note(**{kind: text})
        return self.number

    def hush(self):
        left = self.busy_until - self.clock()
        self.busy_until = 0.0
        if left > 0:
            self.note(cut=round(left, 2))

    def answer(self, line):
        word, _, rest = line.partition(" ")
        word = word.upper()
        if word == "HISTORY":
            return ["245-1", "245 OK CLIENT ID SENT"]
        if word in ("CHAR", "KEY", "SOUND_ICON"):
            n = self.say(rest, word.lower())
            return [f"225-{n}", "225 OK MESSAGE QUEUED"]
        if word in ("STOP", "CANCEL"):
            self.hush()
            return ["210 OK STOPPED"]
        if word == "LIST":
            code, items = LISTS.get(rest.split(" ")[0].upper(), ("250", []))
            return [*(f"{code}-{i}" for i in items), f"{code} OK LIST SENT"]
        if word == "GET":
            return ["251-" + VALUES.get(rest.upper(), "0"), "251 OK GET RETURNED"]
        return [PLAIN.get(word, "200 OK")]

    def talk(self, conn):
        with conn, conn.makefile("rwb") as f:
            def reply(lines):
                f.write("".join(x + "\r\n" for x in lines).encode())
                f.flush()

            while raw := f.readline():
                line = raw.decode("utf-8", "replace").strip()
                if line.upper() == "SPEAK":
                    reply(["230 OK RECEIVING DATA"])
                    text = []
                    while (raw := f.readline()) and raw.rstrip(b"\r\n") != b".":
                        text.append(raw.decode("utf-8", "replace").rstrip("\r\n").removeprefix("."))
                    n = self.say(plain("\n".join(text)))
                    reply([f"225-{n}", "225 OK MESSAGE QUEUED"])
                elif line.upper() == "QUIT":
                    reply(["231 HAPPY HACKING"])
                    return
                elif line:
                    reply(self.answer(line))

    def serve(self):
        srv = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        srv.bind(self.socket)
        srv.listen(8)

        def welcome():
            while True:
                conn, _ = srv.accept()
                threading.Thread(target=self._talk, args=(conn,), daemon=True).start()

        threading.Thread(target=welcome, daemon=True).start()
        return self

    def _talk(self, conn):
        try:
            self.talk(conn)
        except OSError:
            pass


def orca_env(env, root=ROOT):
    usr = Path(root) / "usr"
    site = next((usr / "lib").glob("python3*/site-packages"), usr / "lib")
    return {**env, "PYTHONPATH": str(site), "LD_LIBRARY_PATH": str(usr / "lib"), "GI_TYPELIB_PATH": str(usr / "lib/girepository-1.0"),
            "GSETTINGS_SCHEMA_DIR": str(usr / "share/glib-2.0/schemas"), "GSETTINGS_BACKEND": "memory", "PYTHONDONTWRITEBYTECODE": "1",
            "PATH": f"{usr}/bin:" + env.get("PATH", "/usr/bin"), "SPEECHD_ADDRESS": f"unix_socket:{env['XDG_RUNTIME_DIR']}/{SOCKET}",
            "XDG_SESSION_TYPE": "wayland", "XDG_CURRENT_DESKTOP": "Hyprland", "GDK_BACKEND": "wayland"}


def start(env, spawn, root=ROOT, debug=False, wait_s=25.0):
    folder = Path(env["XDG_RUNTIME_DIR"])
    voice = Voice(folder).serve()
    proc = spawn(["/usr/bin/python3", f"{root}/usr/bin/orca", *(["--debug-file", str(folder / "orca-debug.log")] if debug else [])], orca_env(env, root), folder / "orca.log")
    deadline = time.monotonic() + wait_s
    while time.monotonic() < deadline and proc.poll() is None and not heard(folder):
        time.sleep(0.1)
    return voice, proc


def heard(folder, since=0.0):
    out = []
    try:
        for line in (Path(folder) / SAID).read_text(encoding="utf-8").splitlines():
            one = json.loads(line)
            if one["at"] >= since:
                out.append(one)
    except (OSError, ValueError):
        pass
    return out


def usable(folder):
    base = Path(folder or os.environ.get("KUWAI_READER_DIR") or "/nonexistent")
    return base / "root" if (base / "root/usr/bin/orca").is_file() and (base / "root/usr/share/glib-2.0/schemas/gschemas.compiled").is_file() else None

