"""A shot is the screen's own pixels, whatever the scale, and nothing is cut off."""
import importlib.util
import sys
from pathlib import Path

import pytest

pytest.importorskip("PIL")
from PIL import Image  # noqa: E402

ROOT = Path(__file__).resolve().parents[1]
spec = importlib.util.spec_from_file_location("kuwai_shot_cut", ROOT / "lib/kuwai_shot_cut.py")
cut = importlib.util.module_from_spec(spec)
sys.modules["kuwai_shot_cut"] = cut
spec.loader.exec_module(cut)

LAPTOP = {"name": "eDP-1", "width": 2560, "height": 1440, "x": 0, "y": 360, "scale": 1.3333334, "transform": 0}
ACER = {"name": "DP-3", "width": 2560, "height": 1440, "x": 1920, "y": 0, "scale": 1, "transform": 0}


def pattern(screen):
    image = Image.new("RGB", (screen.pw, screen.ph))
    image.putdata([(x & 255, y & 255, (x >> 8) | (y >> 8) << 4) for y in range(screen.ph) for x in range(screen.pw)])
    return image


def at(pixel):
    return pixel[0] | (pixel[2] & 15) << 8, pixel[1] | (pixel[2] >> 4) << 8


@pytest.fixture(scope="module")
def taken():
    seen = {}
    def take(screen):
        key = (screen.pw, screen.ph)
        if key not in seen:
            seen[key] = pattern(screen)
        return seen[key]
    return take


def one(scale, w=1280, h=720, x=0, y=0, transform=0):
    return cut.screens_of([{"name": "A", "width": w, "height": h, "x": x, "y": y, "scale": scale, "transform": transform}])


@pytest.mark.parametrize("scale", [1, 1.25, 1.3333334, 1.5, 1.6, 1.6666666, 1.7777778, 2])
@pytest.mark.parametrize("transform", [0, 1])
def test_every_scale_gives_whole_device_pixels(taken, scale, transform):
    screens = one(scale, x=100, y=-50, transform=transform)
    [s] = screens
    whole = cut.cut(screens, cut.extent(screens), taken)
    assert whole.size == (s.pw, s.ph) == ((720, 1280) if transform else (1280, 720))
    assert at(whole.getpixel((0, 0))) == (0, 0) and at(whole.getpixel((s.pw - 1, s.ph - 1))) == (s.pw - 1, s.ph - 1)
    for x, y, w, h in ((101, -49, 1, 1), (133, -13, 77, 101), (100, -50, 3, 3), (s.x + s.w - 7, s.y + s.h - 5, 7, 5)):
        shot = cut.cut(screens, (x, y, w, h), taken)
        left, top = at(shot.getpixel((0, 0)))
        right, bottom = at(shot.getpixel((shot.width - 1, shot.height - 1)))
        k = s.pw / s.w
        assert left <= (x - s.x) * k + 1e-3 < left + 1 and top <= (y - s.y) * k + 1e-3 < top + 1, "it starts on the pixel the region starts in"
        assert right + 1 >= (x + w - s.x) * k - 1e-3 > right, "and ends with the pixel the region ends in"
        assert bottom + 1 >= (y + h - s.y) * k - 1e-3 > bottom
        assert (shot.width, shot.height) == (right - left + 1, bottom - top + 1), "with every pixel between, none blended"


def test_the_owners_desk_a_region_on_each_screen(taken):
    screens = cut.screens_of([LAPTOP, ACER])
    assert [(s.w, s.h) for s in screens] == [(1920, 1080), (2560, 1440)]
    shot = cut.cut(screens, (3, 363, 300, 150), taken)
    assert shot.size == (400, 200) and at(shot.getpixel((0, 0))) == (4, 4)
    shot = cut.cut(screens, (1920, 0, 300, 150), taken)
    assert shot.size == (300, 150) and at(shot.getpixel((299, 149))) == (299, 149)
    assert cut.cut(screens, (0, 360, 1920, 1080), taken).size == (2560, 1440)


