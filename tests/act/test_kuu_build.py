import asyncio
import json
import os

import pytest

from common import owner_desk
import kuwai_act as act
import kuwai_kuu as kuu
import kuwai_kuu_build as build


@pytest.mark.parametrize(("lines", "expected"), [
    (["5 runs, 9 assertions, 1 failure, 2 errors, 0 skips"], ("Minitest", 5, 3)),
    (["1 run, 2 assertions, 0 failures, 0 errors, 1 skip"], ("Minitest", 1, 0)),
    (["\x1b[32m7 examples, 0 failures, 1 pending\x1b[0m"], ("RSpec", 7, 0)),
    (["1 example, 1 failure"], ("RSpec", 1, 1)),
    (["=== 1 failed, 4 passed, 1 skipped, 2 warnings, 1 error in 60.1s (0:01:00) ==="], ("pytest", 7, 2)),
    (["3 passed in 0.21s"], ("pytest", 3, 0)),
    ([" 2 pass", " 1 skip", " 1 fail"], ("Bun", 4, 1)),
    ([" 0 pass", " 0 fail"], ("Bun", 0, 0)),
    (["3 pass", "unrelated output", "2 fail"], None),
    (["0 fail"], None),
    (["2 failed, 0 failed in 0.3s"], None),
    (["2 passed in 1.0s; retry build"], None),
    (["9" * 5000 + " examples, 0 failures"], None),
])
def test_summaries(lines, expected):
    parser = build.Summary()
    for line in lines[:-1]:
        assert parser.feed(line) is None
    assert parser.feed(lines[-1]) == expected


def setup_watch(tmp_path):
    hy, ex, _ = owner_desk(tmp_path)
    path = tmp_path / "tests.log"
    path.write_text("9 examples, 0 failures\n")
    act.grant_lease(ex.store, kuu.PRINCIPAL, 60, hy.wall_ms())
    events = []
    watcher = build.Build(path, lambda: kuu.available(ex.desk()), interval=0.005,
                          lease=lambda: kuu.session_lease(ex))
    session = kuu.Session(ex, events.append, build=watcher, watch_seconds=1)
    return session, hy, path, events


def append(path, data):
    with path.open("a") as stream:
        stream.write(data)


def test_cross_focus_watch_emits_one_quiet_result_and_forgets_it(tmp_path, monkeypatch):
    session, hy, path, events = setup_watch(tmp_path)
    monkeypatch.setattr(build, "REPORT_SECONDS", 0.05)

    async def play():
        session.say("watch my tests")
        task = session.build.task
        append(path, "Private project name\nretry build\n 2 pass\n 1 fa")
        hy.add_window("elsewhere")
        session.say("point at elsewhere")
        await session.foreground
        assert events[-1]["event"] == "point"
        session.say("where were we")
        assert "Waiting" in events[-1]["line"]
        append(path, "il\n1 example, 0 failures\n")
        await task
        assert events[-1] == dict(event="build", line="Bun reported 3 tests, 1 failed.",
                                  request_turn=1, turn=3, speak=False)
        session.say("build status")
        assert "1 failed" in events[-1]["line"]
        assert "Private" not in json.dumps(events) and not hy.log
        await asyncio.sleep(0.08)
        assert session.build.report is session.build.expiry is None
        session.say("test status")
        assert "No recent" in events[-1]["line"]
        await session.close()
    asyncio.run(play())


@pytest.mark.parametrize("change", ["locked", "sharing", "paused", "revoked", "renewed", "rotated", "truncated"])
def test_watch_ends_without_releasing_a_result(tmp_path, change):
    session, hy, path, events = setup_watch(tmp_path)
    store = session.ex.store

    async def play():
        session.say("watch my build")
        task = session.build.task
        await asyncio.sleep(0)
        if change == "locked":
            hy.session["locked"] = True
        elif change == "sharing":
            hy.sharing = "1"
        elif change == "paused":
            store.save_leases([dict(store.leases()[0], paused=True)])
        elif change == "revoked":
            act.revoke_leases(store, hy.wall_ms())
        elif change == "renewed":
            act.grant_lease(store, kuu.PRINCIPAL, 60, hy.wall_ms())
        elif change == "rotated":
            path.rename(tmp_path / "old")
        if change == "truncated":
            path.write_text("")
        else:
            append(path, "2 passed in 0.2s\n")
        await task
        assert events[-1]["event"] == "expired" and not events[-1]["speak"]
        assert session.build.status() is None and not any(e["event"] == "build" for e in events)
        await session.close()
    asyncio.run(play())


@pytest.mark.parametrize("change", ["symlink", "fifo", "directory", "owner", "locked", "no lease"])
def test_start_denied_before_open(tmp_path, monkeypatch, change):
    session, hy, path, events = setup_watch(tmp_path)
    if change == "symlink":
        session.build.path = tmp_path / "link"
        session.build.path.symlink_to(path)
    elif change == "fifo":
        session.build.path = tmp_path / "fifo"
        os.mkfifo(session.build.path)
    elif change == "directory":
        session.build.path = tmp_path
    elif change == "owner":
        uid = os.getuid()
        monkeypatch.setattr(build.os, "getuid", lambda: uid + 1)
    elif change == "locked":
        hy.session["locked"] = True
    else:
        act.revoke_leases(session.ex.store, hy.wall_ms())

    async def play():
        session.say("watch my tests")
        assert session.build.task is None and events[-1]["event"] == "reply"
        await session.close()
    asyncio.run(play())


def test_cached_result_is_not_released_after_revocation(tmp_path):
    session, hy, path, events = setup_watch(tmp_path)

    async def play():
        session.say("watch the tests")
        append(path, "5 examples, 1 failure\n")
        await session.build.task
        assert events[-1]["event"] == "build"
        act.revoke_leases(session.ex.store, hy.wall_ms())
        session.say("status")
        assert events[-1]["line"] == "Nothing pending."
        assert session.build.report is session.build.expiry is None
        await session.close()
    asyncio.run(play())


def test_revocation_during_read_suppresses_the_result(tmp_path, monkeypatch):
    session, hy, path, events = setup_watch(tmp_path)
    pread = os.pread

    def revoke(fd, size, offset):
        data = pread(fd, size, offset)
        if b"passed" in data:
            hy.session["locked"] = True
        return data

    monkeypatch.setattr(build.os, "pread", revoke)

    async def play():
        session.say("watch my tests")
        append(path, "2 passed in 0.2s\n")
        await session.build.task
        assert hy.session["locked"] and events[-1]["event"] == "expired"
        assert session.build.report is None
        await session.close()
    asyncio.run(play())


def test_replacement_cancellation_timeout_and_shutdown(tmp_path):
    session, _, path, events = setup_watch(tmp_path)

    async def play():
        session.say("watch my tests")
        append(path, "5 examples, 1 failure\n")
        first = session.build.task
        session.say("watch my tests")
        second = session.build.task
        await asyncio.sleep(0)
        assert first.cancelled() and not second.done()
        session.say("stop watching my tests")
        await asyncio.sleep(0)
        assert second.cancelled() and session.build.status() is None
        session.watch_seconds = 0.02
        session.say("tell me when the tests finish")
        await session.build.task
        assert events[-1]["event"] == "expired"
        session.say("watch my tests")
        pending = session.build.task
        await session.close()
        assert pending.cancelled() and session.build.status() is None
        assert not any(e["event"] == "build" for e in events)
    asyncio.run(play())
