"""Kuu's optional acoustic front end. All timing in the segmenter uses 10 ms frames."""
import asyncio
import ctypes
import hashlib
import os
from collections import deque
from pathlib import Path
import shlex
import subprocess
import tempfile
import wave

FRAME = 320
QUIET = bytes(FRAME)
PIPE = ("--raw", "--rate=16000", "--channels=1", "--format=s16", "--latency=10ms", "-")


def build_audio(cache=None):
    """The echo canceller, compiled once per version of its source and kept in the owner's cache."""
    source = Path(__file__).with_name("kuu_audio.cpp")
    cache = cache or Path(os.environ.get("XDG_CACHE_HOME") or Path.home() / ".cache") / "kuwai/kuu"
    kept = cache / f"audio-{hashlib.sha256(source.read_bytes()).hexdigest()[:16]}.so"
    if kept.is_file():
        try:
            return ctypes.CDLL(str(kept))
        except OSError:
            kept.unlink()
    flags = subprocess.check_output(["pkg-config", "--cflags", "--libs", "webrtc-audio-processing-2"],
                                    text=True, timeout=10)
    cache.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=cache) as folder:
        target = Path(folder) / "audio.so"
        subprocess.run(["g++", "-std=c++17", "-O2", "-shared", "-fPIC", str(source),
                        "-o", str(target), *shlex.split(flags)], check=True, timeout=60)
        target.replace(kept)
    return ctypes.CDLL(str(kept))


class Processor:
    def __init__(self, lib):
        self.lib = lib
        lib.kuu_open.restype = ctypes.c_void_p
        lib.kuu_close.argtypes = [ctypes.c_void_p]
        lib.kuu_close.restype = None
        lib.kuu_process.argtypes = [ctypes.c_void_p, ctypes.c_char_p, ctypes.c_char_p, ctypes.c_void_p]
        self.out = ctypes.create_string_buffer(FRAME)
        self.tail = 0
        self.handle = lib.kuu_open()
        if not self.handle:
            raise OSError("Audio processor unavailable")

    def frame(self, mic, render):
        if not self.handle or len(mic) != FRAME or len(render) != FRAME:
            raise ValueError("Expected 10 ms mono PCM")
        voice = self.lib.kuu_process(self.handle, mic, render, self.out)
        if voice < 0:
            raise OSError("Audio processing failed")
        self.tail = 26 if render != QUIET else max(0, self.tail - 1)
        return (self.out.raw if self.tail else mic), bool(voice)

    def close(self):
        if self.handle:
            self.lib.kuu_close(self.handle)
            self.handle = None


class Segmenter:
    def __init__(self):
        self.history = deque(maxlen=30)
        self.votes = deque(maxlen=16)
        self.take = None
        self.tail = 0
        self.echo = 0

    def feed(self, pcm, voiced, playing):
        self.echo = 30 if playing else max(0, self.echo - 1)
        if self.take is None:
            self.history.append(pcm)
            self.votes.append(voiced)
            if not voiced or sum(self.votes) < (9 if self.echo else 6):
                return None
            self.take = list(self.history)
            self.history.clear()
            self.votes.clear()
            self.tail = 0
            return "start"
        self.take.append(pcm)
        self.tail = 0 if voiced else self.tail + 1
        if len(self.take) >= 2000:
            self.take = None
            return "overflow"
        if self.tail >= 34:
            pcm = b"".join(self.take)
            self.take = None
            return pcm
        return None


async def child(*cmd, **kwargs):
    return await asyncio.create_subprocess_exec("setpriv", "--pdeathsig", "KILL", "--", *cmd, **kwargs)


async def reap(process):
    if process.returncode is None:
        try:
            process.kill()
        except ProcessLookupError:
            pass
    await process.wait()


async def convert(cmd, data=None, timeout=10):
    proc = await child(*cmd, stdin=asyncio.subprocess.PIPE if data else asyncio.subprocess.DEVNULL,
                       stdout=asyncio.subprocess.PIPE)
    try:
        raw, _ = await asyncio.wait_for(proc.communicate(data), timeout)
        if proc.returncode or not raw:
            raise OSError("Speech conversion failed")
        return raw
    finally:
        await reap(proc)


async def synthesize(text):
    wav = await convert(["espeak-ng", "--stdout", "--", text])
    return await convert(["sox", "-V0", "-t", "wav", "-", "-t", "raw", "-r", "16000",
                          "-c", "1", "-b", "16", "-e", "signed-integer", "-"], wav)


def save_take(path, pcm):
    with wave.open(str(path), "wb") as wav:
        wav.setparams((1, 2, 16000, 0, "NONE", ""))
        wav.writeframes(pcm)


