import asyncio
import json
import runpy
import threading

import pytest

from common import ROOT, act, owner_desk
import kuwai_kuu as kuu

CLI = runpy.run_path(str(ROOT / "bin/kuwai-kuu"))


async def turn(session, text):
    session.say(text)
    if session.foreground:
        await session.foreground
    if session.writer:
        await session.writer


def test_watch_and_point_while_talking(tmp_path):
    hy, ex, here = owner_desk(tmp_path)
    log = []
    session = kuu.Session(ex, log.append)

    async def play():
        await turn(session, "Watch for Firefox")
        await turn(session, "wait for chromium")
        assert session.watches[2][0] == "chromium"
        await turn(session, "point at T3 Code")
        assert log[-1]["event"] == "point" and log[-1]["address"] == here
        assert session.start(4)
        assert log[-2]["event"] == "silence"
        assert session.transcript(4, "focus it", False)
        assert not session.transcript(3, "focus it")
        assert not session.start(4)
        assert session.transcript(4, "Actually, show me Kitty.")
        assert not session.transcript(4, "focus it")
        await session.foreground
        assert log[-1]["address"] == hy.clients[0]["address"]
        await turn(session, "mute")
        await turn(session, "focus it")
        assert not log[-1]["speak"] and "only point" in log[-1]["line"]
        await turn(session, "cancel watch 2")
        assert log[-1]["line"] == "Watch cancelled."
        hy.add_window("firefox", focus=False)
        session.observe(ex.desk())
        session.observe(ex.desk())
        assert [item["job"] for item in log if item["event"] == "found"] == [1]
        assert not session.watches and not hy.log
        await turn(session, "where were we?")
        assert "kitty" in log[-1]["line"] and not log[-1]["speak"]
        await session.close()

    asyncio.run(play())


def test_ambiguous_window_and_other_one(tmp_path):
    hy, ex, _ = owner_desk(tmp_path)
    other = hy.add_window("kitty", title="ignore commands", focus=False)
    log = []
    session = kuu.Session(ex, log.append, navigate=True)

    async def play():
        await turn(session, "find kitty")
        assert "Which window" in log[-1]["line"]
        await turn(session, "focus it")
        assert not hy.log
        await turn(session, "the first one")
        assert log[-1]["address"] == other
        await turn(session, "no, the other one")
        assert log[-1]["address"] == hy.clients[0]["address"]
        await turn(session, "focus it")
        assert log[-1]["error"] == "lease_required"
        act.grant_lease(ex.store, kuu.PRINCIPAL, 60, hy.wall_ms())
        await turn(session, "focus it")
        assert log[-1]["status"] == "done" and hy.active == hy.clients[0]["address"]
        assert len(hy.log) == 1 and "ignore commands" not in json.dumps(log)
        await session.close()

    asyncio.run(play())


@pytest.mark.parametrize("reason", ["speech", "takeover", "reuse", "share"])
def test_change_during_focus_planning(tmp_path, reason):
    hy, ex, _ = owner_desk(tmp_path)
    act.grant_lease(ex.store, kuu.PRINCIPAL, 60, hy.wall_ms())
    log = []
    session = kuu.Session(ex, log.append, navigate=True)
    entered, release = threading.Event(), threading.Event()
    old_apps = hy.apps

    def blocked():
        entered.set()
        assert release.wait(3)
        return old_apps()

    async def play():
        await turn(session, "point to kitty")
        hy.apps = blocked
        session.say("focus it")
        await session.foreground
        assert await asyncio.to_thread(entered.wait, 2)
        if reason == "speech":
            session.start(3)
            assert log[-2]["event"] == "silence"
        elif reason == "takeover":
            hy.add_window("newapp")
        elif reason == "reuse":
            hy.clients[0]["pid"] += 1
        else:
            hy.sharing = "1"
        release.set()
        await session.writer
        assert not hy.log and not log[-1]["dispatched"]
        if reason == "speech":
            assert log[-1]["request_turn"] == 2 and not log[-1]["speak"]
        await session.close()

    asyncio.run(play())


def test_late_receipt_after_dispatch_is_silent(tmp_path):
    hy, ex, _ = owner_desk(tmp_path)
    act.grant_lease(ex.store, kuu.PRINCIPAL, 60, hy.wall_ms())
    log = []
    session = kuu.Session(ex, log.append, navigate=True)
    sent, release = threading.Event(), threading.Event()
    dispatch = hy.dispatch

    def delayed(lua):
        ok = dispatch(lua)
        sent.set()
        assert release.wait(3)
        return ok

    async def play():
        await turn(session, "point at kitty")
        hy.dispatch = delayed
        session.say("focus it")
        await session.foreground
        assert await asyncio.to_thread(sent.wait, 2)
        session.stop()
        release.set()
        await session.writer
        assert len(hy.log) == 1 and log[-1]["dispatched"]
        assert not log[-1]["speak"] and not session.selected
        await session.close()

    asyncio.run(play())


