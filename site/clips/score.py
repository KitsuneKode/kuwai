"""The film's sound, made from nothing but arithmetic: a warm bed that changes chord on the cuts, and small things you could touch."""
import subprocess

import numpy as np
from scipy.signal import butter, fftconvolve, sosfilt

RATE = 48000
RNG = np.random.default_rng(4)
NOTE = {name: n for n, name in enumerate(("C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B"))}


def pitch(name):
    return 440 * 2 ** ((NOTE[name[:-1]] + 12 * (int(name[-1]) + 1) - 69) / 12)


def clock(seconds):
    return np.arange(int(seconds * RATE)) / RATE


def band(sound, low=None, high=None, order=2):
    if low:
        sound = sosfilt(butter(order, low, "highpass", fs=RATE, output="sos"), sound)
    return sosfilt(butter(order, high, "lowpass", fs=RATE, output="sos"), sound) if high else sound


def swell(seconds, rise, fall):
    t = clock(seconds)
    return np.sin(np.clip(t / rise, 0, 1) * np.pi / 2) ** 2 * np.sin(np.clip((seconds - t) / fall, 0, 1) * np.pi / 2) ** 2


def pad(notes, seconds, bright=900):
    """Four slightly wrong voices to a note, a little apart in the room."""
    t, sides = clock(seconds), [0, 0]
    for n, name in enumerate(notes):
        base = pitch(name)
        for voice in range(4):
            tone = base * 2 ** (RNG.uniform(-5, 5) / 1200)
            turn = 2 * np.pi * tone * t + RNG.uniform(0, 6.28) + 0.6 * np.sin(2 * np.pi * RNG.uniform(0.08, 0.2) * t)
            wave = np.sin(turn) + 0.32 * np.sin(2 * turn) + 0.12 * np.sin(3 * turn) + 0.05 * np.sin(4 * turn)
            place = (0.2, 0.8, 0.4, 0.6)[voice]
            for side, share in ((0, 1 - place), (1, place)):
                sides[side] = sides[side] + wave * share / (1 + 0.25 * n)
    return np.stack([band(s, 60, bright) for s in sides]) * swell(seconds, 1.4, 1.8) * 0.05


def felt(name, loud=1.0, seconds=2.6):
    """A soft hammer on one string."""
    t, base = clock(seconds), pitch(name)
    tone = sum(np.sin(2 * np.pi * base * k * (1 + 0.0004 * k * k) * t) * np.exp(-t * (1.5 + 1.1 * k)) / k ** 1.7 for k in range(1, 7))
    knock = band(RNG.normal(size=t.size), 200, 1400) * np.exp(-t * 90) * 0.25
    return (tone + knock) * np.clip(t / 0.004, 0, 1) * loud * 0.16


def tap(body=210, bite=2600, loud=1.0):
    """A key, a latch, a fingertip: a short body and a shorter edge."""
    t = clock(0.16)
    return loud * (np.sin(2 * np.pi * body * t * (1 - 0.6 * t)) * np.exp(-t * 55) * 0.5 + band(RNG.normal(size=t.size), 900, bite) * np.exp(-t * 190) * 0.35)


def air(seconds, low, high, peak=0.5, loud=1.0):
    """Something light moving past."""
    t = clock(seconds)
    shape = np.where(t < peak * seconds, (t / (peak * seconds)) ** 2, ((seconds - t) / ((1 - peak) * seconds)) ** 2)
    noise, out = RNG.normal(size=t.size), 0
    for k, middle in enumerate(np.geomspace(low, high, 5)):
        near = np.exp(-((t / seconds - (k + 0.5) / 5) * 3.2) ** 2)
        out = out + band(noise, middle * 0.7, middle * 1.4) * near
    return out * shape * loud * 0.5


def thud(tone=62, seconds=0.45, loud=1.0):
    t = clock(seconds)
    return loud * np.sin(2 * np.pi * (tone * t + 22 * (1 - np.exp(-t * 30)) / 30)) * np.exp(-t * 11) * np.clip(t / 0.003, 0, 1) * 0.6


def join(*parts):
    """Sounds laid over one another, each at its own second."""
    room = np.zeros(max(int(at * RATE) + s.size for at, s in parts))
    for at, s in parts:
        room[int(at * RATE):int(at * RATE) + s.size] += s
    return room