class Conversation:
    def __init__(self, session, runtime, transcribe, allowed, deaf=None):
        self.deaf = deaf or (lambda: False)
        self.session = session
        self.runtime = runtime
        self.transcribe = transcribe
        self.allowed = allowed
        self.segment = Segmenter()
        self.speech = None
        self.decode = None
        self.pending = set()
        self.samples = memoryview(b"")
        self.finished = asyncio.Event()
        self.turn = None

    def start_task(self, coro):
        task = asyncio.create_task(coro)
        self.pending.add(task)
        task.add_done_callback(self.pending.discard)
        return task

    def silence(self):
        if self.speech:
            self.speech.cancel()
            self.speech = None
        self.samples = memoryview(b"")

    def speak(self, text):
        self.silence()
        self.speech = self.start_task(self.prepare(text, self.session.turn))

    async def prepare(self, text, turn):
        try:
            pcm = await synthesize(text)
        except (OSError, TimeoutError):
            self.session.send("error", "Voice unavailable. Continuing with text.")
            return
        if self.speech is asyncio.current_task() and self.session.turn == turn and not self.finished.is_set():
            self.samples = memoryview(pcm)

    def cancel(self):
        if self.decode and self.decode is not asyncio.current_task():
            self.decode.cancel()
        self.turn = None
        self.segment = Segmenter()

    def stop(self):
        self.finished.set()
        self.cancel()
        self.silence()

    def next_frame(self):
        if not self.samples:
            return QUIET
        render = bytes(self.samples[:FRAME]).ljust(FRAME, b"\0")
        self.samples = self.samples[FRAME:]
        return render

    def accept(self, clean, voiced, playing):
        if self.finished.is_set():
            return
        if self.deaf():
            self.cancel()
            return
        event = self.segment.feed(clean, voiced, playing)
        if event == "start":
            if self.decode:
                self.decode.cancel()
            self.turn = self.session.turn + 1
            self.session.start(self.turn)
        elif event == "overflow":
            self.session.send("error", "Speech limit reached. Microphone stopped.")
            self.session.stop()
            self.stop()
        elif isinstance(event, bytes) and self.turn == self.session.turn:
            self.decode = self.start_task(self.recognize(event, self.turn))

    async def recognize(self, pcm, turn):
        try:
            with tempfile.TemporaryDirectory(dir=self.runtime) as folder:
                path = Path(folder) / "take.wav"
                save_take(path, pcm)
                text = await self.transcribe(path)
            if turn != self.session.turn or self.finished.is_set():
                return
            if not self.allowed():
                self.stop()
                return
            if not isinstance(text, str) or not text.strip() or len(text) > 256:
                raise ValueError
            self.session.send("heard", text)
            self.session.transcript(turn, text)
        except (OSError, ValueError, TimeoutError, TypeError, KeyError):
            if self.session.turn == turn and self.session.listening:
                self.session.listening = False
                self.session.send("error", "Couldn't hear that turn.")

    async def guard(self):
        while not self.finished.is_set():
            if not self.allowed():
                self.stop()
                self.session.stop()
                self.session.send("unavailable", "Desktop unavailable. Microphone stopped.")
                return
            await asyncio.sleep(0.1)

    async def pump(self, processor, mic, sink):
        import fcntl
        import termios
        pipe = sink.stdin.get_extra_info("pipe")
        while not self.finished.is_set():
            raw = await asyncio.wait_for(mic.stdout.readexactly(FRAME), 2)
            if self.finished.is_set():
                return
            queued = int.from_bytes(fcntl.ioctl(pipe, termios.FIONREAD, bytes(4)), "little")
            if queued > 3 * FRAME:
                render = QUIET
            else:
                render = self.next_frame()
                sink.stdin.write(render)
                await asyncio.wait_for(sink.stdin.drain(), 0.2)
            clean, voice = processor.frame(raw, render)
            self.accept(clean, voice, render != QUIET or bool(self.samples))

    async def run(self, library):
        import kuwai_kuu as kuu
        if not kuu.available(await self.session.read()) or not self.allowed():
            raise OSError("Desktop unavailable")
        processor = Processor(library)
        tasks, children = [], []
        try:
            sink = await child("pw-cat", "--playback", *PIPE, stdin=asyncio.subprocess.PIPE,
                               stdout=asyncio.subprocess.DEVNULL)
            children.append(sink)
            if not self.allowed():
                raise OSError("Desktop unavailable")
            mic = await child("stdbuf", "-o0", "pw-cat", "--record", *PIPE,
                              stdin=asyncio.subprocess.DEVNULL, stdout=asyncio.subprocess.PIPE, limit=FRAME*8)
            children.append(mic)
            self.session.send("ready", "Microphone on. Speak any time. Type /quit to exit.")
            tasks = [asyncio.create_task(c) for c in (self.pump(processor, mic, sink), self.guard(),
                                                       self.finished.wait())]
            done, _ = await asyncio.wait(tasks, return_when=asyncio.FIRST_COMPLETED)
            for task in done:
                task.result()
        finally:
            self.stop()
            for task in tasks:
                task.cancel()
            for proc in reversed(children):
                if proc.returncode is None:
                    try:
                        proc.kill()
                    except ProcessLookupError:
                        pass
            await asyncio.gather(*tasks, *self.pending, return_exceptions=True)
            for proc in reversed(children):
                if proc.stdout:
                    await proc.stdout.read()
                await proc.wait()
            processor.close()
