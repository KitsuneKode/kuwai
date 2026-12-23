"""Offline Kuu replay and control-path timing, with no display, audio or network."""
import asyncio
import json
import statistics
import tempfile
import time
from pathlib import Path

from common import act, owner_desk
import kuwai_kuu as kuu


async def replay(folder):
    hy, ex, here = owner_desk(folder)
    act.grant_lease(ex.store, kuu.PRINCIPAL, 60, hy.wall_ms())
    events = []
    session = kuu.Session(ex, events.append, navigate=True)

    async def say(words):
        print("You   ", words)
        start = len(events)
        session.say(words)
        if session.checking:
            await session.checking
        if session.foreground:
            await session.foreground
        if session.writer:
            await session.writer
        for event in events[start:]:
            if event["line"]:
                print("Kuu   ", event["line"])

    try:
        await say("Watch for Firefox")
        await say("Watch for Chrome")
        await say("Change watch 2 to T3 Code")
        await say("Point at Kitty")
        assert hy.active == here and not hy.log
        await say("Actually, point at T3 Code")
        await say("Where were we?")
        assert list(session.watches) == [1]
        await say("Point at Kitty")
        await say("Focus it")
        assert hy.active == hy.clients[0]["address"] and len(hy.log) == 1
        await say("Switch back")
        assert hy.active == here and len(hy.log) == 2
        hy.add_window("firefox", focus=False)
        session.observe(ex.desk())
        print("Kuu   ", events[-1]["line"])
        assert not session.watches
        await say("Stop everything")
        assert not session.selected
        times = []
        for _ in range(500):
            old = session.revoked
            begin = time.perf_counter_ns()
            session.start(session.turn + 1)
            times.append((time.perf_counter_ns() - begin) / 1000)
            assert old.is_set() and events[-2]["event"] == "silence"
        print(json.dumps({"measurement": "start event to in-memory silence signal and revocation, microseconds",
                          "n": len(times), "p50": statistics.median(times),
                          "p95": statistics.quantiles(times, n=100)[94], "max": max(times)}))
    finally:
        await session.close()


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as tmp:
        asyncio.run(replay(Path(tmp)))