def hold():
    t = clock(0.84)
    rise = np.sin(2 * np.pi * (170 * t + 95 * t * t)) * np.sin(np.clip(t / 0.84, 0, 1) * np.pi / 2) ** 2 * 0.13
    return join((0, rise + band(RNG.normal(size=t.size), 300, 900) * 0.02 * t), (0.8, tap(300, 3600, 0.7)), (0.81, felt("A4", 0.6)), (0.89, felt("E5", 0.7)))


def ring(up):
    t = clock(2.2)
    lean = 1 + (0.02 if up else -0.02) * (1 - np.exp(-t * 3))
    tones = sum(np.sin(2 * np.pi * f * lean * t + i) * np.exp(-t * (1.4 + 0.5 * i)) / (1 + i) for i, f in enumerate((523.3, 784, 1174.7, 1568)))
    return tones * np.clip(t / (0.16 if up else 0.02), 0, 1) * 0.09


SOUNDS = {
    "dot": lambda: join((0, tap(420, 3000, 0.45)), (0.01, felt("E5", 0.75)), (0.12, felt("B5", 0.5))),
    "open": lambda: join((0, tap(240, 2600, 0.6)), (0.02, air(0.42, 260, 1500, 0.35, 0.5)), (0.05, thud(74, 0.3, 0.35))),
    "shut": lambda: join((0, air(0.36, 1300, 260, 0.4, 0.4)), (0.24, thud(80, 0.25, 0.3))),
    "hold": hold,
    "key": lambda: tap(RNG.uniform(170, 230), RNG.uniform(2000, 3000), RNG.uniform(0.22, 0.34)),
    "press": lambda: join((0, tap(180, 2400, 0.85)), (0.0, thud(90, 0.2, 0.3))),
    "jump": lambda: join((0, tap(190, 2800, 0.9)), (0.03, air(0.5, 300, 1900, 0.45, 0.5))),
    "no": lambda: join((0, tap(200, 2200, 0.7)), (0.05, felt("E3", 0.9)), (0.17, felt("C3", 1.0))),
    "lift": lambda: join((0, tap(260, 3400, 0.4)), (0.0, air(0.3, 900, 3200, 0.3, 0.4))),
    "carry": lambda: air(0.75, 400, 1600, 0.55, 0.42),
    "drop": lambda: join((0, thud(70, 0.35, 0.6)), (0.0, tap(260, 2600, 0.6))),
    "land": lambda: join((0, air(0.34, 1500, 420, 0.6, 0.45)), (0.3, thud(66, 0.4, 0.6)), (0.3, tap(330, 3000, 0.5)), (0.34, felt("G4", 0.6)), (0.44, felt("D5", 0.65))),
    "throw": lambda: air(0.62, 260, 2200, 0.62, 0.9),
    "frame": lambda: join((0, tap(500, 3600, 0.3)), (0, air(0.3, 600, 1500, 0.4, 0.22))),
    "snap": lambda: join((0, air(0.2, 1400, 500, 0.5, 0.4)), (0.13, thud(56, 0.5, 0.95)), (0.13, tap(230, 3000, 0.9))),
    "lost": lambda: join((0, tap(150, 1500, 0.8)), (0.03, felt("E4", 0.7)), (0.2, felt("B3", 0.8))),
    "back": lambda: join((0, tap(260, 2600, 0.5)), (0.03, felt("B3", 0.6)), (0.16, felt("E4", 0.7)), (0.3, felt("B4", 0.7))),
    "peek": lambda: join((0, tap(620, 3800, 0.3)), (0.02, felt("D5", 0.5)), (0.14, felt("F#5", 0.42))),
    "bloom": lambda: join((0, air(1.3, 240, 3200, 0.45, 0.8)), (0.12, thud(52, 0.9, 0.6)), *((0.18 + n * 0.09, felt(name, 0.62, 3.2)) for n, name in enumerate(("G4", "B4", "D5", "F#5", "A5")))),
    "ringing": lambda: join(*((n * 0.13, felt(name, 0.75, 1.6)) for n, name in enumerate(("E5", "G5", "B5", "G5")))),
    "pick": lambda: join((0, felt("B4", 0.7)), (0.1, felt("E5", 0.8))),
    "rewind": lambda: join((0, air(1.1, 2400, 300, 0.6, 0.55)), *((0.1 + n * 0.32, tap(300 - 40 * n, 2600, 0.5)) for n in range(3))),
    "nine": lambda: join((0, air(0.7, 300, 3600, 0.4, 0.8)), (0.05, thud(58, 0.7, 0.7)), *((0.04 + n * 0.045, felt(name, 0.55, 3.0)) for n, name in enumerate(("D4", "F#4", "A4", "D5", "E5", "F#5", "A5", "D6", "F#6")))),
    "gust": lambda: join((0, air(0.45, 500, 2600, 0.5, 0.8)), (0.42, air(0.5, 2400, 420, 0.4, 0.7))),
    "message": lambda: join((0, felt("B5", 0.4)), (0.11, felt("F#5", 0.45))),
    "wipe": lambda: air(1.0, 1900, 420, 0.5, 0.5),
    "minute": lambda: join((0, tap(520, 3800, 0.55)), (0.03, felt("D3", 0.8, 3.4))),
    "night": lambda: join((0, air(1.1, 1700, 160, 0.42, 0.95)), (0.45, thud(46, 1.0, 0.8))),
    "lock": lambda: join((0, tap(140, 2200, 1.0)), (0.02, thud(52, 0.6, 0.7)), (0.02, ring(False))),
    "unlock": lambda: join((0, tap(300, 3000, 0.5)), (0.05, ring(True)), (0.0, air(1.0, 240, 2600, 0.5, 0.55))),
    "mark": lambda: join((0, felt("D4", 0.8, 3.4)), (0.1, felt("A4", 0.7, 3.4)), (0.22, felt("D5", 0.7, 3.4)), (0.36, felt("F#5", 0.6, 3.4))),
}


