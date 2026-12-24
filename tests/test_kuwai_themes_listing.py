"""kuwai-themes list: hashes what it doesn't know several at once, rewrites its hash cache only when something
was new, keeps the last listing for the Themes panel's first paint, and never waits for a thumbnail: missing ones
are listed as pending and made by one locked background run, written atomically into kuwai's own cache. All in
temporary roots."""
import fcntl
import hashlib
import importlib.machinery
import importlib.util
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]


def load(tmp_path, monkeypatch):
    loader = importlib.machinery.SourceFileLoader("themes_listing_fixture", str(ROOT / "bin/kuwai-themes"))
    spec = importlib.util.spec_from_loader("themes_listing_fixture", loader)
    m = importlib.util.module_from_spec(spec)
    loader.exec_module(m)
    home = tmp_path / "home"
    themes = home / ".config/hyde/themes"
    thumbs = home / ".cache/kuwai/wall-thumbs"
    thumbs.mkdir(parents=True)
    walls = {}
    for i, name in enumerate(["Alpha", "beta", "Gamma"]):
        d = themes / name
        (d / "wallpapers").mkdir(parents=True)
        img = d / "wallpapers" / f"w{i}.png"
        img.write_bytes(bytes([i]) * (300_000 + i))
        (d / "wall.set").symlink_to(img)
        (d / "kitty.theme").write_text(f"background #00000{i}\ncolor4 #1234{i}0\n")
        digest = hashlib.sha1(img.read_bytes()).hexdigest()
        (thumbs / (digest + ".jpg")).write_bytes(b"jpg")
        walls[name] = (str(img), digest)
    state = home / ".local/state/hyde"
    state.mkdir(parents=True)
    (state / "staterc").write_text('HYDE_THEME="Alpha"\n')
    monkeypatch.setattr(m, "HOME", str(home))
    monkeypatch.setattr(m, "THEMES", str(themes))
    monkeypatch.setattr(m, "THUMBS", str(thumbs))
    monkeypatch.setattr(m, "CACHE", str(home / ".cache/kuwai/themes.json"))
    monkeypatch.setattr(m, "LAST", str(home / ".cache/kuwai/themes-list.json"))

    def no_thumbs(*a, **k):
        raise AssertionError("made a thumbnail that already exists")
    monkeypatch.setattr(m, "connected_screen_walls", lambda *args, **kwargs: ([], {}))
    monkeypatch.setattr(m, "installed_walls", lambda root: [])
    monkeypatch.setattr(m, "can_make_thumbs", lambda: True)
    monkeypatch.setattr(m.subprocess, "run", no_thumbs)
    monkeypatch.setattr(m.subprocess, "Popen", no_thumbs)
    return m, home, walls


def test_cold_listing_hashes_in_parallel_to_the_same_names(tmp_path, monkeypatch):
    m, home, walls = load(tmp_path, monkeypatch)
    d = m.listing()
    assert [t["name"] for t in d["themes"]] == ["Alpha", "beta", "Gamma"]
    for t in d["themes"]:
        assert t["thumb"] == str(home / ".cache/kuwai/wall-thumbs" / (walls[t["name"]][1] + ".jpg"))
        assert t["thumbPending"] is False
    cache = json.loads((home / ".cache/kuwai/themes.json").read_text())
    assert sorted(cache.values()) == sorted(h for _, h in walls.values())
    assert [w["name"] for w in d["wallpapers"]] == ["w0"]


def test_warm_listing_leaves_the_cache_file_alone(tmp_path, monkeypatch):
    m, home, _ = load(tmp_path, monkeypatch)
    m.listing()
    cache = home / ".cache/kuwai/themes.json"
    before = cache.stat().st_mtime_ns
    cache.write_text(cache.read_text())          # same content, a known mtime
    stamp = cache.stat().st_mtime_ns
    m.listing()
    assert cache.stat().st_mtime_ns == stamp and stamp >= before


def test_list_keeps_the_last_listing_for_the_panel(tmp_path, monkeypatch, capsys):
    m, home, _ = load(tmp_path, monkeypatch)
    assert m.main(["list"]) == 0
    printed = capsys.readouterr().out.strip()
    kept = (home / ".cache/kuwai/themes-list.json").read_text()
    assert json.loads(kept) == json.loads(printed)
    assert json.loads(kept)["current"] == "Alpha"


def drop_thumbs(home):
    for f in (home / ".cache/kuwai/wall-thumbs").glob("*.jpg"):
        f.unlink()


def test_missing_thumbnails_are_listed_pending_and_made_in_the_background(tmp_path, monkeypatch):
    m, home, walls = load(tmp_path, monkeypatch)
    drop_thumbs(home)
    started = []
    monkeypatch.setattr(m.subprocess, "Popen", lambda argv, **kw: started.append((argv, kw)))
    d = m.listing()
    assert all(t["thumb"] == "" and t["thumbPending"] is True for t in d["themes"])
    assert d["wallpapers"][0]["thumbPending"] is True
    assert len(started) == 1, "one background run for every missing thumbnail"
    argv, kw = started[0]
    assert argv[2] == "thumbs" and sorted(set(argv[3:])) == sorted(p for p, _ in walls.values())
    assert kw["start_new_session"] is True and kw["stdin"] == m.subprocess.DEVNULL


