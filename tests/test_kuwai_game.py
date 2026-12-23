import json
import subprocess
from pathlib import Path

GAME = Path(__file__).resolve().parents[1] / "bin/kuwai-game"


def test_launch_and_limit(tmp_path):
    hud = tmp_path / "mangohud"
    hud.write_text('#!/bin/sh\nprintf "%s\\n" "$MANGOHUD_CONFIGFILE" "$__VK_LAYER_NV_optimus" "$@"\n')
    hud.chmod(0o755)
    env = {"HOME": str(tmp_path), "PATH": f"{tmp_path}:/usr/bin", "SteamAppId": "730"}

    def call(*args):
        return subprocess.check_output([GAME, *args], text=True, env=env, timeout=5)

    assert json.loads(call("limit", "steam_app_730"))["limit"] == 60
    assert not json.loads(call("hud", "steam_app_730"))["hud"]
    assert json.loads(call("status", "steam_app_731"))["limit"] == 0
    result = call("run", "--gpu", "nvidia", "--", "/games/My Game", "$HOME; false").splitlines()
    assert result[1:] == ["NVIDIA_only", "/games/My Game", "$HOME; false"]
    saved = Path(result[0])
    assert saved.is_relative_to(tmp_path)
    assert "fps_limit=60\nno_display" in saved.read_text()
    assert call("run", "--no-hud", "--", "/usr/bin/echo", "no hud") == "no hud\n"


def test_shot_requires_same_game_and_screen_and_no_lock(tmp_path):
    capture = GAME.with_name("kuwai-game-capture")
    env = {"HOME": str(tmp_path), "PATH": f"{tmp_path}:/usr/bin", "XDG_RUNTIME_DIR": str(tmp_path)}
    for name, script in {
        "hyprctl": """case "$2" in
activewindow) echo '{"stableId":"abc","tags":["kuwai-playing"]}' ;;
monitors) echo '[{"name":"DP-3","focused":true}]' ;;
esac""",
        "grim": 'echo pixels > "$3"',
    }.items():
        program = tmp_path / name
        program.write_text("#!/bin/sh\n" + script + "\n")
        program.chmod(0o755)

    def shot(screen="DP-3", token="abc"):
        return subprocess.run([capture, "shot", screen, token], env=env, timeout=5).returncode

    assert shot("eDP-1") != 0
    assert shot(token="def") != 0
    assert shot() == 0
    (tmp_path / "kuwai").mkdir()
    (tmp_path / "kuwai/locked-session").touch()
    assert shot() != 0
    assert len(list(tmp_path.rglob("*.png"))) == 1


def test_allowlist_is_explicit_and_reversible(tmp_path):
    env = {"HOME": str(tmp_path), "PATH": "/usr/bin"}
    allow = tmp_path / ".local/state/kuwai/game-allow"
    for app in ["Phone", "Phone", "Mail"]:
        subprocess.run([GAME, "allow", app], env=env, check=True)
    assert allow.read_text() == "mail\nphone\n"
    subprocess.run([GAME, "mute", "Mail"], env=env, check=True)
    assert allow.read_text() == "phone\n"
    assert subprocess.run([GAME, "allow", "a\nb"], env=env).returncode != 0
