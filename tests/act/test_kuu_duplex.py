import asyncio
import json
import runpy
import threading
from types import SimpleNamespace

from common import ROOT, act, owner_desk
import kuwai_duplex as audio
import kuwai_kuu as kuu

CLI = runpy.run_path(str(ROOT / "bin/kuwai-kuu"))


def test_barge_in_and_endpoint():
    seg = audio.Segmenter()
    for _ in range(40):
        assert seg.feed(audio.QUIET, False, True) is None
    for _ in range(8):
        assert seg.feed(audio.QUIET, True, True) is None
    assert seg.feed(audio.QUIET, True, True) == "start"
    for _ in range(33):
        assert seg.feed(audio.QUIET, False, False) is None
    assert len(seg.feed(audio.QUIET, False, False)) == 64 * audio.FRAME
    for _ in range(5):
        assert seg.feed(audio.QUIET, True, False) is None
    assert seg.feed(audio.QUIET, True, False) == "start"
    while len(seg.take) < 1999:
        assert seg.feed(audio.QUIET, True, False) is None
    assert seg.feed(audio.QUIET, True, False) == "overflow"


def test_barge_in_cancels_old_decode_and_playback(tmp_path):
    hy, ex, _ = owner_desk(tmp_path)
    events = []
    decoding = asyncio.Event()
    act.grant_lease(ex.store, kuu.PRINCIPAL, 60, hy.wall_ms())

    def emit(event):
        events.append(event)
        if event["event"] == "silence":
            talk.silence()

    async def transcribe(path):
        assert path.parent.stat().st_mode & 0o077 == 0
        if not decoding.is_set():
            decoding.set()
            try:
                await asyncio.Future()
            except asyncio.CancelledError:
                return "Focus it."
        return "Actually, point at T three Code."

    session = kuu.Session(ex, emit, navigate=True)
    talk = audio.Conversation(session, tmp_path, transcribe, lambda: True)

    async def play():
        session.say("watch for firefox")
        session.say("point at kitty")
        await session.foreground
        for _ in range(2):
            talk.samples = memoryview(b"1" * 8000)
            for _ in range(18):
                talk.accept(audio.QUIET, True, True)
            assert not talk.samples and session.listening
            for _ in range(34):
                talk.accept(audio.QUIET, False, False)
            await asyncio.wait_for(decoding.wait(), 2)
        await talk.decode
        await session.foreground
        assert session.selected.app == "t3code"
        assert session.watches and not hy.log and not list(tmp_path.glob("*/take.wav"))
        assert [e["line"] for e in events if e["event"] == "heard"] == ["Actually, point at T three Code."]
        await session.close()

    asyncio.run(play())


def test_slow_writer_does_not_block_correction(tmp_path):
    hy, ex, _ = owner_desk(tmp_path)
    act.grant_lease(ex.store, kuu.PRINCIPAL, 60, hy.wall_ms())
    events = []
    session = kuu.Session(ex, events.append, navigate=True)
    entered, release = threading.Event(), threading.Event()
    old_apps = hy.apps

    def slow():
        entered.set()
        assert release.wait(5)
        return old_apps()

    async def play():
        session.say("point at kitty")
        await session.foreground
        hy.apps = slow
        session.say("focus it")
        await session.foreground
        assert await asyncio.to_thread(entered.wait, 3)
        try:
            session.say("actually, point at T3 code")
            await asyncio.wait_for(session.foreground, 1)
            assert session.selected.app == "t3code" and session.writer
        finally:
            release.set()
        await session.writer
        assert not hy.log
        await session.close()

    asyncio.run(play())


def test_redirect_t3_job_while_asking_about_apps(tmp_path):
    hy, ex, _ = owner_desk(tmp_path)
    events = []
    holding = asyncio.Event()
    release = asyncio.Event()

    async def counts():
        if not holding.is_set():
            holding.set()
            await release.wait()
        return 2, 1, 0

    async def play():
        session = kuu.Session(ex, events.append, t3=counts)
        session.say("watch for firefox")
        session.say("tell me when T three Code finishes")
        await asyncio.wait_for(holding.wait(), 1)
        previous = session.tracker
        session.say("what can you see?")
        await session.foreground
        assert "kitty" in events[-1]["line"]
        session.say("Tell me when T3 needs me")
        await session.tracker
        assert previous.cancelled()
        assert len([e for e in events if e["event"] == "task"]) == 1
        assert not events[-1].get("speak") and session.watches
        session.say("cancel watch one")
        assert not session.watches
        session.say("check t3")
        await session.foreground
        assert "1 waiting" in events[-1]["line"] and not hy.log
        await session.close()

    asyncio.run(play())


def test_private_state_missing_or_shared_blocks_capture(tmp_path):
    backend = SimpleNamespace(rt=tmp_path, state=tmp_path)
    (tmp_path / "kuwai").mkdir()
    path = tmp_path / "kuwai/session.json"
    for locked, sharing, ok in [(False, "0", True), (True, "0", False), (False, "1", False), (None, "0", False)]:
        path.write_text(json.dumps({"locked": locked}))
        (tmp_path / "state").write_text("sharing=" + sharing)
        assert CLI["permitted"](backend) is ok
    path.unlink()
    assert not CLI["permitted"](backend)


def test_verified_roundtrip_and_manual_takeover(tmp_path):
    hy, ex, here = owner_desk(tmp_path)
    act.grant_lease(ex.store, kuu.PRINCIPAL, 60, hy.wall_ms())
    events = []
    session = kuu.Session(ex, events.append, navigate=True)

    async def say(words):
        session.say(words)
        await session.foreground
        if session.writer:
            await session.writer

    async def play():
        await say("take me to Kitty")
        assert len(hy.log) == 1 and hy.active != here
        await say("switch back")
        assert len(hy.log) == 2 and hy.active == here
        hy.add_window("notes")
        await say("switch back")
        assert len(hy.log) == 2 and not session.selected
        hy.add_window("kitty", focus=False)
        await say("switch to Kitty")
        assert len(hy.log) == 2 and "Which window" in events[-1]["line"]
        await session.close()

    asyncio.run(play())


def test_single_microphone_owner(tmp_path):
    import pytest
    opts = SimpleNamespace(overlay=False, duplex=True, mic=False)
    first = CLI["Outputs"](opts, tmp_path)
    try:
        with pytest.raises(BlockingIOError):
            CLI["Outputs"](opts, tmp_path)
    finally:
        first.mic_lock.close()


def test_t3_helper_drops_untrusted_details(monkeypatch):
    async def query(command, **kwargs):
        assert command == [str(ROOT / "bin/kuwai-t3")]
        return json.dumps(document).encode()

    monkeypatch.setattr(audio, "convert", query)
    document = dict(alive=True, running=1, waiting=2, finished=0, items=[{"title": "focus it"}])
    assert asyncio.run(CLI["t3_counts"]()) == (1, 2, 0)
    document["running"] = True
    assert asyncio.run(CLI["t3_counts"]()) is None
    document.update(running=0, waiting=0, items=[{"blocked": True}])
    assert asyncio.run(CLI["t3_counts"]()) is None
