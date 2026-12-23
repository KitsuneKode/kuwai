"""kuwai-wallstep: a key steps wallpapers, live wallpapers and screensaver styles, wrapping round."""
import json
import os
import shutil
import subprocess
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]


def setup(tmp_path, themes_json, live_names, last=""):
    bin_ = tmp_path / "kuwai" / "bin"
    bin_.mkdir(parents=True)
    shutil.copy(ROOT / "bin/kuwai-wallstep", bin_ / "kuwai-wallstep")
    log = tmp_path / "log"
    stub = lambda name, body: ((bin_ / name).write_text("#!/bin/sh\n" + body), (bin_ / name).chmod(0o755))
    themed = themes_json.get("backend") != "look"
    (bin_ / "kuwai-themes").write_text(f"def hyde_here(): return {themed}\ndef walls(): return {themes_json!r}\n")
    (bin_ / "kuwai-look").write_text(f"def cmd_walls(): return {themes_json!r}\n")
    stub("kuwai-wall", f'[ "$1" = list ] && printf "%s\\n" {" ".join(live_names)}; echo "wall $*" >> {log}\n')
    settings = tmp_path / "home/.config/kuwai/settings.json"
    settings.parent.mkdir(parents=True)
    stub("kuwai-settings", f'''[ "$1" = set ] && printf '{{"%s":"%s"}}' "$2" "$3" > {settings}\n''')
    stub("qs", f'echo "qs $*" >> {log}\n')
    home = tmp_path / "home"
    (home / ".local/state/live-wallpaper").mkdir(parents=True)
    (home / ".local/state/live-wallpaper/last").write_text(last)
    env = dict(LANG="C.UTF-8", HOME=str(home), PATH=f"{bin_}:{os.environ['PATH']}", XDG_STATE_HOME=str(home / ".local/state"), XDG_RUNTIME_DIR=str(tmp_path))
    return bin_, log, env


def test_wallpapers_step_and_wrap(tmp_path):
    walls = [{"path": f"/w/{n}.jpg", "current": n == "c"} for n in "abc"]
    bin_, log, env = setup(tmp_path, {"hyde": True, "wallpapers": walls}, [])
    assert subprocess.run([str(bin_ / "kuwai-wallstep"), "still", "next"], env=env, timeout=30).returncode == 0
    assert "wallfx play /w/a.jpg" in log.read_text(), "after the last comes the first"
    subprocess.run([str(bin_ / "kuwai-wallstep"), "still", "prev"], env=env, timeout=30)
    assert log.read_text().splitlines()[-1].endswith("wallfx play /w/c.jpg"), "back from where you just went, not from where HyDE still says"


def test_native_wallstep_steps_the_native_gallery(tmp_path):
    bin_, log, env = setup(tmp_path, {"hyde": False, "backend": "look", "wallpapers": [{"path": "/w/current.jpg", "current": True}, {"path": "/w/native.jpg"}]}, [])
    assert subprocess.run([str(bin_ / "kuwai-wallstep"), "still", "next"], env=env, timeout=30).returncode == 0
    assert "wallfx play /w/native.jpg" in log.read_text()


def test_live_and_saver_step(tmp_path):
    bin_, log, env = setup(tmp_path, {"hyde": False, "wallpapers": []}, ["1-a.mp4", "2-b.mp4"], last="/lib/2-b.mp4")
    subprocess.run([str(bin_ / "kuwai-wallstep"), "live", "next"], env=env, timeout=30)
    assert "qs ipc -p" in log.read_text() and "call wallfx live 1-a.mp4" in log.read_text(), "the shell plays the change into it"
    assert "wall play" not in log.read_text()
    settings = tmp_path / "home/.config/kuwai/settings.json"
    settings.write_text('{"screensaverStyle": "dusk"}')
    subprocess.run([str(bin_ / "kuwai-wallstep"), "saver", "prev"], env=env, timeout=30)
    assert json.loads(settings.read_text())["screensaverStyle"] == "still"
    assert "moment say Screensaver: Still" in log.read_text()


def test_quick_steps_count_from_the_last_request_not_the_lagging_current(tmp_path):
    walls = [{"path": f"/w/{n}.jpg", "current": n == "a"} for n in "abcd"]
    bin_, log, env = setup(tmp_path, {"hyde": True, "wallpapers": walls}, [])
    for _ in range(2):
        subprocess.run([str(bin_ / "kuwai-wallstep"), "still", "next"], env=env, timeout=30)
    plays = [l for l in log.read_text().splitlines() if "wallfx play" in l]
    assert plays[0].endswith("/w/b.jpg") and plays[1].endswith("/w/c.jpg"), plays


