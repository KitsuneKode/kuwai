"""bin/kuwai-clip on a fresh cache: `list` must work before any cache folder exists
(a non-fatal cleanup; under set -e one failed `find` once emptied the clipboard panel)."""
import os
import subprocess
import tempfile
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]


def test_list_works_on_an_empty_cache():
    with tempfile.TemporaryDirectory() as d:
        bindir = Path(d, "bin"); bindir.mkdir()
        stub = bindir / "cliphist"
        stub.write_text("#!/bin/sh\n[ \"$1\" = list ] && printf '2\\tsecond\\n1\\tfirst\\n'\nexit 0\n")
        stub.chmod(0o755)
        env = {"HOME": str(Path(d, "home")), "PATH": f"{bindir}:/usr/bin:/bin"}
        out = subprocess.run(["bash", str(ROOT / "bin/kuwai-clip"), "list"], env=env, capture_output=True, text=True, timeout=20)
        assert out.returncode == 0, out.stderr
        assert "second" in out.stdout and "first" in out.stdout


def _paste(tmp, active, hint_addr, hint_class=""):
    bindir = Path(tmp, "bin"); bindir.mkdir(exist_ok=True)
    log = Path(tmp, "typed")
    stubs = {
        "hyprctl": f"#!/bin/sh\n[ \"$1\" = activewindow ] && printf '%s' '{active}'\ncase \"$2\" in *send_shortcut*) echo \"$2\" >> {log}; echo ok ;; esac\nexit 0\n",
        "wl-copy": "#!/bin/sh\ncat >/dev/null\n",
    }
    for name, body in stubs.items():
        p = bindir / name; p.write_text(body); p.chmod(0o755)
    env = {"HOME": str(Path(tmp, "home")), "PATH": f"{bindir}:/usr/bin:/bin"}
    r = subprocess.run(["bash", str(ROOT / "bin/kuwai-clip"), "paste-text", "rm -rf ~\n", hint_class, hint_addr],
                       env=env, capture_output=True, text=True, timeout=20)
    return r, (log.read_text() if log.exists() else "")


def test_a_paste_is_typed_only_into_the_window_it_was_for():
    with tempfile.TemporaryDirectory() as d:
        r, typed = _paste(d, '{"address": "0xbbb", "class": "kitty"}', "0xaaa", "firefox")
        assert r.returncode == 3 and typed == "", "another window in front: nothing is typed, the text stays on the clipboard"
    with tempfile.TemporaryDirectory() as d:
        r, typed = _paste(d, '{"address": "0xaaa", "class": "kitty"}', "0xaaa", "firefox")
        assert r.returncode == 0, r.stderr
        assert 'mods = "CTRL SHIFT"' in typed, "the keys follow the window really in front (a terminal), not the hint"
        assert 'window = "address:0xaaa"' in typed


def test_dictation_paste_uses_history_copy_before_dispatching(tmp_path):
    log = tmp_path / "calls"
    for name, code in {
        "shuush": f'[ "$*" = "history copy saved-id raw" ] && echo copy >> "{log}"',
        "hyprctl": """[ "$1" != activewindow ] || printf '%s' '{"address":"0xa","class":"kitty"}'""",
        "wtype": f'printf "wtype %s\n" "$*" >> "{log}"',
    }.items():
        stub = tmp_path / name
        stub.write_text("#!/bin/sh\n" + code + "\n")
        stub.chmod(0o755)
    env = {"HOME": str(tmp_path / "home"), "PATH": f"{tmp_path}:/usr/bin:/bin"}
    command = [ROOT / "bin/kuwai-clip", "paste-dictation", "saved-id"]
    assert subprocess.run([*command, "raw", "firefox", "0xa"], env=env, timeout=5).returncode == 0
    calls = log.read_text().splitlines()
    assert calls[0] == "copy" and calls[1] == "wtype -M ctrl -M shift -k v -m shift -m ctrl", "with Hyprland refusing, wtype is the last resort"
    assert subprocess.run([*command, "clean", "firefox", "0xa"], env=env, timeout=5).returncode == 4
    assert log.read_text().splitlines() == calls


def _stubs(tmp_path, scripts):
    for name, code in scripts.items():
        stub = tmp_path / name
        stub.write_text("#!/bin/sh\n" + code + "\n")
        stub.chmod(0o755)
    return {"HOME": str(tmp_path / "home"), "PATH": f"{tmp_path}:/usr/bin:/bin"}


