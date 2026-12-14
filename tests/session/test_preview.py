from pathlib import Path
import subprocess

import pytest


ROOT = Path(__file__).resolve().parents[2]


def executable(path, body):
    path.write_text("#!/bin/sh\n" + body + "\n")
    path.chmod(0o700)


@pytest.mark.parametrize("failure", ["none", "config", "modules", "shell", "ipc"])
def test_preview_returns_to_stable_without_replacing_user_settings(tmp_path, failure):
    stable = tmp_path / "data/kuwai"
    build = tmp_path / "data/kuwai-preview/build-1"
    runtime = tmp_path / "runtime/kuwai"
    state = tmp_path / "state/kuwai"
    entry = tmp_path / "config/hypr/hyprland.lua"
    unix = tmp_path / "bin"
    for folder in (runtime, state, entry.parent, unix):
        folder.mkdir(parents=True)
    env = dict(HOME=str(tmp_path), PATH=f"{unix}:/usr/bin", HYPRLAND_INSTANCE_SIGNATURE="sandbox",
               XDG_DATA_HOME=str(tmp_path / "data"), XDG_STATE_HOME=str(state.parent),
               XDG_CONFIG_HOME=str(entry.parents[1]), XDG_RUNTIME_DIR=str(runtime.parent), FAIL=failure)
    source = (ROOT / "hypr/templates/hyprland.lua").read_bytes() + b'\nprint("custom")\n'
    entry.write_bytes(source)
    (state / "channel").write_text("stable\n")
    (state / "dev-root").write_text("untouched\n")
    for path in (stable, build):
        (path / "hypr").mkdir(parents=True)
        (path / "bin").mkdir()
        (path / "hypr/init.lua").write_text('print(KUWAI_ROOT)\n')
        executable(path / "bin/kuwai-shell", '''echo "$KUWAI_ROOT" >> "$HOME/starts"
case "$KUWAI_ROOT:$FAIL" in *build-1:shell) exit 1;; esac''')
    (build.parent / "candidate").write_text(str(build))
    executable(unix / "hyprctl", '''marker="$XDG_RUNTIME_DIR/kuwai/preview-sandbox"
if [ "$2" = "return kuwai.K.root" ]; then
    if [ -e "$marker" ]; then cat "$marker"; else echo "$XDG_DATA_HOME/kuwai"; fi
elif [ -e "$marker" ]; then
    case "$1:$2:$FAIL" in configerrors::config|"repl:return kuwai.errors():modules") echo broken;; esac
fi''')
    executable(unix / "qs", '''case "$*" in *"lock state") echo unlocked;; *build-1*"show") [ "$FAIL" != ipc ];; esac''')
    cmd = ROOT / "bin/kuwai-preview"
    start = subprocess.run([cmd, "on"], env=env, capture_output=True, text=True, timeout=10)
    if failure == "none":
        assert start.returncode == 0, start.stderr
        for sig, expected in [("sandbox", build), ("next-login", stable)]:
            out = subprocess.check_output(["lua", entry], env=dict(env, HYPRLAND_INSTANCE_SIGNATURE=sig), text=True)
            assert out.strip().splitlines() == [str(expected), "custom"]
        subprocess.run([cmd, "off"], env=env, timeout=10, check=True)
    else:
        assert start.returncode != 0 and "restoring Stable" in start.stderr
    assert entry.read_bytes() == source
    assert (tmp_path / "starts").read_text().splitlines()[-1] == str(stable)
    assert not (runtime / "preview-sandbox").exists()
    assert (state / "channel").read_text() == "stable\n"
    assert (state / "dev-root").read_text() == "untouched\n"
