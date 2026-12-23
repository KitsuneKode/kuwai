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

    def events(self):
        log = self.path / "sight.log"
        for line in log.read_text().splitlines() if log.is_file() else ():
            try:
                yield json.loads(line)
            except ValueError:
                continue

    def wait(self, kind, turn):
        deadline = time.monotonic() + 15
        while time.monotonic() < deadline:
            for row in self.events():
                if row.get("request_turn", row.get("turn")) != turn:
                    continue
                if (row["event"] == "expired" or (row["event"] == "reply" and kind != "reply")
                        or (kind == "dispatched" and row["event"] == "receipt")):
                    raise RuntimeError(f"Expected {kind} for turn {turn}: {row['line']}")
                if row.get("event") == kind:
                    if row["line"]:
                        print(f"Kuu [{kind} request={turn} turn={row['turn']}]", row["line"], flush=True)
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


def watch_across_workspaces(sid, session, button):
    before = sandbox("hypr", sid, "activeworkspace")["data"]
    assert before["id"] == button["workspace"] and before["monitor"] == button["monitor"]
    session.ask("Watch my tests", "watching")
    watch = session.turn
    with (session.path / "minitest.log").open("a") as log:
        log.write("17 runs, 42 assertions, ")
        log.flush()
        step = dict(action="workspace.go", args=dict(workspace=3, monitor=before["monitor"]))
        request = json.dumps(dict(v=1, principal="owner-key", steps=[step]))
        plan = sandbox("act", sid, "--stdin", request, "--", "plan", "-")
        assert plan["exit"] == 0 and plan["out"][-1]["ok"], plan
        result = sandbox("act", sid, "--", "apply", plan["out"][-1]["plan_id"])
        assert result["exit"] == 0 and result["out"][-1]["ok"], result
        after = sandbox("hypr", sid, "activeworkspace")["data"]
        assert after["monitor"] == before["monitor"] and after["id"] != before["id"]
        print(f"Hyprland {after['monitor']}: workspace {before['id']} -> {after['id']} during Minitest.", flush=True)
        assert "Waiting for the next test summary" in session.ask("Build status", "reply")["line"]
        log.write("1 failure, 1 error, 0 skips\n")
    report = session.wait("build", watch)
    assert report["turn"] == session.turn and report["speak"] is False
    assert report["line"] == "Minitest reported 17 tests, 2 failed."
    assert session.ask("How did the tests go?", "reply")["line"] == report["line"]
    assert sandbox("hypr", sid, "activeworkspace")["data"]["id"] == after["id"]


def replay(sid, model, autonomous=False):
    rt = sandbox_base_dir() / sid
    lease = sandbox("act", sid, "--", "lease", "grant", "agent:kuu-session", "--ttl", "180")
    if lease["exit"] != 0:
        raise RuntimeError("Could not grant isolated lease.")
    if autonomous:
        (rt / "minitest.log").write_text("2 runs, 4 assertions, 0 failures, 0 errors, 0 skips\n")
    else:
        sandbox("selftest", sid)
        sandbox("input", sid, "move", "240", "200")
    app = sandbox("launch", "--timeout", "24", sid, "--", "/usr/bin/python3", "-I", "tests/act/kuu_window.py")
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
    draft = session.ask("Prepare a fix request", "draft")
    assert "yaml" in draft["line"] and draft["speak"] is False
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
    if autonomous:
        session.ask("Retry the build and watch it", "dispatched")
        retry_turn = session.turn
        status = session.ask("Where were we?", "reply")["line"]
        assert "Checking the result" in status and "Watching this window" in status
        running = session.ask("Read this window", "reading")
        assert running["source"] == "accessibility" and "Build running" in running["line"]
        assert not any(row["event"] in ("receipt", "found") for row in session.events())
    else:
        sandbox("input", sid, "move", str(app["at"][0]+x+w//2), str(app["at"][1]+y+h//2))
        sandbox("input", sid, "click")
    (rt / "finish-retry").write_text("pass\n")
    if autonomous:
        receipt = session.wait("receipt", retry_turn)
        assert receipt["status"] == "verified" and receipt["speak"] is False and receipt["turn"] == session.turn
        assert session.ask("Retry the build", "reply")["line"].startswith("A retry is already used")
    session.wait("found", watch)
    assert "Tests passed" in session.ask("What changed?", "reading")["line"]
    if autonomous:
        watch_across_workspaces(sid, session, button)
    assert "firefox" in session.ask("Where were we?", "reply")["line"]
    restored = session.ask("Show my draft", "draft")
    assert restored["line"] == draft["line"] and restored["speak"] is False
    session.ask("Stop everything", "stopped")
    if autonomous:
        dispatches = [row["request_turn"] for row in session.events() if row["event"] == "dispatched"]
        clicks = (rt / "retry-clicks").read_text().splitlines()
        assert dispatches == [retry_turn] and clicks == ["clicked"], (dispatches, clicks)
        print(f"Verified one AT-SPI dispatch (turn {retry_turn}), one GTK click and no second activation.")


if __name__ == "__main__":
    if not __debug__:
        sys.exit("Run without -O to enable fixture assertions.")
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--speech-model", type=Path, help="Parakeet Unified directory for a synthetic interruption")
    parser.add_argument("--autonomous", action="store_true", help="let Kuu activate the one permitted synthetic retry")
    args = parser.parse_args()
    model = args.speech_model.resolve(strict=True) if args.speech_model else None
    desktop = sandbox("start", "--worktree", str(ROOT), "--monitors",
                      "1920x1200@60:1.25+0+0,2560x1440@60:1+1536+0")
    try:
        names = [o["name"] for o in desktop["outputs"]]
        if (desktop["net"] is not False or Path(desktop["worktree"]) != ROOT
                or sorted(names) != ["HEADLESS-1", "HEADLESS-2"]):
            raise RuntimeError("This demo requires two isolated headless outputs with networking disabled.")
        replay(desktop["id"], model, args.autonomous)
    finally:
        sandbox("stop", desktop["id"])
    print("Verified the control, changed result, independent watch and unsent draft.")
