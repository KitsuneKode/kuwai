import asyncio
import io
import json
import os
import runpy
import sys
from types import SimpleNamespace

import pytest

from common import ROOT, owner_desk
import kuwai_act as act
import kuwai_kuu as kuu
import kuwai_kuu_press as press
import kuwai_kuu_retry as retry
import kuwai_kuu_ground as ground
import kuwai_sight as sight
from test_kuu_atspi import Acc, desk, fake_atspi, window

CLI = runpy.run_path(str(ROOT / "bin/kuwai-kuu"))
BUTTON = sight.Item("Retry build", "button", (10, 10, 80, 22))
FAILURE = sight.Item("Build failed", "text", (10, 40, 160, 32))
SUCCESS = sight.Item("Tests passed", "text", (10, 40, 160, 32))


def make(tmp_path, monkeypatch):
    hy, ex, _ = owner_desk(tmp_path)
    hy.clients[-1]["pid"] = os.getpid()
    items = [BUTTON, FAILURE]
    events = []
    calls = []
    async def access(win):
        return list(items)
    async def activate(win, expected, verify):
        assert expected == retry.signature(win, items, "test")
        await verify()
        once.spent = True
        calls.append(win.pid)
    once = retry.Retry(os.getpid(), lambda: "test", timeout=0.5)
    reader = sight.Reader(tmp_path, True, "synthetic")
    monkeypatch.setattr(reader, "access", access)
    monkeypatch.setattr(once, "activate", activate)
    session = kuu.Session(ex, events.append, retry=once, sight=sight.Sight(reader))
    return session, hy, items, events, calls


async def say(session, words):
    session.say(words)
    if session.foreground:
        await session.foreground


@pytest.mark.parametrize("line", ["0 tests passed", "No tests passed", "tests not passed",
                                  "Test failed", "No tests passed. Build succeeded", "Tests passed?"])
def test_build_claims_need_positive_standalone_evidence(line):
    assert not retry.passed([sight.Item(line, "text", None)])
    assert not retry.passed([SUCCESS, FAILURE])
    assert not retry.passed([SUCCESS, sight.Item("1 failure", "text", None)])
    assert retry.passed([SUCCESS])


@pytest.mark.parametrize("change", ["duplicate", "label", "lease", "birth", "pid", "hidden", "succeeded"])
def test_autonomy_denies_ambiguous_or_changed_target(tmp_path, monkeypatch, change):
    session, hy, items, events, calls = make(tmp_path, monkeypatch)
    if change == "duplicate":
        items.append(BUTTON)
    if change == "label":
        items[0] = sight.Item("Retry build", "line", BUTTON.rect)
    if change == "lease":
        session.retry.lease = lambda: None
    if change == "birth":
        session.retry.created = "changed"
    if change == "pid":
        hy.clients[-1]["pid"] += 5
    if change == "hidden":
        items[0] = sight.Item("Retry build", "button", None)
    if change == "succeeded":
        items.append(SUCCESS)

    async def play():
        await say(session, "retry the build")
        assert not calls and events[-1]["status"] == "refused"
        await session.close()
    asyncio.run(play())


def test_interrupt_between_identification_and_activation(tmp_path, monkeypatch):
    session, hy, items, events, calls = make(tmp_path, monkeypatch)
    started = asyncio.Event()
    async def delay(win, button, verify):
        started.set()
        try:
            await asyncio.Future()
        except asyncio.CancelledError:
            await verify()
        calls.append("bad")
    session.retry.activate = delay

    async def play():
        session.say("retry build")
        old = session.foreground
        await asyncio.wait_for(started.wait(), 2)
        session.say("stop everything")
        await old
        assert not session.retry.pending and not calls
        assert not any(e["event"] == "dispatched" for e in events)
        await session.close()
    asyncio.run(play())


