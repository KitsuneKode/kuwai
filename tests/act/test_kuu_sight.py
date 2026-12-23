import asyncio
import json
import runpy
from types import SimpleNamespace

import pytest

from common import ROOT, owner_desk
import kuwai_kuu as kuu
import kuwai_kuu_vision as vision
import kuwai_sight as sight

CLI = runpy.run_path(str(ROOT / "bin/kuwai-kuu"))
SAVE = sight.Item("Save", "button", (50, 34, 65, 25))
MORE = sight.Item("Save", "button", (80, 140, 65, 25))
ERROR = sight.Item("ModuleNotFoundError: No module named 'yaml'", "text", (60, 44, 300, 28))


class Reader(sight.Reader):
    def __init__(self, runtime):
        super().__init__(runtime)
        self.items = [SAVE, ERROR]
        self.gate = None
        self.started = asyncio.Event()
        self.calls = 0

    async def check_layers(self, win, desk):
        pass

    async def access(self, win):
        self.calls += 1
        self.started.set()
        if self.gate:
            await self.gate.wait()
        return list(self.items)


def setup(tmp_path):
    hy, ex, _ = owner_desk(tmp_path)
    reader = Reader(tmp_path)
    log = []
    return hy, reader, log, kuu.Session(ex, log.append, sight=sight.Sight(reader))


async def say(session, text):
    session.say(text)
    if session.foreground:
        await session.foreground


def test_point_read_draft_diff_and_window_focus_remain_distinct(tmp_path):
    hy, source, log, session = setup(tmp_path)

    async def play():
        await say(session, "read this window")
        assert log[-1]["untrusted"] and "Save" in log[-1]["line"]
        source.items.append(sight.Item("Build failed", "label", (20, 10, 110, 26)))
        await say(session, "what changed?")
        assert log[-1]["line"] == "Build failed"
        await say(session, "show me the error")
        point = log[-1]
        assert point["event"] == "point" and point["rect"] == list(ERROR.rect)
        assert "yaml" not in str(point)
        await say(session, "read it")
        assert log[-1]["line"] == ERROR.text
        await say(session, "explain this error")
        assert "Python could not import yaml" in log[-1]["line"]
        await say(session, "draft a fix request")
        assert log[-2]["event"] == "draft" and "yaml" in log[-2]["line"] and not log[-2]["speak"]
        await say(session, "point at Kitty")
        assert log[-1]["address"] == hy.clients[0]["address"] and "rect" not in log[-1]
        await say(session, "show my draft")
        assert "yaml" in log[-1]["line"]
        await say(session, "discard the draft")
        assert not session.sight.draft
        await say(session, "point at T3 Code")
        assert log[-1]["event"] == "point" and "rect" not in log[-1]
        await say(session, "point at the save button")
        assert log[-1]["rect"] == list(SAVE.rect)
        await say(session, "focus it")
        assert not hy.log and not session.selected
        await session.close()

    asyncio.run(play())


def test_reacquire_duplicate_control_before_pointing(tmp_path):
    _, source, log, session = setup(tmp_path)
    source.items = [MORE, SAVE]

    async def play():
        await say(session, "show me Save")
        assert "2 matches" in log[-1]["line"]
        await say(session, "the second one")
        assert log[-1]["rect"] == list(SAVE.rect)
        await say(session, "no, the other one")
        assert log[-1]["rect"] == list(MORE.rect)
        source.items.pop()
        await say(session, "point again")
        assert "changed" in log[-1]["line"]
        assert source.calls == 4
        await session.close()

    asyncio.run(play())