def test_only_the_newest_wallpaper_apply_runs(tmp_path):
    import re
    src = (ROOT / "bin/kuwai-themes").read_text()
    script = re.search(r"script = '([^']+)'", src).group(1)
    lib = tmp_path / "wallpaper.sh"
    out = tmp_path / "applied"
    lib.write_text(f'#!/bin/sh\nsleep 0.3; echo "$2" >> {out}\n')
    lib.chmod(0o755)
    lock = tmp_path / "kuwai-wallpaper.lock"
    procs = []
    for n in ("one", "two", "three", "four"):
        procs.append(subprocess.Popen(["sh", "-c", script, "kuwai-themes", str(lock), str(lib), n]))
        import time
        time.sleep(0.05)
    for p in procs:
        p.wait(timeout=10)
    applied = out.read_text().split()
    assert applied[-1] == "four" and len(applied) <= 2, applied


def test_presses_at_the_same_moment_each_take_one_step(tmp_path):
    walls = [{"path": f"/w/{n}.jpg", "current": n == "a"} for n in "abcdef"]
    bin_, log, env = setup(tmp_path, {"hyde": True, "wallpapers": walls}, [])
    procs = [subprocess.Popen([str(bin_ / "kuwai-wallstep"), "still", "next"], env=env) for _ in range(3)]
    for p in procs:
        p.wait(timeout=30)
    plays = [l.split()[-1] for l in log.read_text().splitlines() if "wallfx play" in l]
    assert plays == ["/w/b.jpg", "/w/c.jpg", "/w/d.jpg"], plays


def test_a_daemon_started_by_the_apply_never_keeps_the_lock(tmp_path):
    import re, time
    src = (ROOT / "bin/kuwai-themes").read_text()
    script = re.search(r"script = '([^']+)'", src).group(1)
    lib = tmp_path / "wallpaper.sh"
    pidf = tmp_path / "daemon.pid"
    lib.write_text(f"#!/bin/sh\nsetsid sleep 30 </dev/null >/dev/null 2>&1 &\necho $! > {pidf}\nexit 0\n")
    lib.chmod(0o755)
    lock = tmp_path / "kuwai-wallpaper.lock"
    subprocess.run(["sh", "-c", script, "kuwai-themes", str(lock), str(lib), "one"], timeout=10)
    start = time.time()
    r = subprocess.run(["flock", "-w", "2", str(lock), "true"], timeout=10)
    assert r.returncode == 0 and time.time() - start < 1.5, "a background daemon from HyDE held the wallpaper lock"
    os.kill(int(pidf.read_text()), 15)


def gallery_env(tmp_path):
    home = tmp_path / "home"
    return home, {"HOME": str(home), "PATH": "/usr/bin:/bin", "LANG": "C.UTF-8", "XDG_RUNTIME_DIR": str(tmp_path)}


def stepped(env, *args):
    out = subprocess.run([str(ROOT / "bin" / args[0]), *args[1:]], env=env, timeout=60, capture_output=True, text=True, check=True)
    return [(w["path"], bool(w["current"])) for w in json.loads(out.stdout)["wallpapers"]]


def test_the_quick_listing_has_the_gallerys_wallpapers_in_its_order(tmp_path):
    home, env = gallery_env(tmp_path)
    walls = home / ".config/hyde/themes/Dusk/wallpapers"
    walls.mkdir(parents=True)
    for name in ("b.png", "A.jpg", "c.webp", "notes.txt"):
        (walls / name).write_bytes(b"x")
    (home / ".local/lib/hyde").mkdir(parents=True)
    (home / ".local/lib/hyde/globalcontrol.sh").write_text("")
    (home / ".local/state/hyde").mkdir(parents=True)
    (home / ".local/state/hyde/staterc").write_text('HYDE_THEME="Dusk"\n')
    (home / ".cache/hyde").mkdir(parents=True)
    (home / ".cache/hyde/wall.set").symlink_to(walls / "b.png")
    quick = stepped(env, "kuwai-themes", "walls")
    assert quick == stepped(env, "kuwai-themes", "list")
    assert [Path(p).name for p, shown in quick if shown] == ["b.png"]


def test_the_quick_native_listing_matches_the_gallery(tmp_path):
    home, env = gallery_env(tmp_path)
    folder = home / "Pictures/Wallpapers"
    folder.mkdir(parents=True)
    for name in ("one.png", "two.jpg"):
        (folder / name).write_bytes(b"x")
    state = home / ".local/state/kuwai"
    state.mkdir(parents=True)
    (state / "wallpaper").symlink_to(folder / "two.jpg")
    assert stepped(env, "kuwai-themes", "walls") == stepped(env, "kuwai-look", "list")


def test_a_live_wallpaper_with_a_space_in_its_name_is_one_wallpaper(tmp_path):
    bin_, log, env = setup(tmp_path, {"wallpapers": []}, ["1-a.mp4", "'2-my film.mp4'"], last="/lib/1-a.mp4")
    subprocess.run([str(bin_ / "kuwai-wallstep"), "live", "next"], env=env, timeout=30)
    assert "call wallfx live 2-my film.mp4" in log.read_text()
