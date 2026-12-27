import json
import subprocess
import time
from pathlib import Path

GAME = Path(__file__).resolve().parents[1] / "bin/kuwai-game"


def test_launch_and_limit(tmp_path):
    hud = tmp_path / "mangohud"
    hud.write_text('#!/bin/sh\nprintf "%s\\n" "$MANGOHUD_CONFIGFILE" "$__VK_LAYER_NV_optimus" "$@"\n')
    hud.chmod(0o755)
    env = {"HOME": str(tmp_path), "PATH": f"{tmp_path}:/usr/bin", "SteamAppId": "730", "DBUS_SESSION_BUS_ADDRESS": ""}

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


def clip(tmp_path, recorder, sound="game", streams="[]", stop=False, tree=((4242, 1), (77, 4242), (99, 1))):
    capture = GAME.with_name("kuwai-game-capture")
    tools = tmp_path / "tools"
    tools.mkdir()
    env = {"HOME": str(tmp_path), "PATH": f"{tools}:/usr/bin", "XDG_RUNTIME_DIR": str(tmp_path)}
    rows = "\n".join(f"{pid} {up}" for pid, up in tree)
    for name, script in {
        "hyprctl": """case "$2" in
activewindow) if [ -f "$HOME/focus-changed" ]; then echo '{"stableId":"def","pid":99,"tags":[]}'; exit; fi
echo '{"stableId":"abc","pid":4242,"tags":["kuwai-playing"]}' ;;
monitors) echo '[{"name":"DP-3","focused":true}]' ;;
esac""",
        "pactl": 'if [ -e "$HOME/change" ]; then touch "$HOME/focus-changed"; fi\n' + f"cat <<'E'\n{streams}\nE",
        "ps": f"cat <<'E'\n{rows}\nE",
        "gpu-screen-recorder": f'printf "%s\\n" "$@" > "$HOME/args"\nfor file; do :; done\n{recorder}',
    }.items():
        program = tools / name
        program.write_text("#!/bin/bash\n" + script + "\n")
        program.chmod(0o755)
    run = subprocess.Popen([capture, "clip", "DP-3", "abc", sound], env=env, text=True, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL)
    if stop:
        deadline = time.monotonic() + 5
        while not (tmp_path / "ready").exists() and time.monotonic() < deadline:
            time.sleep(0.02)
        run.terminate()
    said = run.communicate(timeout=15)[0].strip()
    args = (tmp_path / "args").read_text().splitlines() if (tmp_path / "args").exists() else []
    heard = [args[i + 1] for i, a in enumerate(args) if a == "-a"]
    return run.returncode, said, heard, [p.stat().st_size for p in tmp_path.rglob("*.mp4")]


STREAMS = json.dumps([
    {"properties": {"application.name": "Hades", "application.process.id": "77"}},
    {"properties": {"application.name": "A call", "application.process.id": "99"}},
    {"properties": {"application.name": "odd|default_input", "application.process.id": "77"}},
])


def test_a_clip_that_fails_leaves_nothing_behind_and_says_so(tmp_path):
    assert clip(tmp_path, "exit 1") == (3, "", [], [])


def test_a_recorder_that_writes_nothing_is_a_failure_too(tmp_path):
    assert clip(tmp_path, "exit 0", "none") == (3, "", [], [])


def test_a_clip_has_the_sound_that_was_chosen_and_never_the_microphone(tmp_path):
    for i, (sound, streams, said, heard) in enumerate([
        ("game", STREAMS, "saved", ["app:Hades"]),
        ("game", "[]", "silent", []),
        ("desktop", STREAMS, "saved", ["default_output"]),
        ("none", STREAMS, "saved", []),
    ]):
        here = tmp_path / str(i)
        here.mkdir()
        assert clip(here, 'echo film > "$file"', sound, streams) == (0, said, heard, [5])
        assert "input" not in (here / "args").read_text()


def test_stopping_a_clip_early_keeps_it(tmp_path):
    recorder = """trap 'echo film > "$file"; exit 0' INT
: > "$HOME/ready"
while :; do sleep 0.05; done"""
    assert clip(tmp_path, recorder, "none", stop=True) == (0, "saved", [], [5])

def test_a_game_clip_rechecks_focus_after_looking_up_sound(tmp_path):
    (tmp_path / "change").touch()
    assert clip(tmp_path, 'echo film > "$file"', streams=STREAMS) == (1, "", [], [])
    assert not (tmp_path / "args").exists()


def test_game_sound_declines_shared_names_and_conflicting_process_ids(tmp_path):
    streams = json.dumps([{"properties": {"application.name": "Game", "application.process.id": "77"}},
                          {"properties": {"application.name": "Game", "application.process.id": "99"}},
                          {"properties": {"application.name": "Call", "pipewire.sec.pid": "99", "application.process.id": "77"}}])
    assert clip(tmp_path, 'echo film > "$file"', streams=streams) == (0, "silent", [], [5])
