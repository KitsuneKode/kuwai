"""Does a spoken phrase reach the same action as the typed one?

python tests/act/kuu_speech.py [--every N] [--voices en-us,en-gb] [--noise 0.0] [--out FILE.json]

Every phrase of the benchmark is spoken by espeak-ng to a file, recognised by the owner's own speech
engine and read by the same rules as typed words. Nothing touches a microphone, a speaker or the
owner's dictation: the engine is a second copy in a private runtime folder, loaded once and ended here.
espeak-ng is a robot voice, so this shows the path works; it says little about a person's accent."""
import argparse
from array import array
import asyncio
from collections import Counter
import json
import os
from pathlib import Path
import random
import runpy
import statistics
import subprocess
import tempfile
import time
import tomllib

ROOT = Path(__file__).resolve().parents[2]
held = runpy.run_path(str(ROOT / "tests/act/kuu/heldout.py"))
intent = held["intent"]
import kuwai_duplex as audio


def meaning(text, world):
    got = intent.read(text, world)
    return got.kind, held["steps"](got)


def verdict(typed, heard):
    if heard == typed:
        return "same"
    return "wrong" if heard[1] else "missed"


async def speak(text, path, voice, noise):
    wav = await audio.convert(["espeak-ng", "-v", voice, "-s", "155", "--stdout", "--", text])
    pcm = await audio.convert(["sox", "-V0", "-t", "wav", "-", "-t", "raw", "-r", "16000", "-c", "1", "-b", "16", "-e", "signed-integer", "-"], wav)
    voiced = array("h", bytes(6400) + pcm + bytes(12800))
    if noise:
        dice = random.Random(text)
        voiced = array("h", (max(-32768, min(32767, round(v + dice.gauss(0, noise * 32767)))) for v in voiced))
    audio.save_take(path, voiced.tobytes())


async def listen(path, engine, env, limit=20):
    started = time.monotonic()
    proc = await asyncio.create_subprocess_exec("setpriv", "--pdeathsig", "KILL", "--", "voxtype", "transcribe", "--engine", engine,
                                                "--json", str(path), env=env, stdout=asyncio.subprocess.PIPE, stderr=asyncio.subprocess.DEVNULL)
    raw, _ = await asyncio.wait_for(proc.communicate(), limit)
    return json.loads(raw)["text"], round((time.monotonic() - started) * 1000)


async def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--every", type=int, default=1)
    ap.add_argument("--voices", default="en-us,en-gb")
    ap.add_argument("--noise", type=float, default=0)
    ap.add_argument("--out")
    args = ap.parse_args()
    owner = tomllib.loads((Path.home() / ".config/voxtype/config.toml").read_text())
    engine = owner["engine"]
    voices = args.voices.split(",")
    phrases = list(dict.fromkeys(r["say"] for r in json.loads((ROOT / "tests/act/kuu/corpus.json").read_text())["phrases"]))[::args.every]
    world, rows = held["world"](), []
    with tempfile.TemporaryDirectory() as td:
        home = Path(td)
        conf = home / ".config/voxtype/config.toml"
        conf.parent.mkdir(parents=True)
        model = owner[engine] | {"streaming": False}
        conf.write_text(f'engine = "{engine}"\n[{engine}]\n' + "".join(f"{k} = {json.dumps(v)}\n" for k, v in model.items()))
        env = dict(HOME=td, XDG_RUNTIME_DIR=td, PATH=os.environ["PATH"], PIPEWIRE_RUNTIME_DIR=td,
                   DBUS_SESSION_BUS_ADDRESS="unix:path=/nonexistent", DBUS_SYSTEM_BUS_ADDRESS="unix:path=/nonexistent")
        log = home / "engine.log"
        before = time.monotonic()
        daemon = subprocess.Popen(["setpriv", "--pdeathsig", "KILL", "--", "voxtype", "--no-hotkey", "--tray=false", "daemon"],
                                  env=env, stdout=log.open("w"), stderr=subprocess.STDOUT)
        try:
            while "ready for voice input" not in log.read_text():
                if daemon.poll() is not None or "Failed to preload" in log.read_text() or time.monotonic() - before > 90:
                    raise SystemExit("The speech engine didn't start:\n" + log.read_text()[-1500:])
                await asyncio.sleep(0.2)
            print("engine", engine, "ready in", round(time.monotonic() - before, 1), "s", flush=True)
            await speak("one two three", home / "warm.wav", voices[0], 0)
            print("first take", (await listen(home / "warm.wav", engine, env, 90))[1], "ms", flush=True)
            for i, said in enumerate(phrases):
                path = home / "take.wav"
                voice = voices[i % len(voices)]
                await speak(said, path, voice, args.noise)
                heard, ms = await listen(path, engine, env)
                rows.append(dict(said=said, heard=heard, voice=voice, ms=ms, verdict=verdict(meaning(said, world), meaning(heard, world))))
                if rows[-1]["verdict"] != "same":
                    print(f"{rows[-1]['verdict']:6} {said!r} heard {heard!r}", flush=True)
        except TimeoutError:
            raise SystemExit("The speech engine stopped answering:\n" + log.read_text()[-1200:]) from None
        finally:
            daemon.terminate()
            daemon.wait(10)
    print(dict(Counter(r["verdict"] for r in rows)), "of", len(rows), "median", round(statistics.median(r["ms"] for r in rows)), "ms")
    if args.out:
        Path(args.out).write_text(json.dumps(rows, indent=1))


if __name__ == "__main__":
    asyncio.run(main())