def test_undo_read_text_does_not_replace_a_new_copy(tmp_path):
    current = tmp_path / "current"
    log = tmp_path / "restored"
    env = _stubs(tmp_path, {
        "wl-paste": f'cat "{current}"',
        "wl-copy": f'cat > "{log}"',
        "cliphist": 'printf "previous"',
    })
    for text in ("another copy", "read text\n", "read text"):
        current.write_text(text)
        result = subprocess.run([ROOT / "bin/kuwai-clip", "undo-copy", "42"], env=env,
                                text=True, input="read text", capture_output=True, timeout=5)
        assert result.returncode == 0, result.stderr
        assert log.exists() == (text == "read text")
    assert log.read_text() == "previous"


def test_paste_last_pastes_the_newest_dictation_with_the_keys_held_off(tmp_path):
    log = tmp_path / "calls"
    env = _stubs(tmp_path, {
        "shuush": f"""case "$*" in
  "history list") printf '%s' '[{{"id":"newest","preview":"invented words"}},{{"id":"older"}}]' ;;
  "history copy newest clean") echo copy-newest-clean >> "{log}" ;;
  "history copy newest raw") echo copy-newest-raw >> "{log}" ;;
  *) exit 1 ;;
esac""",
        "hyprctl": f"""case "$1" in
  activewindow) printf '%s' '{{"address":"0xa","class":"firefox"}}' ;;
  dispatch) echo "dispatch $2" >> "{log}"; echo ok ;;
esac""",
    })
    r = subprocess.run([ROOT / "bin/kuwai-clip", "paste-last"], env=env, capture_output=True, text=True, timeout=10)
    assert r.returncode == 0, r.stderr
    calls = log.read_text().splitlines()
    assert calls[0] == "copy-newest-clean"
    assert calls[1] == "dispatch hl.dsp.submap('voxtype_suppress')", "the chord's own keys can't turn the paste into a shortcut"
    assert calls[2] == 'dispatch hl.dsp.send_shortcut({ mods = "CTRL", key = "V", window = "address:0xa" })'
    assert calls[-1] == "dispatch hl.dsp.submap('reset')"
    log.unlink()
    assert subprocess.run([ROOT / "bin/kuwai-clip", "paste-last", "raw"], env=env, timeout=10).returncode == 0
    assert log.read_text().splitlines()[0] == "copy-newest-raw"


def test_paste_last_with_no_history_types_nothing(tmp_path):
    log = tmp_path / "calls"
    env = _stubs(tmp_path, {
        "shuush": """[ "$*" = "history list" ] && printf '[]'""",
        "hyprctl": f"""if [ "$1" = activewindow ]; then echo '{{"address":"0xa"}}'; else echo "hyprctl $*" >> "{log}"; fi""",
        "wtype": f'echo "wtype $*" >> "{log}"',
    })
    r = subprocess.run([ROOT / "bin/kuwai-clip", "paste-last"], env=env, capture_output=True, text=True, timeout=10)
    assert r.returncode == 4
    assert not log.exists(), "nothing was pasted and no keys were taken"


def test_paste_last_does_not_follow_focus_during_history_lookup(tmp_path):
    home = tmp_path / "home"
    home.mkdir()
    (home / "focus").write_text('{"address":"0xabc"}')
    env = _stubs(tmp_path, {
        "shuush": """case "$*" in
            "history list") echo '{"address":"0xdef"}' > "$HOME/focus"; echo '[{"id":"newest"}]' ;;
            "history copy"*) echo copy >> "$HOME/commands" ;;
        esac""",
        "hyprctl": """case "$1" in
            activewindow) cat "$HOME/focus" ;;
            dispatch) echo "$2" >> "$HOME/commands"; echo ok ;;
        esac""",
        "wl-paste": "exit 1",
        "wtype": 'echo typed >> "$HOME/commands"',
    })
    r = subprocess.run([ROOT / "bin/kuwai-clip", "paste-last"], env=env, capture_output=True, timeout=5)
    assert r.returncode == 3
    assert not (home / "commands").exists()


