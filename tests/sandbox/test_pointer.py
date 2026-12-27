"""The sandbox pointer: where it lands, the one seat device, and how a miss is judged.

Without a sandbox: Hyprland's absolute mapping is replayed in Python, the seat
pointer and the probe surface run against fakes. The real-compositor proof is
`kuwai-sandbox-session selftest` (tests/sandbox/test_e2e.py, KUWAI_SBX_E2E=1).
"""
import math
import struct
import sys
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "lib"))
import kuwai_probe_surface as probe_surface  # noqa: E402
import kuwai_sandbox_scenarios as scenarios  # noqa: E402
import kuwai_sandbox_session as sbx  # noqa: E402
import kuwai_vinput as vinput  # noqa: E402


def hyprland_maps(pos, span, extent):
    return extent * (pos / span)


@pytest.mark.parametrize("extent", [1920, 1536, 4096, 1092.8, 853.3333333333334, 2560])
def test_absolute_motion_lands_on_the_pixel_it_names(extent):
    for v in list(range(0, int(extent), 7)) + [int(extent) - 1, 187, 186.5, 0.25]:
        pos, span = vinput.abs_units(v, extent)
        mapped = hyprland_maps(pos, span, extent)
        assert math.floor(mapped) == math.floor(v), (v, extent, mapped)
        assert abs(mapped - v) < 1 / 256, (v, extent, mapped)


def test_plain_integer_extents_floor_to_the_pixel_before():
    misses = [v for v in range(1080) if math.floor(hyprland_maps(v, 1080, 1080)) != v]
    assert misses, "the old encoding was exact here; the guard in abs_units is no longer needed"


def test_absolute_motion_is_clamped_to_the_layout():
    assert vinput.abs_units(-5, 1920) == (0, 1920000)
    assert vinput.abs_units(5000, 1920) == (1920000, 1920000)


def test_monitor_bbox_is_hyprlands_logical_box():
    dual = [
        {"name": "HEADLESS-1", "x": 0, "y": 0, "width": 1920, "height": 1200, "scale": 1.25},
        {"name": "HEADLESS-2", "x": 1536, "y": 0, "width": 2560, "height": 1440, "scale": 1},
        {"name": "WAYLAND-1", "x": -1, "y": -1, "width": 1280, "height": 720, "scale": 2, "disabled": True},
    ]
    assert sbx._monitor_bbox(dual) == (0.0, 0.0, 4096.0, 1440.0)
    odd = [{"x": 0, "y": 0, "width": 1366, "height": 768, "scale": 1.25}]
    assert sbx._monitor_bbox(odd) == (0.0, 0.0, 1092.8, 614.4)
    turned = [{"x": 0, "y": 0, "width": 1920, "height": 1080, "scale": 1, "transform": 1}]
    assert sbx._monitor_bbox(turned) == (0.0, 0.0, 1080.0, 1920.0)


class FakePointer:
    made = []

    def __init__(self, socket_path, timeout=3.0):
        self.socket_path = socket_path
        self.closed = False
        self.broken = False
        FakePointer.made.append(self)

    def close(self):
        self.closed = True


@pytest.fixture
def fake_pointer(monkeypatch):
    FakePointer.made = []
    monkeypatch.setattr(vinput, "VirtualPointer", FakePointer)
    return FakePointer


def test_seat_pointer_is_one_device_for_every_command(fake_pointer):
    seat = vinput.SeatPointer("/run/k/wayland-1")
    seat.plug()
    seen = [seat.run(lambda vp: vp) for _ in range(5)]
    assert len(fake_pointer.made) == 1
    assert all(vp is fake_pointer.made[0] for vp in seen)
    assert not fake_pointer.made[0].closed


def test_seat_pointer_reopens_a_broken_connection_once(fake_pointer):
    seat = vinput.SeatPointer("/run/k/wayland-1")
    seat.plug()

    def act(vp):
        if vp is fake_pointer.made[0]:
            raise OSError("socket closed")
        return "sent"

    assert seat.run(act) == "sent"
    assert len(fake_pointer.made) == 2 and fake_pointer.made[0].closed

    def always(vp):
        raise vinput.VirtualPointerError("compositor gone")

    with pytest.raises(vinput.VirtualPointerError):
        seat.run(always)


