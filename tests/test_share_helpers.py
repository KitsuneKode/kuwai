"""The two helpers behind the screen-share cover: lifting it for one picture, and telling who still watches."""
import os
import re
import subprocess
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]


def fake(folder, name, text):
    p = folder / name
    p.write_text("#!/bin/sh\n" + text)
    p.chmod(0o755)


def desk(tmp_path):
    fakes = tmp_path / "fakes"
    fakes.mkdir()
    fake(fakes, "hyprctl", 'echo "$2" >> "$HOME/said"\n')
    fake(fakes, "pgrep", '[ -e "$HOME/recorder" ]\n')
    fake(fakes, "picture", 'echo "picture $*" >> "$HOME/said"; exit "${1:-0}"\n')
    return {"HOME": str(tmp_path), "XDG_RUNTIME_DIR": str(tmp_path), "PATH": f"{fakes}:/usr/bin:/bin"}


def said(tmp_path):
    p = tmp_path / "said"
    return p.read_text().splitlines() if p.exists() else []


def uncover(tmp_path, *args):
    return subprocess.run([ROOT / "bin/kuwai-uncover", *args], env=desk(tmp_path), capture_output=True, text=True, timeout=20)


def test_a_picture_lifts_the_cover_and_puts_it_back(tmp_path):
    r = uncover(tmp_path, "picture", "3", "a b")
    assert r.returncode == 3, "the command's own answer comes back"
    before, took, after = said(tmp_path)
    assert "kuwai.capture_hold(true, 'shot', 4)" in before
    assert took == "picture 3 a b"
    assert "kuwai.capture_hold(false, 'shot', 4)" in after


def test_a_long_page_asks_for_longer_and_a_picker_leaves_it_to_the_clock(tmp_path):
    uncover(tmp_path, "--for", "40", "--leave", "picture")
    assert len(said(tmp_path)) == 2
    assert "kuwai.capture_hold(true, 'scroll', 40)" in said(tmp_path)[0]


def test_only_a_number_reaches_the_compositor(tmp_path):
    r = uncover(tmp_path, "--for", "1); os.execute('x'", "picture")
    assert r.returncode == 2
    assert said(tmp_path) == []


def test_nobody_watching_is_said_once(tmp_path):
    subprocess.run([ROOT / "bin/kuwai-capture-watch"], env=desk(tmp_path), check=True, timeout=20)
    assert [x for x in said(tmp_path) if "viewer('none')" in x] == said(tmp_path) and len(said(tmp_path)) == 1


def test_a_recorder_counts_until_it_has_left_and_every_question_is_answered(tmp_path):
    env = desk(tmp_path)
    (tmp_path / "recorder").touch()
    first = subprocess.Popen([ROOT / "bin/kuwai-capture-watch"], env=env)
    try:
        until = time.monotonic() + 20
        while not said(tmp_path) and time.monotonic() < until:
            time.sleep(0.05)
        time.sleep(0.3)
        subprocess.run([ROOT / "bin/kuwai-capture-watch"], env=env, check=True, timeout=20)
        assert len(said(tmp_path)) == 2 and all("viewer('seen')" in x for x in said(tmp_path))
        assert first.poll() is None
        os.unlink(tmp_path / "recorder")
        assert first.wait(20) == 0
        assert len(said(tmp_path)) == 3 and "viewer('gone')" in said(tmp_path)[-1]
    finally:
        first.kill()
        first.wait()


def covered():
    text = (ROOT / "hypr/kuwai/automation.lua").read_text().split("windows = ", 1)[1].split("layers = ", 1)[0]
    parts = re.findall(r'"((?:[^"\\]|\\.)*)"', text)
    return re.compile("".join(parts).replace("\\\\", "\\"))


def test_chat_apps_and_password_managers_are_covered_by_any_name_they_open_with():
    rule = covered()
    for name in ("Slack", "slack", "com.slack.Slack", "Element", "io.element.Element", "Beeper", "discord",
                 "com.discordapp.Discord", "dev.vencord.Vesktop", "signal", "org.signal.Signal", "org.telegram.desktop",
                 "Bitwarden", "com.bitwarden.desktop", "org.keepassxc.KeePassXC", "1Password", "Proton Pass",
                 "pinentry-gtk", "pinentry", "gcr-prompter", "com.rtosta.zapzap"):
        assert rule.fullmatch(name), name


def test_an_app_you_would_show_people_is_not_covered():
    rule = covered()
    for name in ("kitty", "zen", "firefox", "code", "org.gnome.Nautilus", "slack-notes", "signals", "elementary", "Elements", "obsidian"):
        assert not rule.fullmatch(name), name