def test_dictation_restores_complete_text_but_never_reads_a_private_offer(tmp_path):
    home = tmp_path / "home"
    home.mkdir()
    selection = home / "selection"
    previous = b"one\ntwo\n\n"
    selection.write_bytes(previous)
    env = _stubs(tmp_path, {
        "hyprctl": """case "$1" in
            activewindow) echo '{"address":"0xa","class":"firefox"}' ;;
            dispatch) echo ok ;;
        esac""",
        "shuush": 'printf dictated > "$HOME/selection"',
        "wl-paste": """if [ "$1" = --list-types ]; then echo "$TYPES"
            else touch "$HOME/read"; cat "$HOME/selection"; fi""",
        "wl-copy": 'cat > "$HOME/selection"',
    })
    cmd = [ROOT / "bin/kuwai-clip", "paste-dictation", "item", "clean", "firefox", "0xa"]
    env["TYPES"] = "text/plain\nx-kde-passwordManagerHint"
    assert subprocess.run(cmd, env=env, timeout=4).returncode == 4
    assert not (home / "read").exists() and selection.read_bytes() == previous
    env["TYPES"] = "text/plain"
    assert subprocess.run(cmd, env=env, timeout=4).returncode == 0
    deadline = time.monotonic() + 3
    while time.monotonic() < deadline and selection.read_bytes() != previous:
        time.sleep(0.03)
    assert selection.read_bytes() == previous


def test_undo_last_asks_shuush_to_scratch_the_last_take(tmp_path):
    log = tmp_path / "calls"
    env = _stubs(tmp_path, {
        "shuush": f'echo "shuush $*" >> "{log}"',
        "hyprctl": f'[ "$1" = dispatch ] && echo "dispatch $2" >> "{log}"',
    })
    r = subprocess.run([ROOT / "bin/kuwai-clip", "undo-last"], env=env, capture_output=True, text=True, timeout=10)
    assert r.returncode == 0, r.stderr
    assert log.read_text().splitlines() == [
        "dispatch hl.dsp.submap('voxtype_suppress')",
        "shuush do say scratch that",
        "dispatch hl.dsp.submap('reset')",
    ]


def test_thumb_refuses_non_image_text_entries(tmp_path):
    env = _stubs(tmp_path, {
        "cliphist": """[ "$1" = decode ] && printf 'sk_live_not_an_image_secret'""",
    })
    r = subprocess.run([ROOT / "bin/kuwai-clip", "thumb", "999", "png"], env=env, capture_output=True, text=True, timeout=10)
    assert r.returncode == 1
    assert r.stdout.strip() == ""
    thumbs = tmp_path / "home" / ".cache" / "kuwai" / "clip" / "thumbs"
    assert not list(thumbs.glob("999*"))


def test_a_paste_with_no_way_to_press_the_keys_leaves_the_text_and_says_so(tmp_path):
    log = tmp_path / "calls"
    env = _stubs(tmp_path, {
        "hyprctl": f"""case "$1" in
  activewindow) printf '%s' '{{"address":"0xa","class":"firefox"}}' ;;
  dispatch) echo "dispatch $2" >> "{log}"; exit 1 ;;
esac""",
        "wl-copy": f'cat > "{tmp_path}/clip"',
    })
    env["PATH"] = f"{tmp_path}:/usr/bin:/bin"
    no_wtype = tmp_path / "wtype"
    no_wtype.write_text("#!/bin/sh\nexit 1\n")
    no_wtype.chmod(0o755)
    r = subprocess.run([ROOT / "bin/kuwai-clip", "paste-text", "hello", "firefox", "0xa"], env=env, capture_output=True, text=True, timeout=10)
    assert r.returncode == 5
    assert (tmp_path / "clip").read_text() == "hello"
    assert "left on the clipboard" in r.stderr


def test_the_window_class_reaches_the_paste_keys_as_one_argument(tmp_path):
    log = tmp_path / "calls"
    env = _stubs(tmp_path, {
        "hyprctl": f"""case "$1" in
  activewindow) printf '%s' '{{"address":"0xa","class":"--shift"}}' ;;
  dispatch) echo "dispatch $2" >> "{log}"; echo ok ;;
esac""",
        "wl-copy": "cat >/dev/null",
    })
    r = subprocess.run([ROOT / "bin/kuwai-clip", "paste-text", "x"], env=env, capture_output=True, text=True, timeout=10)
    assert r.returncode == 0, r.stderr
    assert 'mods = "CTRL"' in log.read_text(), "a class that looks like an option is still only a class"