def test_across_screens_the_sharpest_one_decides_and_nothing_is_cut(taken):
    screens = cut.screens_of([LAPTOP, ACER])
    shot = cut.cut(screens, (1620, 660, 600, 300), taken)
    assert shot.size == (800, 400)
    assert at(shot.getpixel((0, 0))[:3]) == (2160, 400), "the sharper side keeps its own pixels"
    assert at(shot.getpixel((399, 399))[:3]) == (2559, 799)
    assert abs(shot.getpixel((401, 0))[1] - (660 & 255)) <= 1, "the other one starts right beside it"
    assert min(shot.getchannel("A").getextrema()) == 255


def test_every_screen_in_one_picture_leaves_the_empty_corner_clear(taken):
    screens = cut.screens_of([LAPTOP, ACER])
    whole = cut.cut(screens, cut.extent(screens), taken)
    assert whole.size == (5973, 1920)
    assert whole.getpixel((10, 10))[3] == 0, "no screen is above the laptop"
    assert at(whole.getpixel((0, 480))[:3]) == (0, 0) and at(whole.getpixel((2559, 1919))[:3]) == (2559, 1439)
    assert whole.getpixel((5972, 1919))[3] == 255


def test_a_region_pulled_past_the_edge_is_what_the_screens_show(taken):
    screens = cut.screens_of([LAPTOP, ACER])
    assert cut.cut(screens, (4400, 1300, 500, 500), taken).size == (80, 140)
    with pytest.raises(cut.CutError):
        cut.plan(screens, (0, 0, 100, 100))


def test_three_screens_meet_without_a_gap(taken):
    screens = cut.screens_of([dict(LAPTOP, y=0), dict(ACER, width=1920, height=1080, scale=1.25), dict(ACER, name="C", x=1920, y=864, width=1920, height=1080, scale=1.5)])
    size, parts = cut.plan(screens, (1900, 800, 200, 200))
    covered = sum((p.dest[2] - p.dest[0]) * (p.dest[3] - p.dest[1]) for p in parts)
    assert len(parts) == 3 and covered == size[0] * size[1]


def test_what_hyprland_says_wrongly_is_left_out():
    assert cut.screens_of("x") == [] and cut.screens_of([{}, None, dict(ACER, scale=0), dict(ACER, mirrorOf="1"), dict(ACER, width="?")]) == []


def test_without_an_answer_grim_takes_it_as_before(monkeypatch):
    ran = []
    monkeypatch.setattr(cut, "monitors", lambda: [])
    monkeypatch.setattr(cut.os, "execvp", lambda name, argv: ran.append(argv))
    cut.main(["region", "1,2 3x4", "/nowhere/a.png"])
    cut.main(["window", "$(id)", "/nowhere/a.png"])
    assert ran == [["grim", "-g", "1,2 3x4", "/nowhere/a.png"], ["grim", "-T", "$(id)", "/nowhere/a.png"]]
    assert cut.main(["region"]) == 2


@pytest.mark.parametrize("scale", [1, 1.25, 4 / 3, 1.5, 2])
@pytest.mark.parametrize("other_on_left", [True, False])
def test_spanning_an_uneven_seam_keeps_every_native_pixel(scale, other_on_left):
    a = one(scale, 1920, 1080)[0]
    b = cut.Screen("B", -1920 if other_on_left else a.w, 0, 1920, 1080, 1920, 1080)
    x = 0 if other_on_left else a.w - 101
    _, [single] = cut.plan([a], (x, 11, 101, 157))
    (w, h), [native, other] = cut.plan([a, b], (x - 91 if other_on_left else x, 11, 192, 157))
    assert native.source == single.source
    assert native.dest[3] == other.dest[3] == h
    assert native.dest[2] - native.dest[0] + other.dest[2] - other.dest[0] == w