@pytest.mark.parametrize("change", ["moved", "replaced", "passed", "running", "hidden", "lease", "focus"])
def test_retry_rechecks_failure_and_control_at_dispatch(tmp_path, monkeypatch, change):
    session, hy, items, events, calls = make(tmp_path, monkeypatch)
    activate = session.retry.activate

    async def race(win, expected, verify):
        if change == "moved":
            items[0] = sight.Item(BUTTON.text, "button", (15, 10, 80, 22))
        elif change == "replaced":
            items[1] = sight.Item("Tests failed", "text", FAILURE.rect)
        elif change == "passed":
            items[1] = SUCCESS
        elif change == "running":
            items.append(sight.Item("Build running", "status", FAILURE.rect))
        elif change == "hidden":
            items[1] = sight.Item(FAILURE.text, "text", None)
        elif change == "lease":
            session.retry.lease = lambda: "renewed"
        else:
            hy.add_window("other")
        await verify()
        await activate(win, expected, verify)

    async def play():
        session.retry.activate = race
        await say(session, "retry build")
        assert not calls and events[-1]["status"] == "refused"
        await session.close()
    asyncio.run(play())


def test_retry_needs_direct_final_command_and_original_lease(tmp_path, monkeypatch):
    session, _, _, events, calls = make(tmp_path, monkeypatch)

    async def play():
        for command in ("no retry build", "wait, retry build", "click Retry build", "retry build then send"):
            await say(session, command)
        session.start(session.turn + 1)
        session.transcript(session.turn, "retry build", final=False)
        session.retry.lease = lambda: "renewed"
        session.transcript(session.turn, "retry build")
        await session.foreground
        assert not calls and events[-1]["status"] == "refused"
        await session.close()
    asyncio.run(play())


def test_standalone_press_refuses_before_access(monkeypatch):
    monkeypatch.setattr(sys, "argv", ["kuwai_kuu_press.py", str(os.getpid())])
    monkeypatch.setattr(press.live, "LiveBackend", lambda: pytest.fail("accessed desktop"))
    with pytest.raises(press.access.Unsafe):
        press.main()


@pytest.mark.parametrize("scenario", ["stale", "unconfirmed", "sent"])
def test_retry_protocol_spends_permission_at_most_once(tmp_path, monkeypatch, scenario):
    session, _, items, events, _ = make(tmp_path, monkeypatch)
    once = session.retry
    once.activate = retry.Retry.activate.__get__(once)
    expected = retry.signature(sight.current(session.ex.desk()), items, "test")
    responses = iter([b"ready " + (b"stale" if scenario == "stale" else expected) + b"\n",
                      b"" if scenario == "unconfirmed" else b"sent\n"])
    commands = []
    reaped = []

    async def readline():
        return next(responses)

    async def drain():
        assert once.spent

    async def child(*args, **kwargs):
        assert args[-1] == str(os.getpid()) and args[-2].endswith("kuwai_kuu_press.py")
        return SimpleNamespace(stdout=SimpleNamespace(readline=readline),
                               stdin=SimpleNamespace(write=commands.append, drain=drain))

    async def reap(proc):
        reaped.append(proc)

    monkeypatch.setattr(retry, "child", child)
    monkeypatch.setattr(retry, "reap", reap)

    async def play():
        await say(session, "retry build")
        assert len(reaped) == 1
        if scenario == "stale":
            assert not commands and not once.spent and events[-1]["status"] == "refused"
        else:
            if scenario == "sent":
                assert events[-1]["event"] == "dispatched"
            else:
                assert events[-1]["status"] == "unknown"
            session.say("stop everything")
            await say(session, "retry build")
            assert commands == [b"retry\n"] and once.spent and once.last is None
        await session.close()
    asyncio.run(play())


