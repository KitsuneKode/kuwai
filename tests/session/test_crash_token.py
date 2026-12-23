"""A crash card is the crash alert's only when it carries the alert's one-time token.

Any app (a website's notification, a sandboxed app) could send the
x-kuwai-crash hint, and the card's Diagnose briefs the assistant with its body.
kuwai-crash-alert writes a fresh token to a file only you can read and sends
it in the hint; the shell trusts the card only when the two match.
"""
import os
import re
import shutil
import stat
import subprocess
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]


def test_the_alert_sends_the_token_it_keeps_privately(tmp_path):
    fake = tmp_path / "kuwai" / "bin"
    fake.mkdir(parents=True)
    shutil.copy(ROOT / "bin/kuwai-crash-alert", fake / "kuwai-crash-alert")
    (fake / "kuwai-notify").write_text('#!/bin/sh\nprintf "%s\\n" "$@" > "$OUT"\n')
    (fake / "kuwai-notify").chmod(0o755)
    run = tmp_path / "run"
    run.mkdir(mode=0o700)
    out = tmp_path / "args"
    r = subprocess.run([str(fake / "kuwai-crash-alert"), "the brief"], capture_output=True, text=True, timeout=20,
                       env={**os.environ, "XDG_RUNTIME_DIR": str(run), "OUT": str(out)})
    assert r.returncode == 0, r.stderr
    token_file = run / "kuwai" / "crash-token"
    token = token_file.read_text()
    assert len(token) == 32 and stat.S_IMODE(token_file.stat().st_mode) == 0o600
    assert f"x-kuwai-crash={token}" in out.read_text().splitlines()


def test_the_shell_matches_only_that_token():
    crashes = (ROOT / "shell/services/Crashes.qml").read_text()
    assert 'h.length < 32) return false' in crashes and "return h === token;" in crashes
    assert "blockLoading: true" in crashes, "the token is read before the card is matched, never after"
    assert "match: n => Crashes.isAlert(n)," in (ROOT / "shell/services/NotifAdapters.qml").read_text()
    notifs = (ROOT / "shell/services/Notifs.qml").read_text()
    assert "if (Crashes.isAlert(n)) {" in notifs, "Diagnose acts on the same check the card was matched by"
    assert '"x-kuwai-crash"] === "1"' not in notifs


def test_the_card_says_what_crashed_and_keeps_the_details_for_diagnose(tmp_path):
    fake = tmp_path / "kuwai" / "bin"
    fake.mkdir(parents=True)
    shutil.copy(ROOT / "bin/kuwai-crash-alert", fake / "kuwai-crash-alert")
    (fake / "kuwai-notify").write_text('#!/bin/sh\nprintf "%s\\n" "$@" > "$OUT"\n')
    (fake / "kuwai-notify").chmod(0o755)
    run = tmp_path / "run"
    run.mkdir(mode=0o700)
    out = tmp_path / "args"
    r = subprocess.run([str(fake / "kuwai-crash-alert"), "PID 808 dumped core", "/usr/bin/Xwayland", "6"], capture_output=True,
                       text=True, timeout=20, env={**os.environ, "XDG_RUNTIME_DIR": str(run), "OUT": str(out)})
    assert r.returncode == 0, r.stderr
    args = out.read_text().splitlines()
    assert "Xwayland stopped" in args and "/usr/bin/Xwayland" not in "\n".join(args[-2:])
    assert "x-kuwai-brief=PID 808 dumped core" in args


def _card(tmp_path, *args):
    fake = tmp_path / "kuwai" / "bin"
    fake.mkdir(parents=True, exist_ok=True)
    shutil.copy(ROOT / "bin/kuwai-crash-alert", fake / "kuwai-crash-alert")
    (fake / "kuwai-notify").write_text('#!/bin/sh\nprintf "%s\\n" "$@" > "$OUT"\n')
    (fake / "kuwai-notify").chmod(0o755)
    run = tmp_path / "run"
    run.mkdir(mode=0o700, exist_ok=True)
    out = tmp_path / "args"
    r = subprocess.run([str(fake / "kuwai-crash-alert"), *args], capture_output=True, text=True, timeout=20,
                       env={"PATH": os.environ["PATH"], "HOME": str(tmp_path), "XDG_RUNTIME_DIR": str(run), "OUT": str(out)})
    assert r.returncode == 0, r.stderr
    said = out.read_text().splitlines()
    return said, said[-2], said[-1]


def test_an_app_that_closed_is_reopened_first(tmp_path):
    args, title, body = _card(tmp_path, "brief", "/usr/lib/firefox/firefox", "11", "firefox", "Firefox", "")
    assert title == "Firefox closed unexpectedly" and "signal" not in body and "11" not in body
    actions = [args[i + 1] for i, a in enumerate(args) if a == "-A"]
    assert actions == ["default=Reopen", "reopen=Reopen", "why=Find out why", "dismiss=Dismiss"]
    assert "x-kuwai-app=firefox" in args


def test_an_app_still_open_or_without_a_window_of_its_own_has_nothing_to_reopen(tmp_path):
    args, title, body = _card(tmp_path, "brief", "/opt/google/chrome/chrome", "5", "google-chrome", "Google Chrome", "open")
    assert title == "A part of Google Chrome crashed" and "still open" in body
    assert not any("Reopen" in a or "x-kuwai-app" in a for a in args)
    args, title, _ = _card(tmp_path, "brief", "/usr/lib/xdg-desktop-portal-hyprland", "11", "", "", "")
    assert title == "xdg-desktop-portal-hyprland stopped" and not any("Reopen" in a for a in args)
    args, title, _ = _card(tmp_path, "brief", "zed", "OOM", "dev.zed.Zed", "Zed", "")
    assert title == "Zed was closed" and "reopen=Reopen" in args
    _, title, _ = _card(tmp_path, "brief", "thing", "OOM")
    assert title == "thing was closed"


def test_a_click_on_the_card_is_answered_by_the_shell():
    notifs = (ROOT / "shell/services/Notifs.qml").read_text()
    default = notifs[notifs.index("function invokeDefault(item)"):notifs.index("function openUrl(item)")]
    assert 'if (Crashes.isAlert(n)) { Crashes.act(n, "default"); return true; }' in default


def test_a_card_with_a_field_its_adapter_leaves_out_is_still_shown():
    src = (ROOT / "shell/services/NotifItem.qml").read_text()
    body = src[src.index("function apply(n, a)"):src.index("severity = a.severity")]
    plain = re.findall(r"^\s*\w+ = a\.\w+;$", body, re.M)
    assert not plain, f"an undefined field throws and drops the whole card (the crash card did): {plain}"