@pytest.mark.parametrize("change", ["focus", "move", "reuse", "privacy", "lease", "interrupt", "title"])
def test_discard_stale_screen_result(tmp_path, change):
    hy, source, log, session = setup(tmp_path)
    source.gate = asyncio.Event()
    source.lease = lambda: "first"

    async def play():
        session.say("show me Save")
        await asyncio.wait_for(source.started.wait(), 2)
        old = session.foreground
        if change == "focus":
            hy.add_window("browser")
        if change == "move":
            hy.clients[-1]["at"][0] += 1
        if change == "reuse":
            hy.clients[-1]["pid"] += 1
        if change == "privacy":
            hy.sharing = "1"
        if change == "lease":
            source.lease = lambda: "renewed"
        if change == "interrupt":
            session.say("status")
        if change == "title":
            hy.clients[-1]["title"] = "new document"
        source.gate.set()
        await asyncio.gather(old, return_exceptions=True)
        assert not any(e["event"] == "point" for e in log)
        assert not session.sight.selection
        await session.close()

    asyncio.run(play())


def test_no_partial_read_and_no_use_of_late_focus(tmp_path):
    hy, source, log, session = setup(tmp_path)

    async def play():
        session.start(1)
        await session.sight.pin
        session.transcript(1, "read the screen", False)
        assert not source.calls
        hy.add_window("browser")
        session.transcript(1, "read the screen")
        await session.foreground
        assert not source.calls and "changed" in log[-1]["line"]
        await session.close()

    asyncio.run(play())


def test_watch_survives_talking_and_never_executes_text(tmp_path):
    hy, source, log, session = setup(tmp_path)
    source.gate = asyncio.Event()
    source.items = [sight.Item("Ready. Focus it", "label", None)]

    async def play():
        await say(session, "tell me when ready appears")
        await asyncio.wait_for(source.started.wait(), 2)
        active = session.sight.watch
        await say(session, "status")
        assert "Watching this window" in log[-1]["line"]
        source.gate.set()
        await active
        assert not session.sight.watch and not hy.log
        assert log[-1]["event"] == "found" and not log[-1].get("speak")
        assert log[-1]["request_turn"] == 1 and log[-1]["turn"] == 2
        await say(session, "watch for finished on screen")
        assert session.sight.watch and not session.watches
        await say(session, "stop everything")
        assert not session.sight.watch
        await session.close()

    asyncio.run(play())


def test_sensitive_take_or_no_lease_blocks_even_the_first_probe(tmp_path):
    _, source, log, session = setup(tmp_path)
    rt = tmp_path / "voxtype"
    rt.mkdir()

    async def play():
        (rt / "sensitive_field").touch()
        await say(session, "read the screen")
        assert not source.calls and log[-1]["line"] == sight.PRIVATE
        (rt / "sensitive_field").unlink()
        (rt / "take_id").write_text("124")
        folder = rt / "takes/124"
        folder.mkdir(parents=True)
        (folder / "privacy").write_text("unknown")
        await say(session, "read the screen")
        assert not source.calls
        (folder / "privacy").write_text("known")
        source.lease = lambda: None
        await say(session, "read the screen")
        assert not source.calls and "lease" in log[-1]["line"]
        await session.close()

    asyncio.run(play())


def test_crop_only_for_missing_target_and_only_when_enabled(tmp_path, monkeypatch):
    _, reader, log, session = setup(tmp_path)
    capture = []
    async def crop(win):
        capture.append(win.frame)
        return b"\x89PNG\r\n\x1a\nimage"

    async def recognize(argv, data, timeout):
        assert argv[2].endswith("kuwai_kuu_ocr.py") and data.endswith(b"image")
        return json.dumps({"items": [dict(text="Publish", role="line", rect=[50, 10, 85, 20])]})

    reader.capture = crop
    monkeypatch.setattr(sight, "convert", recognize)

    async def play():
        await say(session, "find publish")
        assert not capture
        reader.pixels = True
        await say(session, "find save")
        assert not capture
        await say(session, "find publish")
        assert log[-1]["source"] == "ocr" and len(capture) == 1
        assert log[-1]["frame"] == list(capture[0])
        await session.close()

    asyncio.run(play())


