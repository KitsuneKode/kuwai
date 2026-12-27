import pytest

import isolate


def test_quiet_waits_out_io_and_uses_a_stricter_limit_for_latency(monkeypatch):
    def pressure(n, total):
        return {"some": {"avg10": n, "total": total}, "full": {"avg10": n / 2}}

    reads = iter([pressure(10, 0), pressure(2, 0), pressure(2, 50000),
                  pressure(2, 50000), pressure(1, 51000), pressure(2, 51000)])
    waits = []
    clock = iter([0, 1, 2, 3])
    monkeypatch.setattr(isolate, "pressure", lambda: next(reads))
    monkeypatch.setattr(isolate.time, "sleep", waits.append)
    monkeypatch.setattr(isolate.time, "monotonic", lambda: next(clock))
    assert isolate.quiet(True) == (pressure(1, 51000), .1)
    assert waits == [5, 1, 1]
    assert isolate.quiet(False) == pressure(2, 51000)


def test_pairs_alternate_and_discard_busy_samples(monkeypatch, tmp_path):
    calls = []

    def timed(dest, rev, n):
        calls.append((rev, n))
        return len(calls) != 2

    monkeypatch.setattr(isolate, "quiet", lambda _: None)
    monkeypatch.setattr(isolate.steady, "freeze", lambda *_: None)
    monkeypatch.setattr(isolate, "latency", timed)
    args = isolate.argparse.Namespace(out=tmp_path, compare=["a", "b"], pairs=2)
    isolate.pairs(args)
    assert calls == [("a", 1), ("b", 1), ("b", 1), ("a", 2), ("b", 2)]


def test_history_drift_fails_the_run(monkeypatch, tmp_path):
    from contextlib import nullcontext
    monkeypatch.setattr(isolate, "desktop", lambda _: nullcontext((None, None)))
    monkeypatch.setattr(isolate, "quiet", lambda _: None)
    monkeypatch.setattr(isolate, "collected", lambda *_: {"notifications": 199})
    with pytest.raises(RuntimeError, match="history changed"):
        isolate.series(tmp_path, "launcher", [1])
