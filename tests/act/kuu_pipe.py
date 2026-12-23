"""Run in a throwaway PipeWire graph. The desktop is a fixture. The recognizer is optional."""
import asyncio
import json
import os
from pathlib import Path
import runpy
import subprocess
import sys
import tempfile
import time
from types import SimpleNamespace

from common import ROOT, owner_desk
import kuwai_duplex as audio
import kuwai_kuu as kuu


async def exercise(home):
    lib = audio.build_audio()
    words = await audio.synthesize("Point at kitty.")
    nodes = json.loads(subprocess.check_output(["pw-dump"]))
    names = {n["info"]["props"].get("node.name") for n in nodes
             if n["type"].endswith(":Node") and n["info"]["props"].get("media.class", "").startswith("Audio/")}
    print("Graph", sorted(names), flush=True)
    assert names == {"test-mic", "test-speaker"}
    hy, ex, _ = owner_desk(home)
    output = runpy.run_path(str(ROOT / "bin/kuwai-kuu"))["Outputs"](SimpleNamespace(
        overlay=False, events=False, speak=False), home)
    log = []
    ready = asyncio.Event()
    pointed = asyncio.Event()
    allowed = True

    def emit(event):
        if event["event"] == "listening" and len(log) and event["turn"] == 3:
            assert not talk.samples
            print("Playback queue cleared", round((time.monotonic() - started)*1000), "ms after injection began including 150 ms lead-in")
        log.append(event)
        if event["event"] == "ready":
            ready.set()
        if event["event"] == "point":
            print("Point event", round(time.monotonic() - started, 3), "s after injection began")
            pointed.set()
        output(event)

    async def recognize(path):
        assert path.stat().st_size > 5000
        if "TEST_ASR" in os.environ:
            route = [] if "WARM_ASR" in os.environ else ["--no-daemon"]
            before = time.monotonic()
            raw = await audio.convert([os.environ["TEST_ASR"], "transcribe", *route,
                                       "--engine", "parakeet", "--json", str(path)], timeout=45)
            print("ASR wall", round(time.monotonic()-before, 3), "s")
            return json.loads(raw)["text"]
        return "point at kitty"

    session = kuu.Session(ex, emit)
    talk = output.duplex = audio.Conversation(session, home, recognize, lambda: allowed)
    active = asyncio.create_task(talk.run(lib))
    try:
        await asyncio.wait_for(ready.wait(), 4)
        session.say("watch for firefox")
        session.say("where were we")
        for _ in range(100):
            if talk.samples:
                break
            await asyncio.sleep(0.02)
        await asyncio.sleep(0.45)
        assert talk.samples and not active.done()
        inject = await audio.child("pw-cat", "--playback", "--properties={ node.name = test-voice }", *audio.PIPE,
                                   stdin=asyncio.subprocess.PIPE)
        try:
            for _ in range(50):
                if "test-voice:output_MONO" in subprocess.check_output(["pw-link", "-o"], text=True):
                    break
                await asyncio.sleep(0.02)
            subprocess.run(["pw-link", "test-voice:output_MONO", "test-mic:input_MONO"], check=True)
            assert talk.samples
            started = time.monotonic()
            await asyncio.wait_for(inject.communicate(bytes(4800) + words + bytes(24000)), 5)
            await asyncio.wait_for(pointed.wait(), 45 if "TEST_ASR" in os.environ else 3)
            assert session.watches and not hy.log and session.selected.app == "kitty"
            print("Firefox watch survived. No focus dispatch.")
        finally:
            await audio.reap(inject)
        allowed = False
        await asyncio.wait_for(active, 2)
        assert not talk.samples and not session.watches and talk.finished.is_set()
        print("Verified lock shutdown and watch cleanup.")
    finally:
        talk.stop()
        await session.close()
        await active


def graph():
    with tempfile.TemporaryDirectory() as td:
        home = Path(td)
        conf = home / ".config/pipewire/pipewire.conf.d"
        conf.mkdir(parents=True)
        (conf / "test.conf").write_text("""context.objects = [
          { factory = adapter args = { factory.name = support.null-audio-sink node.name = test-mic
            media.class = Audio/Source/Virtual audio.position = [ MONO ] monitor.passthrough = true } }
          { factory = adapter args = { factory.name = support.null-audio-sink node.name = test-speaker
            media.class = Audio/Sink audio.position = [ MONO ] } }
        ]""")
        env = dict(HOME=td, XDG_RUNTIME_DIR=td, PIPEWIRE_RUNTIME_DIR=td, PATH="/usr/bin",
                   DBUS_SESSION_BUS_ADDRESS="unix:path=/nonexistent", DBUS_SYSTEM_BUS_ADDRESS="unix:path=/nonexistent")
        if sys.argv[1:]:
            import shutil
            model = str(Path(sys.argv[1]).resolve(strict=True))
            env["TEST_ASR"] = shutil.which("voxtype")
            config = home / ".config/voxtype/config.toml"
            config.parent.mkdir()
            config.write_text('engine = "parakeet"\n[parakeet]\nmodel = ' + json.dumps(model) + '\nstreaming = true\n')
        servers = []
        try:
            servers.append(subprocess.Popen(["pipewire"], env=env))
            for _ in range(100):
                if (home / "pipewire-0").exists():
                    break
                time.sleep(0.03)
            assert (home / "pipewire-0").exists()
            servers.append(subprocess.Popen(["wireplumber", "-p", "policy"], env=env))
            time.sleep(0.8)
            if "--warm" in sys.argv:
                env["WARM_ASR"] = "1"
                daemon_log = home / "daemon.log"
                daemon = subprocess.Popen([env["TEST_ASR"], "--no-hotkey", "--tray=false",
                                           "--omarchy-link-settings-plugin=false", "daemon"], env=env, stdout=daemon_log.open("w"), stderr=subprocess.STDOUT)
                servers.append(daemon)
                for _ in range(450):
                    assert daemon.poll() is None
                    if "Model loaded, ready for voice input" in daemon_log.read_text():
                        break
                    time.sleep(0.1)
                assert "Model loaded, ready for voice input" in daemon_log.read_text()
                assert (home / "voxtype/transcribe.sock").exists()
                print("Verified private daemon model ready before starting Kuu.", flush=True)
            subprocess.run([sys.executable, __file__, "--child"], env=env, check=True, timeout=75)
        finally:
            for proc in reversed(servers):
                proc.terminate()
                proc.wait(timeout=5)


if __name__ == "__main__":
    if sys.argv[1:] == ["--child"]:
        asyncio.run(exercise(Path(os.environ["HOME"])))
    else:
        graph()