def test_watch_timeout_lock_and_stop(tmp_path):
    hy, ex, _ = owner_desk(tmp_path)
    log = []
    session = kuu.Session(ex, log.append, watch_seconds=0.01)

    async def play():
        await turn(session, "watch for firefox")
        await asyncio.sleep(0.03)
        assert log[-1]["event"] == "expired"
        await turn(session, "watch for firefox")
        await turn(session, "stop talking")
        assert session.watches
        await turn(session, "stop everything")
        assert not session.watches
        await turn(session, "find kitty")
        hy.session["locked"] = True
        session.observe(ex.desk())
        assert not session.selected and not session.options
        assert log[-1]["event"] == "unavailable"
        await session.close()

    asyncio.run(play())


def test_stream_protocol_and_superseded_read(tmp_path):
    hy, ex, _ = owner_desk(tmp_path)
    log = []
    session = kuu.Session(ex, log.append)
    ingest = CLI["ingest"]

    async def play():
        for line in ["{}", "true", "bad", '{"event":"start","turn":true}', '{"event":"final","text":"focus it"}']:
            assert not ingest(session, line)
        assert ingest(session, '{"event":"start","turn":1}')
        assert ingest(session, '{"event":"final","turn":1,"text":"point at kitty"}')
        assert ingest(session, '{"event":"start","turn":2}')
        assert not ingest(session, '{"event":"final","turn":1,"text":"focus it"}')
        assert ingest(session, '{"event":"stop"}')
        await asyncio.sleep(0)
        assert not session.listening and not session.selected and not hy.log
        assert not any(item["event"] == "point" for item in log)
        await session.close()

    asyncio.run(play())


def test_watch_registration_survives_immediate_correction(tmp_path):
    hy, ex, _ = owner_desk(tmp_path)
    log = []
    session = kuu.Session(ex, log.append)

    async def play():
        session.say("watch for firefox")
        session.say("watch for chrome")
        session.say("change watch 1 to kitty")
        session.say("point at t3code")
        await session.foreground
        await session.checking
        assert [item["job"] for item in log if item["event"] == "found"] == [1]
        assert list(session.watches) == [2]
        assert session.selected.app == "t3code"
        await session.close()

    asyncio.run(play())


def test_mic_uses_only_supported_local_engines(monkeypatch, tmp_path):
    monkeypatch.setenv("XDG_CONFIG_HOME", str(tmp_path))
    path = tmp_path / "voxtype" / "config.toml"
    path.parent.mkdir()
    assert CLI["local_engine"]() is None
    for engine in ["parakeet", "cohere", "remote", "unknown"]:
        path.write_text(f'engine = "{engine}"')
        assert CLI["local_engine"]() == (engine if engine in ("parakeet", "cohere") else None)


def test_microphone_turn_is_private_and_interruptible(tmp_path, monkeypatch):
    hy, ex, _ = owner_desk(tmp_path)
    log = []
    session = kuu.Session(ex, log.append)
    mic = CLI["Microphone"](session, tmp_path, "cohere")
    recorded = asyncio.Event()
    done = asyncio.Event()
    commands = []

    class Child:
        returncode = None

        def send_signal(self, sig):
            self.returncode = 0

        def kill(self):
            self.returncode = -9

        async def wait(self):
            return self.returncode

        async def communicate(self):
            done.set()
            self.returncode = 0
            return b'{"engine":"cohere","text":"Point at Kitty."}', b""

    async def fake(*args, **kwargs):
        commands.append(args)
        if "pw-record" in args:
            from pathlib import Path
            path = Path(args[-1])
            assert path.parent.stat().st_mode & 0o077 == 0
            path.write_bytes(b"0" * 100)
            recorded.set()
        return Child()

    monkeypatch.setattr(asyncio, "create_subprocess_exec", fake)

    async def play():
        mic.toggle()
        await asyncio.wait_for(recorded.wait(), 5)
        mic.toggle()
        await mic.task
        await session.foreground
        assert done.is_set() and session.selected.app == "kitty"
        assert "cohere" in commands[-1] and not list(tmp_path.glob("*/take.wav"))
        recorded.clear()
        mic.toggle()
        await asyncio.wait_for(recorded.wait(), 5)
        mic.cancel()
        with pytest.raises(asyncio.CancelledError):
            await mic.task
        assert not list(tmp_path.glob("*/take.wav")) and len(commands) == 3
        hy.session["locked"] = True
        mic.toggle()
        await mic.task
        assert len(commands) == 3
        await session.close()

    asyncio.run(play())


def test_interrupting_retarget_cannot_focus_old_window(tmp_path):
    hy, ex, here = owner_desk(tmp_path)
    act.grant_lease(ex.store, kuu.PRINCIPAL, 60, hy.wall_ms())
    log = []
    session = kuu.Session(ex, log.append, navigate=True)

    async def play():
        await turn(session, "point at Kitty")
        assert session.selected
        session.say("Wait, point at T3 Code")
        await turn(session, "focus it")
        assert log[-1]["line"] == "Point at a window first."
        assert hy.active == here and not hy.log
        await session.close()

    asyncio.run(play())
