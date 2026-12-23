import importlib
import subprocess
import sys
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "lib"))
Image = pytest.importorskip("PIL.Image")
pytest.importorskip("numpy")
from PIL import ImageDraw  # noqa: E402

scn = importlib.import_module("kuwai_sandbox_scenarios")
WINDOW = (10, 120, 120, 230)


def picture(window=True, panel=False, ground=60):
    px = Image.new("RGB", (400, 240), (ground, ground, ground))
    d = ImageDraw.Draw(px)
    if window:
        for y in range(125, 225, 12):
            d.text((12, y), "private words here", fill="white")
    if panel:
        d.rectangle((130, 0, 300, 100), fill="black")
        for y in range(10, 90, 12):
            d.text((140, y), "a private message", fill="white")
    return px


def test_a_clean_lock_has_no_leak():
    lock = picture(window=False, ground=30)
    got = scn.judge_lock_frames([(0, picture(panel=True)), (30, picture()), (60, lock), (90, lock)], picture(), picture(panel=True), WINDOW)
    assert got["first"] == 2 and got["leaks"] == []


def test_one_frame_of_the_panel_on_the_lock_is_a_leak():
    shown = picture(window=False, panel=True, ground=30)
    got = scn.judge_lock_frames([(0, picture(panel=True)), (30, shown), (60, picture(window=False))], picture(), picture(panel=True), WINDOW)
    assert [f["ms"] for f in got["leaks"]] == [30]


def test_a_window_that_comes_back_on_the_lock_is_a_leak():
    lock = picture(window=False)
    got = scn.judge_lock_frames([(0, picture()), (30, lock), (60, picture())], picture(), picture(panel=True), WINDOW)
    assert [f["ms"] for f in got["leaks"]] == [60]


def test_the_locks_own_notch_fading_out_is_not_a_leak():
    opened = picture(panel=True)
    faint = Image.blend(picture(window=False, ground=30), picture(window=False, panel=True, ground=30), 0.01)
    faint_text = Image.blend(picture(window=False, ground=30), picture(window=False, panel=True, ground=30), 0.2)
    got = scn.judge_lock_frames([(0, opened), (30, faint), (60, faint_text)], picture(), opened, WINDOW)
    assert [f["ms"] for f in got["leaks"]] == [60]


def test_a_clock_that_ticks_over_is_not_a_notification():
    rest, ticked, told = picture(), picture(), picture()
    ImageDraw.Draw(ticked).text((190, 4), "00:06", fill="white")
    ImageDraw.Draw(told).rectangle((80, 0, 320, 70), fill="black")
    assert scn.changed_box(rest, ticked) and scn.toast_box(rest, ticked) is None
    assert scn.toast_box(rest, told)


def test_every_case_the_lock_must_survive_is_in_the_scenario():
    assert {"launcher", "controls", "notifications", "settings", "capsule", "power", "opening"} <= set(scn.LOCK_OVER)
    assert scn.SCENARIOS["lock-over"] is scn.scenario_lock_over


def test_the_sandbox_password_is_the_sandboxes_own(tmp_path):
    ses = importlib.import_module("kuwai_sandbox_session")
    (tmp_path / "shims").mkdir()
    ses.seed_lock_password(tmp_path)
    assert {str(p.relative_to(tmp_path)) for p in tmp_path.rglob("*") if p.is_file()} == {"pam-login", "shims/lock-password"}

    def takes(word):
        return subprocess.run([str(tmp_path / "shims/lock-password")], input=(word + "\0").encode(), timeout=10, env={"PATH": "/usr/bin"}).returncode == 0
    assert takes("open") and not takes("opened") and not takes("") and not takes("OPEN")