@pytest.mark.parametrize("change", ["none", "failure", "success", "disabled", "foreign", "lease", "duplicate"])
def test_press_only_activates_identical_live_failure(tmp_path, monkeypatch, change):
    hy, ex, _ = owner_desk(tmp_path)
    pid = os.getpid()
    hy.clients[-1]["pid"] = pid
    hy.rt = tmp_path
    act.grant_lease(ex.store, kuu.PRINCIPAL, 60, hy.wall_ms())
    calls = []
    button = Acc("PUSH_BUTTON", BUTTON.text, pid=pid, rect=BUTTON.rect,
                 states=("SHOWING", "ENABLED", "VISIBLE", "SENSITIVE", "FOCUSED"))
    button.get_action_iface = lambda: SimpleNamespace(
        get_n_actions=lambda: 1, get_action_name=lambda i: "click",
        do_action=lambda i: calls.append(i) or True)
    label = Acc("LABEL", FAILURE.text, rect=FAILURE.rect)
    frame = window(button, label, size=sight.current(ex.desk()).frame[2:])
    tree = desk(frame, pid=pid)
    api = fake_atspi(tree)
    api.init = lambda: None
    api.set_timeout = lambda *_: None
    for state in ("ENABLED", "VISIBLE", "SENSITIVE"):
        setattr(api.StateType, state, state)

    def change_tree():
        if change == "failure":
            label._name = "Tests failed"
        elif change == "success":
            label._name = "Build passed"
        elif change == "disabled":
            button._states.remove("ENABLED")
        elif change == "foreign":
            button._pid += 1
        elif change == "lease":
            act.revoke_leases(ex.store, hy.wall_ms())
        elif change == "duplicate":
            frame._children.append(button)

    tree.clear_cache = change_tree
    monkeypatch.setattr(press, "require_parent", lambda _: None)
    monkeypatch.setattr(press.live, "LiveBackend", lambda: SimpleNamespace(state=tmp_path, rt=tmp_path))
    monkeypatch.setattr(press.act, "Executor", lambda *_: ex)
    monkeypatch.setattr(press.access, "load_atspi", lambda: api)
    monkeypatch.setattr(sys, "argv", ["kuwai_kuu_press.py", str(pid)])
    monkeypatch.setattr(sys, "stdin", SimpleNamespace(buffer=io.BytesIO(b"retry\nretry\n")))
    try:
        press.main()
    except (press.access.Unsafe, sight.Unavailable):
        assert change != "none"
    assert calls == ([0] if change == "none" else [])


def test_one_dispatch_and_verified_result_during_followup(tmp_path, monkeypatch):
    session, hy, items, events, calls = make(tmp_path, monkeypatch)
    async def play():
        await say(session, "retry the build and watch it")
        assert calls == [os.getpid()] and events[-1]["event"] == "dispatched"
        await say(session, "status")
        items[:] = [BUTTON, SUCCESS]
        await session.retry.task
        assert events[-1]["status"] == "verified"
        assert events[-1]["request_turn"] == 1 and not events[-1]["speak"]
        await say(session, "please rerun this build")
        assert len(calls) == 1
        await session.close()
    asyncio.run(play())


@pytest.mark.parametrize("change", ["lock", "lease", "focus", "negative"])
def test_followup_never_claims_success_after_takeover(tmp_path, monkeypatch, change):
    session, hy, items, events, calls = make(tmp_path, monkeypatch)
    async def play():
        await say(session, "retry build")
        items[:] = [SUCCESS]
        if change == "lock":
            hy.session["locked"] = True
        if change == "lease":
            session.retry.lease = lambda: "replacement"
        if change == "focus":
            hy.add_window("different")
        if change == "negative":
            items.append(sight.Item("0 tests passed", "text", None))
        await session.retry.task
        assert events[-1]["status"] == "unknown" and len(calls) == 1
        await session.close()
    asyncio.run(play())


@pytest.mark.parametrize("bad", [0, -1, 3, True, 1.5, "1"])
def test_no_invented_or_ambiguous_evidence(bad):
    assert ground.evidence("which button", [BUTTON, FAILURE], {"evidence": bad}) is None
    assert ground.evidence("which button", [BUTTON, FAILURE], {"evidence": 2}) is None
    assert ground.evidence("which button", [BUTTON, BUTTON], {"evidence": 1}) is None
    assert ground.evidence("which button deletes the project", [BUTTON], {"evidence": 1}) is None


def test_block_overlaid_window_and_foreign_pixels(tmp_path):
    hy, ex, _ = owner_desk(tmp_path)
    desk = ex.desk()
    win = sight.current(desk)
    x, y, *_ = win.frame
    levels = {"3": []}
    layers = {win.monitor: {"levels": levels}}
    assert ground.unobscured(win, desk, layers)
    levels["3"].append(dict(x=x, y=y, w=160, h=80, namespace="notification"))
    assert not ground.unobscured(win, desk, layers)
    levels["3"].clear()
    hy.add_window("cover", wid=win.workspace, focus=False)
    assert not ground.unobscured(win, ex.desk(), layers)