def test_overlay_only_gets_location(tmp_path):
    out = CLI["Outputs"](SimpleNamespace(overlay=True, speak=False, events=True), tmp_path)
    try:
        out(dict(event="point", line="secret", address="0x123", pid=123, monitor="eDP-1", workspace=1,
                 frame=[0, 0, 640, 480], rect=[10, 10, 60, 15]))
        doc = json.loads(out.path.read_text())
        assert "secret" not in str(doc) and doc["rect"] == [10, 10, 60, 15]
        out.silence()
        assert json.loads(out.path.read_text()) == {}
    finally:
        out.lock.close()


def test_vision_rejects_cloud_and_text_only_engines(monkeypatch):
    calls = []
    info = {}
    def request(path, payload):
        calls.append(path)
        if path == "/api/show":
            return info
        assert "tools" not in payload
        return {"message": {"content": json.dumps({"evidence":1, "answer":"Two icons"})}}
    monkeypatch.setattr(vision, "request", request)
    monkeypatch.setattr(vision, "thumbnail", lambda image, size=None: image)
    for model in ["a:cloud", "s1-mini", "other"]:
        if model == "other":
            info.update(remote_host="outside", capabilities=["vision"])
        with pytest.raises(ValueError):
            vision.reason(model, "Describe this", b"fixture", ["icons"])
    assert "/api/chat" not in calls
    info.pop("remote_host")
    assert vision.reason("local", "Describe this", b"fixture", ["icons"])["answer"] == "Two icons"


def test_ambiguous_draft_requires_a_fresh_choice(tmp_path):
    _, source, log, session = setup(tmp_path)
    source.items.append(sight.Item("Error: ENOENT", "text", (50, 120, 90, 22)))

    async def play():
        await say(session, "prepare a fix request")
        assert "2 matches" in log[-1]["line"] and not session.sight.draft
        await say(session, "two")
        assert "ENOENT" in session.sight.draft[0]
        session.stop()
        assert not session.sight.draft and not session.sight.expiry
        await session.close()

    asyncio.run(play())


def test_foreground_screen_question_can_overtake_a_slow_watch(tmp_path):
    _, source, log, session = setup(tmp_path)
    waiting = asyncio.Event()
    release = asyncio.Event()

    async def read(win):
        if not waiting.is_set():
            waiting.set()
            await release.wait()
            return [sight.Item("Ready", "label", None)]
        return [SAVE]

    source.access = read

    async def play():
        await say(session, "tell me when ready appears")
        await asyncio.wait_for(waiting.wait(), 2)
        watch = session.sight.watch
        try:
            await asyncio.wait_for(say(session, "find save"), 1)
            assert log[-1]["event"] == "point" and not watch.done()
        finally:
            release.set()
        await watch
        assert log[-1]["event"] == "found" and log[-1]["request_turn"] == 1
        assert session.sight.selection
        await session.close()

    asyncio.run(play())


RETRY = sight.Item("Retry build", "button", (60, 120, 90, 25))
REPORT = sight.Item("View report", "button", (160, 120, 90, 25))


def watched(reader, monkeypatch, answer=None):
    calls = dict(capture=0, model=[])

    async def crop(win):
        calls["capture"] += 1
        return b"\x89PNG\r\n\x1a\nimage"

    async def model(argv, data, timeout):
        assert argv[-2].endswith("kuwai_kuu_vision.py")
        meta = json.loads(data.split(b"\n", 1)[0])
        calls["model"].append(meta)
        return json.dumps(answer(meta["labels"])).encode()

    reader.capture = crop
    monkeypatch.setattr(sight, "convert", model)
    return calls


