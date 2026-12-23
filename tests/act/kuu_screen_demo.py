"""Replay an interruptible screen task in a disposable two-display desktop."""
import argparse
import asyncio
import json
import shutil
import tempfile
from pathlib import Path
import subprocess
import sys
import time

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "lib"))
sys.path.insert(0, str(ROOT / "tests/act"))
from kuwai_sandbox_session import sandbox_base_dir


def sandbox(*args):
    result = subprocess.run([ROOT / "bin/kuwai-sandbox-session", *args], cwd=ROOT,
                            stdout=subprocess.PIPE, text=True)
    doc = json.loads(result.stdout)
    if result.returncode or not doc["ok"]:
        raise RuntimeError(doc.get("message", result.stdout))
    return doc


class Conversation:
    def __init__(self, path):
        self.path = path
        self.turn = 0

    def wait(self, kind, turn):
        deadline = time.monotonic() + 15
        log = self.path / "sight.log"
        while time.monotonic() < deadline:
            for line in log.read_text().splitlines() if log.is_file() else ():
                try:
                    row = json.loads(line)
                except ValueError:
                    continue
                if row.get("request_turn", row.get("turn")) != turn:
                    continue
                if row.get("event") == "reply" and kind == "point":
                    raise RuntimeError(f"Pointing declined. {row.get('line')}")
                if row.get("event") == "expired":
                    raise RuntimeError(row["line"])
                if row.get("event") == kind:
                    if row["line"]:
                        print("Kuu ", row["line"], flush=True)
                    return row
            time.sleep(0.04)
        raise TimeoutError(f"No {kind} event for turn {turn}. Check the fixture's accessibility and OCR dependencies.")

    def send(self, *events):
        temp = self.path / "sight-command.tmp"
        temp.write_text(json.dumps(events))
        temp.replace(self.path / "sight-command")

    def ask(self, words, kind):
        self.turn += 1
        print("You ", words, flush=True)
        self.send(dict(event="start", turn=self.turn), dict(event="final", turn=self.turn, text=words))
        return self.wait(kind, self.turn)

    async def spoken(self, model, previous):
        from kuu_echo import audio, mix

        voice = shutil.which("voxtype")
        if not voice or not model.is_dir():
            raise RuntimeError("Provide an installed Parakeet directory and Voxtype.")
        reply = await audio.synthesize(previous)
        utterance = await audio.synthesize("Show me the error.")
        starts, takes = mix(audio.build_audio(), reply, utterance, delay=800, onset=18400)
        if len(starts) != 1 or len(takes) != 1 or not 0 < starts[0] < 300:
            raise RuntimeError(f"Unexpected acoustic onset times {starts}")
        print(f"Interruption detected {starts[0]:.0f} ms into the synthetic utterance.", flush=True)
        self.turn += 1
        self.send(dict(event="start", turn=self.turn))
        self.wait("listening", self.turn)
        with tempfile.TemporaryDirectory() as td:
            base = Path(td)
            config = base / ".config/voxtype/config.toml"
            config.parent.mkdir(parents=True)
            config.write_text('engine = "parakeet"\n[parakeet]\nstreaming = true\nmodel = ' + json.dumps(str(model)) + '\n')
            wav = base / "utterance.wav"
            audio.save_take(wav, takes[0])
            output = subprocess.check_output(
                [voice, "--quiet", "transcribe", "--no-daemon", "--json", "--engine", "parakeet", str(wav)],
                env=dict(HOME=td, XDG_RUNTIME_DIR=td, PATH="/usr/bin", DBUS_SESSION_BUS_ADDRESS="unix:path=/nonexistent"),
                timeout=90)
        transcript = json.loads(output)["text"]
        print("Heard", transcript, flush=True)
        self.send(dict(event="final", turn=self.turn, text=transcript))
        return self.wait("point", self.turn)


def replay(sid, model):
    rt = sandbox_base_dir() / sid
    lease = sandbox("act", sid, "--", "lease", "grant", "agent:kuu-session", "--ttl", "180")
    if lease["exit"] != 0:
        raise RuntimeError("Could not grant isolated lease.")
    sandbox("selftest", sid)
    sandbox("input", sid, "move", "240", "200")
    app = sandbox("launch", "--timeout", "8", sid, "--", "/usr/bin/python3", "-I", "tests/act/kuu_window.py")
    assert app["class"] == "kuu_window.py"
    session = Conversation(rt)
    session.ask("Watch for Firefox", "watching")
    before = session.ask("Read this window", "reading")
    assert before["source"] == "accessibility" and "ModuleNotFoundError" in before["line"]
    if model:
        point = asyncio.run(session.spoken(model, before["line"]))
    else:
        point = session.ask("Show me the error", "point")
    assert point["source"] == "accessibility" and point["rect"]
    assert "yaml" in session.ask("Read it", "point")["line"]
    assert "yaml" in session.ask("Prepare a fix request", "draft")["line"]
    assert session.ask("Find artifact validation on screen", "point")["source"] == "ocr"
    session.ask("Tell me when tests passed appears", "watching")
    watch = session.turn
    button = session.ask("Point at Retry build", "point")
    assert button["source"] == "accessibility" and button["pid"] == app["pid"]
    assert button["frame"] == app["at"] + app["size"]
    bounds = json.loads((rt / "retry-bounds.json").read_text())
    assert len(button["rect"]) == 4 and all(abs(a-b) <= 2 for a, b in zip(button["rect"], bounds))
    sandbox("wait", sid, "--layer", "kuwai-kuu-point", "--timeout", "2")
    x, y, w, h = bounds
    sandbox("input", sid, "move", str(app["at"][0]+x+w//2), str(app["at"][1]+y+h//2))
    sandbox("input", sid, "click")
    session.wait("found", watch)
    assert "Tests passed" in session.ask("What changed?", "reading")["line"]
    assert "firefox" in session.ask("Where were we?", "reply")["line"]
    assert "yaml" in session.ask("Show my draft", "draft")["line"]
    session.ask("Stop everything", "stopped")


if __name__ == "__main__":
    if not __debug__:
        sys.exit("Run without -O to enable fixture assertions.")
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--speech-model", type=Path, help="Parakeet Unified directory for a synthetic interruption")
    args = parser.parse_args()
    model = args.speech_model.resolve(strict=True) if args.speech_model else None
    desktop = sandbox("start", "--worktree", str(ROOT), "--monitors",
                      "1920x1200@60:1.25+0+0,2560x1440@60:1+1536+0")
    try:
        names = [o["name"] for o in desktop["outputs"]]
        if (desktop["net"] is not False or Path(desktop["worktree"]) != ROOT
                or sorted(names) != ["HEADLESS-1", "HEADLESS-2"]):
            raise RuntimeError("This demo requires two isolated headless outputs with networking disabled.")
        replay(desktop["id"], model)
    finally:
        sandbox("stop", desktop["id"])
    print("Verified the control, changed result, independent watch and unsent draft.")
