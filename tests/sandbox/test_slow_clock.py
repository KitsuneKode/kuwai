"""The film's clock: it starts at the hour you ask for, runs slower than ours, and never jumps when its pace changes."""
import importlib.util
import struct
import sys
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "lib"))
import kuwai_sandbox_session as sbx


@pytest.fixture
def staged(monkeypatch):
    spec = importlib.util.spec_from_file_location("film_stage", ROOT / "site/clips/stage.py")
    stage = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(stage)
    ours = {"ns": 5_000_000_000}
    monkeypatch.setattr(stage.time, "monotonic_ns", lambda: ours["ns"])
    return stage, ours


def test_the_hour_and_the_pace(staged):
    stage, ours = staged
    clock = stage.Clock("19:59:50")
    assert clock.until("20:00:00") == pytest.approx(10)
    clock.pace(8)
    ours["ns"] += 16_000_000_000
    assert clock.until("20:00:00") == pytest.approx(8)
    before = clock.now_ns()
    clock.pace(1)
    assert clock.now_ns() == before
    ours["ns"] += 1_000_000_000
    assert clock.until("20:00:00") == pytest.approx(7)


def test_a_turned_clock_has_passed_a_minute(staged):
    stage, _ = staged
    clock = stage.Clock("9:41:00")
    before = clock.now_ns()
    clock.turn_to("19:59:55")
    assert clock.now_ns() - before > 60 * 10 ** 9
    assert clock.until("20:00:00") == pytest.approx(5)


def test_the_page_is_whole_once_written(staged, tmp_path):
    stage, _ = staged
    clock = stage.Clock("9:41:00")
    clock.page = tmp_path / "clock"
    clock.write()
    clock.pace(8)
    turn, slow, start, at, wall = struct.unpack("<IIqqq", clock.page.read_bytes())
    assert turn % 2 == 0 and slow == 8
    assert (start, at, wall) == (clock.start, clock.at, clock.wall)


def test_the_sandbox_takes_a_clock_and_a_close_up():
    args = sbx.build_parser().parse_args(["start", "--worktree", ".", "--slow", "/some/dir", "--monitors", "3840x2160@60:5.0"])
    assert args.slow == "/some/dir"
    assert sbx.parse_monitors_spec(args.monitors)[0]["scale"] == 5.0
