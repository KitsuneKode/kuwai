from steady import regressions


def sample(**changes):
    base = dict(instances=70, watches=600, children=3, timers=300, objects=4500, running=3, fds=120,
                anon=200 * 1024, swap=0)
    return {**base, **changes}


def test_growth_counts_swap_and_ignores_warmup():
    rows = {0: sample(anon=100 * 1024), 5: sample(), 150: sample(), 200: sample(), "settled": sample()}
    rows[200].update(anon=180 * 1024, swap=20 * 1024)
    assert regressions(rows) == []
    rows[200]["swap"] += 12 * 1024
    assert "last 50 rounds" in regressions(rows)[0]


def test_idle_and_repeated_resource_limits():
    assert regressions({0: sample(instances=92)})
    for name in ("instances", "watches", "children", "timers", "objects", "running", "fds"):
        rows = {0: sample(), 5: sample(), "settled": sample()}
        rows["settled"][name] += 200
        assert regressions(rows)[0].startswith(name)


def test_interrupted_driver_stops_only_the_session_it_started(monkeypatch, tmp_path):
    import signal
    import sys
    import pytest
    import steady

    stopped = []
    previous = signal.getsignal(signal.SIGTERM)

    def cli(op, *args):
        if op == "start":
            return {"id": "test"}
        assert op == "stop"
        stopped.append(args)

    def interrupt(*args):
        handler = signal.getsignal(signal.SIGTERM)
        assert handler is signal.default_int_handler
        handler(signal.SIGTERM, None)

    monkeypatch.setattr(sys, "argv", ["steady.py", "--out", str(tmp_path)])
    monkeypatch.setattr(steady, "freeze", lambda *_: None)
    monkeypatch.setattr(steady, "cli", cli)
    monkeypatch.setattr(steady, "run", interrupt)
    with pytest.raises(KeyboardInterrupt):
        steady.main()
    assert stopped == [("test",)]
    assert signal.getsignal(signal.SIGTERM) == previous
    assert not list(tmp_path.iterdir())
