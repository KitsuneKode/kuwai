import runpy
from pathlib import Path

import pytest
from PIL import Image, ImageDraw

CHECK = runpy.run_path(str(Path(__file__).resolve().parents[2] / "bin/kuwai-render-check"))


def fixture(ratio, lines=1, reverse=False):
    image = Image.new("RGB", (round(612 * ratio), round(324 * ratio)), "black")
    paint = ImageDraw.Draw(image)
    paint.rectangle((round(306 * ratio), 0, image.width, image.height), fill="white")
    for x, ink in ((120, "white"), (414, "black")):
        for row in range(lines):
            paint.point((round(x * ratio), round(240 * ratio) + row), fill=ink)
        for value, dx in enumerate(range(-72, 145, 12)):
            gray = 255 - value * 14 if reverse else value * 14
            paint.point((round((x + dx) * ratio), round(270 * ratio)), fill=(gray,) * 3)
    return image, {"logical": [612, 324], "ratio": ratio}


@pytest.mark.parametrize("ratio", [scale for _, scale in CHECK["SCALES"]])
def test_separator_and_ramp_are_checked_in_physical_pixels(ratio):
    CHECK["inspect"](*fixture(ratio), ratio)
    for lines in (0, 2):
        with pytest.raises(ValueError, match="separator"):
            CHECK["inspect"](*fixture(ratio, lines=lines), ratio)
    with pytest.raises(ValueError, match="ramp"):
        CHECK["inspect"](*fixture(ratio, reverse=True), ratio)


def test_rescaled_capture_is_rejected():
    image, sample = fixture(2)
    with pytest.raises(ValueError, match="device scale"):
        CHECK["inspect"](image, sample, 1)
    with pytest.raises(ValueError, match="rescaled"):
        CHECK["inspect"](image.resize((612, 324)), sample, 2)


def test_incomplete_monitor_set_still_stops_its_own_session(monkeypatch):
    calls = []

    def sandbox(*args):
        calls.append(args)
        return {"id": "fixture", "outputs": []}

    probe = CHECK["mixed_scale"]
    monkeypatch.setitem(probe.__globals__, "sandbox", sandbox)
    with pytest.raises(ValueError, match="Unexpected output"):
        probe()
    assert calls[0][0] == "start"
    assert calls[1:] == [("stop", "fixture")]


def test_an_almost_invisible_channel_change_counts_once():
    before = Image.new("RGB", (3, 1))
    after = before.copy()
    after.putpixel((0, 0), (0, 0, 1))
    after.putpixel((2, 0), (32, 64, 128))
    assert CHECK["changed_pixels"](before, after) == 2


def test_qhd_panel_layout_keeps_window_and_screen_scale_separate(monkeypatch):
    import json
    outputs = [
        {"name": "external", "w": 2560, "h": 1440, "scale": 1, "hz": 200},
        {"name": "internal", "w": 2560, "h": 1440, "scale": 4/3, "hz": 165},
        {"name": "high", "w": 2880, "h": 1800, "scale": 2, "hz": 60},
    ]

    def sandbox(*args):
        if args[0] == "start":
            return {"id": "fixture", "outputs": outputs}
        if args[0] == "ipc":
            output = next(o for o in outputs if args[2] == "islandbar-" + o["name"])
            state = dict(logical=[1120, 640], screenScale=2, windowScale=output["scale"])
            return {"out": json.dumps({"rendering": state})}
        assert args == ("stop", "fixture")

    probe = CHECK["mixed_scale"]
    monkeypatch.setitem(probe.__globals__, "sandbox", sandbox)
    by_name = probe()
    assert by_name["external"]["workspace"] == [2560, 1440]
    assert by_name["internal"]["workspace"] == [1920, 1080]
    assert by_name["internal"]["screenScale"] == 2
    assert by_name["internal"]["windowScale"] == 4/3
    outputs[1]["scale"] = 2
    with pytest.raises(ValueError, match="geometry"):
        probe()
