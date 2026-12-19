"""The frame probe's timing scan: every frame is presented, untimed or aged, and gaps never span a lost frame."""
import importlib.util
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
spec = importlib.util.spec_from_file_location("kuwai_frameprobe", ROOT / "lib/kuwai_frameprobe.py")
probe = importlib.util.module_from_spec(spec)
spec.loader.exec_module(probe)


class Timing:
    def __init__(self, presented_us=0, complete=True, refresh_us=5000):
        self.p, self.c, self.r = presented_us, complete, refresh_us

    def get_complete(self):
        return self.c

    def get_presentation_time(self):
        return self.p

    def get_refresh_interval(self):
        return self.r


def fresh():
    return {"last": -1, "prev": 0, "tick": 0, "started": 0, "refresh": [],
            "out": {"refresh_ms": 5.0, "intervals_ms": [], "presented_ms": [],
                    "timings": {"presented": 0, "untimed": 0, "aged": 0}, "compositor_refresh_ms": 0.0}}


def test_presented_frames_give_gaps_and_the_compositor_refresh():
    state = fresh()
    frames = {0: Timing(1000), 1: Timing(6000), 2: Timing(11000)}
    probe.drain(state, 3, frames.get)
    probe.finish(state, 0)
    assert state["out"]["presented_ms"] == [5.0, 5.0]
    assert state["out"]["timings"] == {"presented": 3, "untimed": 0, "aged": 0}
    assert state["out"]["compositor_refresh_ms"] == 5.0


def test_an_untimed_frame_is_counted_and_breaks_the_gap():
    state = fresh()
    frames = {0: Timing(1000), 1: Timing(0), 2: Timing(11000), 3: Timing(16000)}
    probe.drain(state, 4, frames.get)
    assert state["out"]["presented_ms"] == [5.0]
    assert state["out"]["timings"]["untimed"] == 1


def test_a_pending_timing_waits_then_ages_out():
    state = fresh()
    frames = {0: Timing(1000), 1: Timing(complete=False)}
    frames.update({c: Timing(c * 5000) for c in range(2, 20)})
    probe.drain(state, 3, frames.get)
    assert state["last"] == 0, "a recent pending frame is read again next tick"
    probe.drain(state, 1 + probe.PENDING, frames.get)
    assert state["out"]["timings"]["aged"] == 1 and state["last"] == probe.PENDING
    assert state["out"]["presented_ms"] == [5.0] * (probe.PENDING - 2), "no gap spans the aged frame"


def test_frames_older_than_gtks_history_are_counted_as_aged():
    state = fresh()
    probe.drain(state, 1, {0: Timing(1000)}.get)
    probe.drain(state, 50, lambda c: Timing(c * 5000) if c >= 50 - probe.HISTORY else None)
    t = state["out"]["timings"]
    assert t["aged"] == 50 - probe.HISTORY - 1 and t["presented"] == 1 + probe.HISTORY
    assert len(state["out"]["presented_ms"]) == probe.HISTORY - 1, "no gap spans the frames GTK forgot"


def test_finish_reports_wall_seconds_and_no_refresh_when_none_came_back():
    state = fresh()
    state["started"] = 2_000_000
    out = probe.finish(state, 5_500_000)
    assert out["seconds"] == 3.5 and out["compositor_refresh_ms"] == 0.0