class Wire:
    def __init__(self):
        self.sent = []

    def __call__(self, oid, opcode, payload=b"", fds=None):
        self.sent.append((oid, opcode, payload))


def make_probe():
    p = probe_surface.Probe.__new__(probe_surface.Probe)
    p.next_id = 10
    p.handlers = {}
    p.pointer = None
    p.seat = 5
    p.surface = 7
    p.lines = []
    p.emit = lambda kind, **f: p.lines.append({"ev": kind, **f})
    p.send = Wire()
    return p


def test_probe_drops_and_regains_its_pointer_like_qt():
    p = make_probe()
    p.on_seat(0, struct.pack("<I", 1))
    pointer = p.pointer
    assert pointer is not None and p.send.sent[-1] == (5, 0, struct.pack("<I", pointer))
    p.on_seat(0, struct.pack("<I", 0))
    assert p.pointer is None and p.send.sent[-1] == (pointer, 1, b"")
    p.on_seat(0, struct.pack("<I", 3))
    assert p.pointer not in (None, pointer)
    assert [ln["pointer"] for ln in p.lines if ln["ev"] == "seat"] == [True, False, True]


def test_probe_reports_surface_local_coordinates():
    p = make_probe()
    p.on_pointer(0, struct.pack("<IIii", 1, 7, 12 * 256, 9 * 256))
    p.on_pointer(2, struct.pack("<Iii", 0, 120 * 256 + 128, 80 * 256))
    p.on_pointer(3, struct.pack("<IIII", 2, 0, 0x110, 1))
    assert p.lines == [
        {"ev": "enter", "mine": True, "x": 12.0, "y": 9.0},
        {"ev": "motion", "x": 120.5, "y": 80.0},
        {"ev": "button", "button": 0x110, "pressed": True},
    ]


def reader_with(events):
    r = sbx._ProbeReader.__new__(sbx._ProbeReader)
    r.events = list(events)
    return r


def test_a_fresh_wl_pointer_entering_at_minus_one_is_a_miss():
    r = reader_with([{"ev": "seat", "pointer": True}, {"ev": "enter", "x": -1.0, "y": -1.0}, {"ev": "button", "pressed": True}])
    seen = r.press_at(0)
    assert seen == (-1.0, -1.0)
    assert sbx._pointer_err(seen, (61, 133)) == 134.0


def test_losing_the_seat_pointer_forgets_where_it_was():
    r = reader_with([{"ev": "enter", "x": 12.0, "y": 9.0}, {"ev": "seat", "pointer": False}])
    assert r.believed() is None
    assert sbx._pointer_err(r.believed(), (12, 9)) is None
    assert r.press_at(0) == "no-press"


def test_a_press_is_judged_where_the_client_last_saw_the_pointer():
    r = reader_with([
        {"ev": "enter", "x": 0.0, "y": 0.0},
        {"ev": "motion", "x": 179.0, "y": 31.0},
        {"ev": "button", "pressed": True},
        {"ev": "button", "pressed": False},
    ])
    assert sbx._pointer_err(r.press_at(1), (180, 30)) == 1.0
    assert sbx._pointer_err(r.press_at(1), (183, 30)) == 4.0


def test_selftest_targets_stay_inside_the_probe_surface():
    _x, _y, w, h = sbx.POINTER_PROBE_RECT
    for tx, ty in sbx.POINTER_PROBE_TARGETS + ((180, 30),):
        assert 0 <= tx < w and 0 <= ty < h
    assert sbx.POINTER_TOLERANCE_PX == 2.0


