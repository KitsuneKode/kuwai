"""bin/kuwai-wallcheck: the gate a wallpaper passes before kuwai offers it (docs/design/LOOKS.md).

Each rule is driven by a picture made to break it, and a calm dark picture passes them all."""
import importlib.machinery
import importlib.util
import random
import re
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

from PIL import Image, ImageDraw, ImageFilter

ROOT = Path(__file__).resolve().parents[1]
loader = importlib.machinery.SourceFileLoader("kuwai_wallcheck", str(ROOT / "bin/kuwai-wallcheck"))
spec = importlib.util.spec_from_loader("kuwai_wallcheck", loader)
wc = importlib.util.module_from_spec(spec)
loader.exec_module(wc)


def night(path, size=(2560, 1440), seed=1):
    """A calm night: a dark gradient sky, a darker ridge, a few stars."""
    w, h = size
    im = Image.new("RGB", size)
    d = ImageDraw.Draw(im)
    for y in range(h):
        v = int(40 + 50 * y / h)
        d.line([(0, y), (w, y)], fill=(v * 2 // 3, v * 2 // 3, v))
    rnd = random.Random(seed)
    d.polygon([(0, h)] + [(x, int(h * 0.7 + rnd.uniform(-60, 60))) for x in range(0, w + 1, w // 12)] + [(w, h)], fill=(14, 16, 22))
    for _ in range(80):
        x, y = rnd.randrange(w), rnd.randrange(h // 2)
        d.point((x, y), fill=(200, 200, 220))
    im.save(path)
    return path


def test_a_calm_night_passes(tmp_path):
    r = wc.check(night(tmp_path / "n.png"))
    assert r["verdict"] == "ok", r["why"]


def test_letterbox_bars_fail_but_a_black_ridge_does_not(tmp_path):
    im = Image.open(night(tmp_path / "n.png")).copy()
    ImageDraw.Draw(im).rectangle((0, 0, 2559, 160), fill=(0, 0, 0))
    im.save(tmp_path / "bars.png")
    assert wc.check(tmp_path / "bars.png")["verdict"] == "fail"
    assert wc.check(tmp_path / "n.png")["bars"] == [0.0, 0.0]


def test_a_bright_busy_top_fails(tmp_path):
    im = Image.open(night(tmp_path / "n.png")).copy()
    d = ImageDraw.Draw(im)
    for x in range(0, 2560, 40):
        d.rectangle((x, 0, x + 19, 59), fill=(250, 250, 250))
    im.save(tmp_path / "busy.png")
    r = wc.check(tmp_path / "busy.png")
    assert r["verdict"] == "fail" and any("under the island" in w for w in r["why"])


def test_a_small_picture_is_not_stretched(tmp_path):
    r = wc.check(night(tmp_path / "small.png", size=(1280, 720)))
    assert r["verdict"] == "fail" and "upscaled" in r["why"][0]
    assert wc.check(tmp_path / "small.png", skip=("size",))["verdict"] == "ok"


def test_loud_colour_is_flagged(tmp_path):
    im = Image.new("RGB", (2560, 1440), (10, 10, 14))
    ImageDraw.Draw(im).rectangle((0, 300, 2559, 1439), fill=(255, 20, 160))
    im.save(tmp_path / "loud.png")
    assert any("saturated" in w for w in wc.check(tmp_path / "loud.png")["why"])


def test_near_duplicates_fail(tmp_path):
    a = night(tmp_path / "a.png")
    Image.open(a).filter(ImageFilter.GaussianBlur(2)).resize((3000, 1688)).save(tmp_path / "b.png")
    rs = [wc.check(tmp_path / "a.png"), wc.check(tmp_path / "b.png")]
    wc.twins(rs)
    assert rs[1]["verdict"] == "fail" and "near-duplicate" in rs[1]["why"][-1]


def test_a_kuwai_theme_row_must_be_pinned_licensed_and_credited(tmp_path):
    t = tmp_path / "t"
    t.mkdir()
    (t / "theme.toml").write_text('name = "T"\ncollection = "kuwai"\naccent = "#5eead4"\n')
    (t / "wallpapers.tsv").write_text(
        "01-ok\thttps://x/a.jpg\tsha1:" + "a" * 40 + "\tCC-BY-4.0\tSomeone\thttps://p\n"
        "02-nopin\thttps://x/b.jpg\t\tCC-BY-4.0\tSomeone\thttps://p\n"
        "03-nc\thttps://x/c.jpg\tsha1:" + "b" * 40 + "\tCC-BY-NC-4.0\tSomeone\thttps://p\n"
        "04-anon\thttps://x/d.jpg\tsha1:" + "c" * 40 + "\tPD\t\thttps://p\n")
    problems = wc.check_tsv(t)
    assert len(problems) == 3
    assert "02-nopin" in problems[0] and "03-nc" in problems[1] and "04-anon" in problems[2]


def test_default_themes_and_default_wallpaper_pass_wallcheck_default():
    problems = wc.check_default(ROOT)
    assert problems == [], "\n".join(problems)
    assert wc.main(["--default", "--root", str(ROOT)]) == 0


def test_default_check_rejects_unpinned_or_bad_digest_default_wallpaper(tmp_path):
    kn = tmp_path / "themes" / "kuwai-night"
    kn.mkdir(parents=True)
    (kn / "theme.toml").write_text('schema = 1\nslug = "kuwai-night"\nname = "Kuwai Night"\naccent = "#66c7ff"\n')
    (kn / "CREDITS.txt").write_text("credits\n")
    (kn / "wallpapers.tsv").write_text("01-night\thttps://example.invalid/night.jpg\n")
    problems = wc.check_default(tmp_path)
    assert any("not pinned" in p for p in problems)
    assert any("licence" in p for p in problems)

    pic = night(tmp_path / "01-night.png")
    (kn / "wallpapers.tsv").write_text(
        "01-night\thttps://example.invalid/night.png\tsha256:" + "0" * 64 + "\tPD\tNPS\thttps://commons.wikimedia.org/wiki/File:Test\n"
    )
    bad_file = wc.check_default(tmp_path, files_dir=tmp_path)
    assert any("not the pinned one" in p for p in bad_file)

    import hashlib
    good = hashlib.sha256(pic.read_bytes()).hexdigest()
    (kn / "wallpapers.tsv").write_text(
        f"01-night\thttps://example.invalid/night.png\tsha256:{good}\tPD\tNPS\thttps://commons.wikimedia.org/wiki/File:Test\n"
    )
    assert wc.check_default(tmp_path, files_dir=tmp_path) == []


def noon(path, strip=(214, 220, 226), ground=(196, 190, 176)):
    """A calm day: a pale sky over sand."""
    im = Image.new("RGB", (2560, 1440), ground)
    ImageDraw.Draw(im).rectangle((0, 0, 2559, 700), fill=strip)
    im.save(path)
    return path


def test_a_pale_day_is_a_good_light_picture_and_a_bad_dark_one(tmp_path):
    day = noon(tmp_path / "day.png")
    assert wc.check(day, tone="light")["verdict"] == "ok"
    r = wc.check(day)
    assert r["verdict"] == "fail" and any("bright under the island" in w for w in r["why"])


def test_a_night_is_not_a_light_picture(tmp_path):
    r = wc.check(night(tmp_path / "n.png"), tone="light")
    assert r["verdict"] == "fail" and any("outside 50–90" in w for w in r["why"])


def test_the_light_island_carries_its_own_ground_so_a_dark_sky_or_an_eave_is_fine(tmp_path):
    im = Image.open(noon(tmp_path / "d.png", strip=(95, 95, 95), ground=(200, 200, 200))).copy()
    ImageDraw.Draw(im).rectangle((1900, 0, 2559, 59), fill=(4, 4, 4))
    im.save(tmp_path / "eave.png")
    assert wc.check(tmp_path / "eave.png", tone="light")["why"] == []


def test_a_see_through_light_island_would_let_a_dark_strip_spoil_its_ink(tmp_path, monkeypatch):
    dark = noon(tmp_path / "d.png", strip=(20, 20, 20), ground=(230, 230, 230))
    monkeypatch.setattr(wc, "LIGHT_ISLAND", (0.97, 0.3))
    assert any("dark ink" in w for w in wc.check(dark, tone="light")["why"])


def test_the_light_island_in_the_check_is_the_one_the_shell_draws():
    theme = (ROOT / "shell/config/Theme.qml").read_text()
    line = next(ln for ln in theme.splitlines() if "color glassIsland:" in ln)
    grey, cover = re.search(r"Qt\.rgba\((0\.97), 0\.97, 0\.97, [^)]*: (0\.\d+)\)\)", line).groups()
    assert wc.LIGHT_ISLAND == (float(grey), float(cover))


def test_dark_ink_contrast_matches_the_shell_gate():
    from rehearse import gate
    grey, cover = wc.LIGHT_ISLAND
    for picture in (40, 119, 200):
        level = wc.ImageStat.Stat(wc.lightness(Image.new("RGB", (4, 4), (picture,) * 3))).mean[0]
        ground = grey * cover + picture / 255 * (1 - cover)
        assert abs(wc.dark_ink_on(level) - gate.contrast((ground * (1 - wc.LIGHT_INK),) * 3, (ground,) * 3)) < 0.15


def test_the_two_halves_of_a_pair_may_look_alike_but_other_pictures_may_not(tmp_path):
    a = night(tmp_path / "hill-dark.png")
    for name in ("hill-light", "other-light", "copy-dark"):
        Image.open(a).save(tmp_path / f"{name}.png")
    rs = [wc.check(tmp_path / f"{n}.png") for n in ("hill-dark", "hill-light", "other-light", "copy-dark")]
    wc.twins(rs)
    assert [any("near-duplicate" in w for w in r["why"]) for r in rs] == [False, False, True, True]


def test_tone_comes_from_the_name_and_can_be_said(tmp_path, capsys):
    noon(tmp_path / "beach-light.png")
    noon(tmp_path / "beach.png")
    assert wc.main([str(tmp_path / "beach-light.png")]) == 0
    assert wc.main([str(tmp_path / "beach.png")]) == 1
    assert wc.main(["--tone", "light", str(tmp_path / "beach.png")]) == 0
    assert wc.main(["--tone", "dark", str(tmp_path / "beach-light.png")]) == 1
    assert wc.main(["--tone", "pink", str(tmp_path / "beach.png")]) == 2


def test_every_picture_that_comes_with_kuwai_passes_the_check():
    pictures = sorted((ROOT / "shell/assets/wallpapers").glob("*.webp"))
    with ThreadPoolExecutor(4) as pool:
        results = list(pool.map(lambda p: wc.check(p, tone=wc.tone_of(p)), pictures))
    wc.twins(results)
    assert {Path(r["file"]).stem: r["why"] for r in results if r["verdict"] != "ok"} == {}
