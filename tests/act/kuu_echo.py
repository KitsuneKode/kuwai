"""Offline acoustic regression. No audio devices are opened."""
from array import array
import asyncio
from pathlib import Path
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "lib"))
import kuwai_duplex as audio


def mix(lib, reply, user, delay, onset):
    far = array("h", reply)
    near = array("h", user)
    processor = audio.Processor(lib)
    segment = audio.Segmenter()
    for _ in range(150):
        processor.frame(audio.QUIET, audio.QUIET)
    starts, takes = [], []
    cutoff = len(far)
    try:
        for t in range(0, max(len(far), onset + len(near)) + 16000, 160):
            frame = array("h")
            for i in range(t, t + 160):
                echo = i - delay
                sample = far[echo] * 0.42 if 0 <= echo < cutoff else 0
                if 0 <= echo - 317 < cutoff:
                    sample += far[echo - 317] * 0.11
                if 0 <= i - onset < len(near):
                    sample += near[i - onset] * 0.75
                frame.append(max(-32768, min(32767, int(sample))))
            render = far[t:min(cutoff, t+160)].tobytes().ljust(audio.FRAME, b"\0")
            clean, voice = processor.frame(frame.tobytes(), render)
            event = segment.feed(clean, voice, t < cutoff)
            if event == "start":
                cutoff = min(cutoff, t + 160)
                starts.append((t + 160 - onset) / 16)
            elif isinstance(event, bytes):
                takes.append(event)
        return starts, takes
    finally:
        processor.close()


async def replay(output=None):
    lib = audio.build_audio()
    reply = await audio.synthesize("Watching for Firefox. Last target was T three code on the second display.")
    user = await audio.synthesize("Point at Kitty.")
    first = next(i for i, sample in enumerate(array("h", user)) if abs(sample) > 250)
    failures = []
    for lag in (20, 50, 100, 180):
        for onset in (None, 250, 1150, 2250):
            starts, takes = mix(lib, reply, user if onset else b"", lag * 16, (onset or 0) * 16)
            elapsed = [round(t - first / 16, 1) for t in starts]
            ok = (len(takes) == len(elapsed) == 1 and 0 < elapsed[0] <= 250) if onset else not starts
            print(f"echo={lag}ms user={onset}ms detected={elapsed}ms takes={len(takes)} ok={ok}")
            if not ok:
                failures.append((lag, onset))
            if output and lag == 50 and onset == 1150 and takes:
                audio.save_take(output, takes[0])
    if failures:
        raise SystemExit(f"Unexpected detections or misses: {failures}")


if __name__ == "__main__":
    asyncio.run(replay(*sys.argv[1:]))
