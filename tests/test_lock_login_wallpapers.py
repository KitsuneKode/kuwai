import json
import os
import subprocess
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]


def _env(tmp_path):
    home = tmp_path / "home"
    state = home / ".local/state"
    cfg = home / ".config"
    cache = home / ".cache"
    rt = tmp_path / "run"
    for d in (home, state, cfg, cache, rt):
        d.mkdir(parents=True, exist_ok=True)
    return {
        "PATH": os.environ.get("PATH", "/usr/bin:/bin"),
        "HOME": str(home),
        "XDG_STATE_HOME": str(state),
        "XDG_CONFIG_HOME": str(cfg),
        "XDG_CACHE_HOME": str(cache),
        "XDG_RUNTIME_DIR": str(rt),
    }


def test_kuwai_look_separate_lock_and_login_wallpapers(tmp_path):
    env = _env(tmp_path)
    img_a = tmp_path / "lock-a.png"
    img_b = tmp_path / "login-b.png"
    img_a.write_bytes(b"\x89PNG\r\n\x1a\n")
    img_b.write_bytes(b"\x89PNG\r\n\x1a\n")

    r1 = subprocess.run([str(ROOT / "bin/kuwai-look"), "set-lock-wallpaper", "--no-apply", "--target", "lock", str(img_a)],
                        env=env, capture_output=True, text=True, check=True)
    d1 = json.loads(r1.stdout)
    assert d1["lockWallpaper"] == str(img_a.resolve())
    assert d1["loginWallpaper"] == ""

    r2 = subprocess.run([str(ROOT / "bin/kuwai-look"), "set-lock-wallpaper", "--no-apply", "--target", "login", str(img_b)],
                        env=env, capture_output=True, text=True, check=True)
    d2 = json.loads(r2.stdout)
    assert d2["lockWallpaper"] == str(img_a.resolve())
    assert d2["loginWallpaper"] == str(img_b.resolve())

    r3 = subprocess.run([str(ROOT / "bin/kuwai-look"), "set-lock-wallpaper", "--no-apply", "--target", "both", str(img_b)],
                        env=env, capture_output=True, text=True, check=True)
    d3 = json.loads(r3.stdout)
    assert d3["lockWallpaper"] == str(img_b.resolve())
    assert d3["loginWallpaper"] == ""

    r4 = subprocess.run([str(ROOT / "bin/kuwai-look"), "set-lock-wallpaper", "--no-apply", "--target", "both", "--follow"],
                        env=env, capture_output=True, text=True, check=True)
    d4 = json.loads(r4.stdout)
    assert d4["lockWallpaper"] == ""
    assert d4["loginWallpaper"] == ""


def test_greeter_sync_copies_and_clears_login_wallpaper(tmp_path):
    env = _env(tmp_path)
    home = Path(env["HOME"])
    state_kw = home / ".local/state/kuwai"
    state_kw.mkdir(parents=True, exist_ok=True)
    dest = tmp_path / "greeter-dir"
    (dest / "home").mkdir(parents=True, exist_ok=True)
    env["KUWAI_GREETER_DIR"] = str(dest)

    img_lock = tmp_path / "l.jpg"
    img_login = tmp_path / "g.jpg"
    img_lock.write_bytes(b"lock-img")
    img_login.write_bytes(b"login-img")
    (state_kw / "lock-wallpaper").symlink_to(img_lock)
    (state_kw / "login-wallpaper").symlink_to(img_login)

    sync_src = (ROOT / "greeter/sync").read_text()
    assert "copy .local/state/kuwai/login-wallpaper" in sync_src
    assert 'rm -f "$H/.local/state/kuwai/login-wallpaper"' in sync_src