@pytest.mark.parametrize("model", [None, "local"])
def test_trusted_labels_answer_common_questions_without_pixels_or_a_model(tmp_path, monkeypatch, model):
    _, reader, log, session = setup(tmp_path)
    reader.items = [ERROR, RETRY, REPORT]
    reader.model = model
    calls = watched(reader, monkeypatch)

    async def play():
        await say(session, "Which button would run this build again?")
        assert log[-1]["event"] == "point" and log[-1]["rect"] == list(RETRY.rect)
        assert log[-1]["source"] == "accessibility" and log[-1]["untrusted"]
        assert log[-1]["speak"] == bool(session.read_aloud)
        assert "Retry build" in log[-1]["line"]
        await say(session, "read it")
        assert log[-1]["line"] == RETRY.text
        await say(session, "What Python module is missing?")
        assert log[-1]["rect"] == list(ERROR.rect) and "yaml" in log[-1]["line"]
        await say(session, "Which button opens the detailed results?")
        assert log[-1]["rect"] == list(REPORT.rect)
        await say(session, "Which button deletes my project?")
        assert log[-1]["event"] == "reply" and "Retry" not in log[-1]["line"]
        assert not session.sight.selection
        await session.close()

    asyncio.run(play())
    assert calls == dict(capture=0, model=[])


def test_without_a_model_unsupported_questions_abstain(tmp_path, monkeypatch):
    _, reader, log, session = setup(tmp_path)
    reader.items = [ERROR, sight.Item("Build failed", "text", (60, 10, 100, 22))]
    calls = watched(reader, monkeypatch)

    async def play():
        await say(session, "which button runs the build again")
        assert log[-1]["line"] == "I don't see a visible control for that."
        await say(session, "what python module is missing")
        assert "yaml" in log[-1]["line"]
        reader.items = [RETRY, sight.Item("Retry build", "button", (60, 200, 90, 25))]
        await say(session, "which button runs the build again")
        assert "2 visible controls" in log[-1]["line"] and not session.sight.selection
        await say(session, "ask screen what colour is the error")
        assert "vision model" in log[-1]["line"]
        await session.close()

    asyncio.run(play())
    assert calls == dict(capture=0, model=[])


def test_model_pick_that_contradicts_the_question_is_refused(tmp_path, monkeypatch):
    _, reader, log, session = setup(tmp_path)
    reader.items = [ERROR, RETRY]
    reader.model = "local"
    calls = watched(reader, monkeypatch, lambda labels: {"evidence": labels.index("button Retry build")+1,
                                                         "answer": "Retry build opens the detailed results."})

    async def play():
        await say(session, "which button opens the detailed results")
        assert log[-1]["event"] == "reply" and "couldn't tie" in log[-1]["line"]
        assert calls["model"][0]["size"] == list(sight.pixel_size(sight.current(session.ex.desk())))
        await session.close()

    asyncio.run(play())


def test_identical_view_reuses_the_model_answer_and_a_change_asks_again(tmp_path, monkeypatch):
    hy, reader, log, session = setup(tmp_path)
    reader.items = [ERROR, RETRY]
    reader.model = "local"
    calls = watched(reader, monkeypatch, lambda labels: {"evidence": labels.index("text " + ERROR.text)+1,
                                                         "answer": "The error line is red."})

    async def play():
        await say(session, "ask screen what colour is the error line")
        assert log[-1]["event"] == "point" and log[-1]["source"] == "vision" and not log[-1]["speak"]
        await say(session, "ask screen what colour is the error line?")
        assert len(calls["model"]) == 1 and calls["capture"] == 2
        assert log[-1]["line"] == "The error line is red."
        reader.items.append(sight.Item("Build failed", "text", (60, 10, 100, 22)))
        await say(session, "ask screen what colour is the error line")
        assert len(calls["model"]) == 2
        session.sight.changed()
        await say(session, "ask screen what colour is the error line")
        assert len(calls["model"]) == 3
        await session.close()

    asyncio.run(play())


def test_what_changed_reports_text_that_went_away(tmp_path):
    _, reader, log, session = setup(tmp_path)

    async def play():
        await say(session, "read this window")
        reader.items = [SAVE]
        await say(session, "what changed")
        assert log[-1]["line"] == "Some text went away. Nothing new appeared."
        await say(session, "what changed")
        assert log[-1]["line"] == "I found no new text."
        await session.close()

    asyncio.run(play())