def test_selftest_and_scenario_are_commands():
    parser = sbx.build_parser()
    args = parser.parse_args(["selftest", "k7q2", "--output", "HEADLESS-2"])
    assert (args.cmd, args.id, args.output, args.tolerance) == ("selftest", "k7q2", "HEADLESS-2", 2.0)
    args = parser.parse_args(["scenario", "notch", "--monitors", "1920x1200@60:1.5"])
    assert (args.cmd, args.name, args.id, args.monitors) == ("scenario", "notch", None, "1920x1200@60:1.5")


def test_unknown_scenario_starts_nothing(monkeypatch):
    monkeypatch.setattr(scenarios.Sandbox, "call", lambda *a, **k: pytest.fail("no sandbox call expected"))
    res = scenarios.run("no-such-thing")
    assert res["ok"] is False and res["error"]["code"] == "no_such_scenario"
    assert set(scenarios.SCENARIOS) >= {"notch", "bluetooth-forget", "hover-cards"}


def test_bud_is_aimed_where_it_shows_beside_the_island():
    class Sb:
        def dump(self):
            return {"frameBox": [451, 0, 218, 34]}

        def bar_origin(self):
            return 400.0, 0.0, 1120.0, 72.0

    assert scenarios._bud_point(Sb(), [440, 1, 32, 32]) == (845.5, 17.0)


def test_a_two_finger_swipe_is_a_touchpads_and_adds_up(monkeypatch):
    sent = []
    pointer = object.__new__(vinput.VirtualPointer)
    pointer.vp_id = 9
    pointer.sock = type("Sock", (), {"sendall": lambda self, raw: sent.append(raw)})()
    monkeypatch.setattr(vinput.VirtualPointer, "_roundtrip", lambda self: None)
    assert pointer.swipe(160, duration_ms=16) == 2
    ops, moved = [], 0
    raw = b"".join(sent)
    while raw:
        _, head = struct.unpack("<II", raw[:8])
        size, op, body = head >> 16, head & 0xFFFF, raw[8:head >> 16]
        ops.append(op)
        if op == 5:
            assert struct.unpack("<I", body) == (1,), "from fingers, not a wheel"
        if op == 3:
            _, axis, value = struct.unpack("<IIi", body)
            assert axis == 1
            moved += value / 256
        raw = raw[size:]
    assert moved == 160
    assert ops == [3, 5, 4, 3, 5, 4, 6, 5, 4], "it ends with the fingers lifted"


def test_a_push_moves_by_distance_and_lets_the_button_go():
    sent = []

    class Sock:
        def sendall(self, data):
            sent.append(data)

    pointer = vinput.VirtualPointer.__new__(vinput.VirtualPointer)
    pointer.sock, pointer.vp_id = Sock(), 7
    pointer._roundtrip = lambda: None
    assert pointer.push(-300, 40, duration_ms=20, button_name="left") == 5
    moves, buttons = [], []
    for data in sent:
        opcode = struct.unpack("<I", data[4:8])[0] & 0xFFFF
        if opcode == 0:
            _, dx, dy = struct.unpack("<Iii", data[8:20])
            moves.append((dx / 256, dy / 256))
        elif opcode == 2:
            buttons.append(struct.unpack("<III", data[8:20])[2])
    assert moves == [(-60, 8)] * 5
    assert buttons == [1, 0]


@pytest.mark.parametrize("side,dx,dy", [("left", -1, 0), ("right", 1, 0), ("top", 0, -1), ("bottom", 0, 1)])
def test_edge_needs_continued_pressure_not_arrival_or_a_glance(side, dx, dy):
    from kuwai_edges import Push

    push = Push(side)
    assert not push.move(0, 100 * dx, 100 * dy)
    assert not push.move(4000, 10 * dx, 10 * dy)
    assert not push.move(8000, dy, dx)
    assert not push.move(12000, 20 * dx, 20 * dy)
    assert not push.move(220000, 20 * dx, 20 * dy)
    assert not push.move(224000, 6 * dx, 6 * dy)
    assert push.move(228000, 6 * dx, 6 * dy)
    assert not push.move(232000, 20 * dx, 20 * dy)