@pytest.mark.parametrize("mutate", [True, False])
def test_vision_is_read_only_and_rechecks_evidence(tmp_path, monkeypatch, mutate):
    session, hy, items, events, calls = make(tmp_path, monkeypatch)
    session.read_aloud = True
    async def layers(*args):
        pass
    async def capture(win):
        return b"\x89PNG\r\n\x1a\nfixture"
    async def model(argv, data, timeout):
        assert "Retry build" in data.decode(errors="ignore")
        if mutate:
            items[0] = sight.Item("Retry build", "button", (40, 20, 80, 22))
        return json.dumps({"answer": "Retry the build", "evidence": 1}).encode()
    session.sight.reader.check_layers = layers
    session.sight.reader.capture = capture
    monkeypatch.setattr(sight, "convert", model)

    async def play():
        await say(session, "which button reruns the tests?")
        assert not calls and not hy.log
        if mutate:
            assert events[-1]["event"] == "reply" and "changed" in events[-1]["line"]
        else:
            assert events[-1]["rect"] == list(BUTTON.rect) and not events[-1]["speak"]
            assert events[-1]["untrusted"]
        await session.close()
    asyncio.run(play())


@pytest.mark.parametrize("aloud", [False, True])
def test_screen_speech_opt_in_including_duplex(tmp_path, monkeypatch, aloud):
    session, _, items, events, calls = make(tmp_path, monkeypatch)
    items.append(sight.Item("retry build", "text", (10, 80, 80, 22)))
    spoken = []
    output = CLI["Outputs"](SimpleNamespace(overlay=False, speak=False, events=True), tmp_path)
    output.duplex = SimpleNamespace(speak=spoken.append, silence=lambda: None)
    session.read_aloud = aloud

    def emit(event):
        events.append(event)
        output(event)

    async def play():
        session.emit = emit
        await say(session, "read this window")
        assert events[-1]["untrusted"] and events[-1]["speak"] is aloud
        assert spoken == ([events[-1]["line"]] if aloud else [])
        assert not calls
        session.say("mute")
        await say(session, "read the error")
        assert events[-1]["untrusted"] and not events[-1]["speak"]
        session.say("unmute")
        assert spoken[-1] == "Voice on."
        await session.close()
    asyncio.run(play())


def test_cli_vision_and_explicit_read_aloud(monkeypatch):
    seen = []

    async def run(args, library):
        seen.append((args.vision, args.read_aloud))

    main = CLI["main"]
    monkeypatch.setitem(main.__globals__, "run", run)
    for extra in ([], ["--read-aloud"]):
        monkeypatch.setattr(sys, "argv", ["kuwai-kuu", "--screen", "--vision", "fixture", "--speak", *extra])
        assert main() == 0
    assert seen == [("fixture", False), ("fixture", True)]
    for bad in (["--read-aloud"], ["--screen", "--read-a"]):
        monkeypatch.setattr(sys, "argv", ["kuwai-kuu", *bad])
        with pytest.raises(SystemExit) as error:
            main()
        assert error.value.code == 2


def test_identical_ocr_miss_reuses_no_text(tmp_path, monkeypatch):
    session, _, items, _, _ = make(tmp_path, monkeypatch)
    calls = []
    async def crop(*args):
        return b"\x89PNG\r\n\x1a\nfixture"
    async def no_layers(*args):
        pass
    async def ocr(*args, **kwargs):
        calls.append(True)
        return b'{"items":[]}'
    monkeypatch.setattr(sight,"convert",ocr)
    session.sight.reader.capture = crop
    session.sight.reader.check_layers = no_layers
    async def play():
        await say(session, "find orange")
        await say(session, "find orange")
        assert len(calls) == 1
        await say(session, "find blue")
        assert len(calls) == 2
        await session.close()
    asyncio.run(play())