def test_no_background_run_starts_while_one_holds_the_lock(tmp_path, monkeypatch):
    m, home, _ = load(tmp_path, monkeypatch)
    drop_thumbs(home)
    started = []
    monkeypatch.setattr(m.subprocess, "Popen", lambda argv, **kw: started.append(argv))
    with open(home / ".cache/kuwai/wall-thumbs/.lock", "a") as held:
        fcntl.flock(held, fcntl.LOCK_EX)
        d = m.listing()
        assert m.make_thumbs([p for p in m.photos()]) == 0
    assert started == []
    assert all(t["thumbPending"] for t in d["themes"])


def test_without_a_thumbnail_maker_the_picture_itself_is_the_thumbnail(tmp_path, monkeypatch):
    m, home, walls = load(tmp_path, monkeypatch)
    drop_thumbs(home)
    monkeypatch.setattr(m, "can_make_thumbs", lambda: False)
    d = m.listing()
    for t in d["themes"]:
        assert t["thumb"] == walls[t["name"]][0] and t["thumbPending"] is False


def fake_magick(calls, ok=True):
    def run(argv, **kw):
        calls.append(argv)
        out = argv[-1].split(":", 1)[1]
        assert ".tmp." in out, "written to a temporary file first"
        if ok:
            with open(out, "wb") as f:
                f.write(b"\xff\xd8jpg")

        class Done:
            returncode = 0 if ok else 1
        return Done()
    return run


def test_background_run_writes_each_thumbnail_atomically_once(tmp_path, monkeypatch):
    m, home, walls = load(tmp_path, monkeypatch)
    drop_thumbs(home)
    calls = []
    monkeypatch.setattr(m.subprocess, "run", fake_magick(calls))
    paths = [p for p, _ in walls.values()]
    assert m.make_thumbs(paths + paths) == 3
    thumbs = home / ".cache/kuwai/wall-thumbs"
    assert sorted(f.name for f in thumbs.glob("*.jpg")) == sorted(h + ".jpg" for _, h in walls.values())
    assert not list(thumbs.glob("*.tmp.*"))
    assert all("720x405^" in c and "-quality" in c and c[c.index("-quality") + 1] == "85" for c in calls)
    assert len(calls) == 3
    assert m.make_thumbs(paths) == 0
    d = m.listing()
    assert all(t["thumb"].endswith(".jpg") and not t["thumbPending"] for t in d["themes"])


def test_a_thumbnail_that_cannot_be_made_falls_back_to_the_picture_and_is_not_retried(tmp_path, monkeypatch):
    m, home, walls = load(tmp_path, monkeypatch)
    drop_thumbs(home)
    calls = []
    monkeypatch.setattr(m.subprocess, "run", fake_magick(calls, ok=False))
    m.make_thumbs([walls["Alpha"][0]])
    thumbs = home / ".cache/kuwai/wall-thumbs"
    assert not list(thumbs.glob("*.tmp.*")) and not list(thumbs.glob("*.jpg"))
    assert (thumbs / (walls["Alpha"][1] + ".failed")).exists()
    started = []
    monkeypatch.setattr(m.subprocess, "Popen", lambda argv, **kw: started.append(argv))
    d = m.listing()
    alpha = next(t for t in d["themes"] if t["name"] == "Alpha")
    assert alpha["thumb"] == walls["Alpha"][0] and alpha["thumbPending"] is False
    assert walls["Alpha"][0] not in started[0][3:]
    assert m.make_thumbs([walls["Alpha"][0]]) == 0


def test_listing_tags_the_theme_day_and_night_wallpapers_and_lists_the_pairs(tmp_path, monkeypatch):
    m, home, walls = load(tmp_path, monkeypatch)
    alpha = home / ".config/hyde/themes/Alpha"
    (alpha / "wallpapers.tsv").write_text(
        "# name\turl\tpin\tlicence\tauthor\tsource\tvariant\n"
        "w0\thttps://example.invalid/w0.png\tsha256:" + "a" * 64 + "\tPD\tNASA\thttps://example.invalid\tday\n"
    )
    monkeypatch.setattr(m, "STATE_HOME", str(tmp_path / "state"))
    d = m.listing()
    assert {w["name"]: w["variant"] for w in d["wallpapers"]} == {"w0": "day"}
    assert d["dayNight"] == {"default": {"day": "", "night": ""}, "screens": {}}


def test_daynight_hands_the_pair_to_kuwai_look(tmp_path, monkeypatch):
    m, _home, walls = load(tmp_path, monkeypatch)
    calls = []

    class Done:
        returncode = 0
    monkeypatch.setattr(m.subprocess, "run", lambda argv, **kw: calls.append(argv) or Done())
    assert m.main(["daynight", "night", walls["Alpha"][0], "--output", "DP-3"]) == 0
    assert calls[0][1:] == ["set-day-night", "night", walls["Alpha"][0], "--output", "DP-3"]
    assert m.main(["daynight", "dusk", walls["Alpha"][0]]) == 2


def test_our_own_pictures_say_which_is_for_day_and_night(tmp_path, monkeypatch):
    m, home, walls = load(tmp_path, monkeypatch)
    own = [{"path": walls[theme][0], "name": f"Paper fold, {phase}", "pack": "kuwai", "variant": phase}
           for theme, phase in (("beta", "night"), ("Gamma", "day"))]
    monkeypatch.setattr(m, "installed_walls", lambda root: own)
    listed = {w["name"]: w["variant"] for w in m.listing()["wallpapers"]}
    assert listed["Paper fold, night"] == "night" and listed["Paper fold, day"] == "day"