def score(seconds, chords, events, out):
    """chords: (second, notes, brightness, melody); events: (second, sound, gain, place from 0 left to 1 right)."""
    room = np.zeros((2, int((seconds + 4) * RATE)))
    wet = np.zeros_like(room)

    def lay(at, sound, gain, place, send):
        start = max(0, int(at * RATE))
        sound = sound[:room.shape[1] - start]
        for side, share in ((0, np.cos(place * np.pi / 2)), (1, np.sin(place * np.pi / 2))):
            room[side, start:start + sound.size] += sound * share * gain
            wet[side, start:start + sound.size] += sound * share * gain * send

    ends = [c[0] for c in chords[1:]] + [seconds + 1.5]
    for (at, notes, bright, melody), end in zip(chords, ends):
        start = max(0, at - 0.5)
        bed = pad(notes, end - start + 1.2, bright)
        begin = int(start * RATE)
        bed = bed[:, :room.shape[1] - begin]
        room[:, begin:begin + bed.shape[1]] += bed * 0.48
        wet[:, begin:begin + bed.shape[1]] += bed * 0.3
        for beat, name in melody:
            if at + beat < end - 0.1:
                lay(at + beat, felt(name, 0.7), 1.0, RNG.uniform(0.35, 0.65), 0.8)
    for at, name, gain, place in events:
        lay(at, SOUNDS[name](), gain * 0.68, place, 0.35)
    tail = clock(2.4)
    for side in (0, 1):
        walls = band(RNG.normal(size=tail.size), 180, 3600) * np.exp(-tail * 3.1) * 0.02
        room[side] += fftconvolve(wet[side], walls)[:room.shape[1]]
    room = room[:, :int(seconds * RATE)]
    fade = np.ones(room.shape[1])
    fade[-int(1.3 * RATE):] = np.cos(np.linspace(0, np.pi / 2, int(1.3 * RATE))) ** 2
    room *= fade * 0.6 / np.abs(room * fade).max()
    raw = out.with_suffix(".f32")
    raw.write_bytes(room.T.astype("<f4").tobytes())
    try:
        level(raw, out)
    finally:
        raw.unlink()


def level(raw, out, target=-16.0, ceiling=-2.8):
    """Measures the whole film once and turns it up to the target; a limiter keeps the few peaks under the ceiling."""
    source = ["-f", "f32le", "-ar", str(RATE), "-ac", "2", "-i", raw]
    gain = 0.0
    for _ in range(3):
        chain = f"volume={gain}dB,alimiter=level=0:limit={10 ** (ceiling / 20):.4f}:attack=2:release=60"
        got = subprocess.run(["ffmpeg", "-hide_banner", *source, "-af", f"{chain},ebur128=peak=true", "-f", "null", "-"], capture_output=True, text=True, check=True)
        gain += target - float(got.stderr.rsplit("I:", 1)[1].split("LUFS")[0])
    subprocess.run(["ffmpeg", "-v", "error", "-y", *source, "-af", chain, "-c:a", "pcm_s24le", out], check=True)
