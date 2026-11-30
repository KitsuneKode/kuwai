"""bin/kuwai-account: Settings → Account, against a fake passwd and fake system services.

Nothing here reaches the real account: passwd is a stand-in script, and
AccountsService, fprintd and gnome-keyring are stand-ins on a private session
bus (tests/helpers/account_fakes.py) that the helper is pointed at.
"""
import importlib.machinery
import importlib.util
import io
import json
import os
import shutil
import subprocess
import sys
import textwrap
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[1]
BIN = ROOT / "bin" / "kuwai-account"
FAKES = ROOT / "tests" / "helpers" / "account_fakes.py"
FACE = ROOT / "tests" / "ui" / "fixtures" / "face-sample.png"
WALL = ROOT / "tests" / "ui" / "fixtures" / "wall-bright.jpg"


def load():
    loader = importlib.machinery.SourceFileLoader("kuwai_account", str(BIN))
    spec = importlib.util.spec_from_loader("kuwai_account", loader)
    mod = importlib.util.module_from_spec(spec)
    loader.exec_module(mod)
    return mod


def fake_passwd(tmp_path, current, minimum=8):
    """A passwd that talks like pam_unix with pwquality: echo off, asks, checks, retries."""
    seen = tmp_path / "seen.json"
    script = tmp_path / "passwd"
    script.write_text(textwrap.dedent(f"""\
        #!{sys.executable}
        import json, os, sys, termios
        def ask(prompt):
            fd = sys.stdin.fileno()
            old = termios.tcgetattr(fd)
            new = termios.tcgetattr(fd)
            new[3] &= ~termios.ECHO
            termios.tcsetattr(fd, termios.TCSANOW, new)
            sys.stdout.write(prompt); sys.stdout.flush()
            try:
                line = sys.stdin.readline().rstrip("\\n")
            finally:
                termios.tcsetattr(fd, termios.TCSANOW, old)
            sys.stdout.write("\\n"); sys.stdout.flush()
            return line
        print("Changing password for tester.")
        got = {{"argv": sys.argv, "env": sorted(os.environ)}}
        if ask("Current password: ") != {current!r}:
            print("passwd: Authentication token manipulation error")
            print("passwd: password unchanged")
            sys.exit(10)
        for _ in range(3):
            new = ask("New password: ")
            if len(new) < {minimum}:
                print("BAD PASSWORD: The password is shorter than {minimum} characters")
                continue
            if ask("Retype new password: ") != new:
                print("Sorry, passwords do not match.")
                sys.exit(10)
            got["new"] = new
            open({str(seen)!r}, "w").write(json.dumps(got))
            print("passwd: password updated successfully")
            sys.exit(0)
        print("passwd: Have exhausted maximum number of retries for service")
        sys.exit(10)
        """))
    script.chmod(0o755)
    return script, seen


@pytest.fixture
def helper(tmp_path, monkeypatch):
    mod = load()
    mod.HOME = str(tmp_path)
    mod.ETC = str(tmp_path / "etc")
    mod.SYNC = None
    monkeypatch.setenv("XDG_RUNTIME_DIR", str(tmp_path / "run"))
    return mod


def test_a_new_password_reaches_passwd_through_the_terminal_only(helper, tmp_path):
    script, seen = fake_passwd(tmp_path, "old secret")
    helper.PASSWD = str(script)
    out = helper.change_password("old secret", "correct horse battery")
    assert out == {"result": "ok"}
    got = json.loads(seen.read_text())
    assert got["new"] == "correct horse battery"
    assert got["argv"] == [helper.PASSWD], "no password on the command line"
    assert set(got["env"]) <= {"PATH", "LANG", "LC_ALL", "TERM", "LC_CTYPE"}, "no password in the environment"


def test_a_wrong_current_password_says_so_and_changes_nothing(helper, tmp_path):
    script, seen = fake_passwd(tmp_path, "old secret")
    helper.PASSWD = str(script)
    assert helper.change_password("not it", "correct horse battery")["result"] == "wrong"
    assert not seen.exists()


def test_a_refused_new_password_gives_pams_reason_and_stops(helper, tmp_path):
    script, seen = fake_passwd(tmp_path, "old secret", minimum=12)
    helper.PASSWD = str(script)
    out = helper.change_password("old secret", "short1234")
    assert out["result"] == "rejected"
    assert "shorter than 12" in out["reason"]
    assert "short1234" not in out["reason"] and "old secret" not in out["reason"]
    assert not seen.exists()


def test_the_reason_never_carries_a_password(helper):
    assert helper.reason("BAD PASSWORD: hunter22 is in the dictionary\nNew password:", "old", "hunter22") == "BAD PASSWORD:  is in the dictionary"


def test_passwords_come_from_stdin_one_per_line(helper, tmp_path):
    script, seen = fake_passwd(tmp_path, "old secret")
    helper.PASSWD = str(script)
    assert helper.password(io.BytesIO(b"old secret\ncorrect horse battery\n"))["result"] == "ok"
    assert helper.password(io.BytesIO(b"old secret\n"))["result"] == "invalid"
    assert helper.password(io.BytesIO(b"same one\nsame one\n"))["result"] == "same"
    assert helper.password(io.BytesIO(b"\n\n"))["result"] == "invalid"
    assert helper.password(io.BytesIO(b"x" * 3000 + b"\nnew\n"))["result"] == "invalid"


def test_the_cli_takes_no_password_as_an_argument():
    r = subprocess.run([sys.executable, str(BIN), "password", "hunter2", "hunter3"], capture_output=True, text=True, timeout=10)
    assert r.returncode == 2 and "hunter2" not in r.stdout + r.stderr


def test_names_that_would_break_the_account_file_are_refused(helper):
    assert helper.valid_name("Ada Lovelace") and helper.valid_name("")
    for bad in ("Ada, Countess", "Ada:x", "Ada\nLovelace", "x" * 129):
        assert not helper.valid_name(bad)
    assert helper.set_name("Ada, Countess") == {"ok": False, "why": "invalid"}


def test_only_real_pictures_are_read(helper, tmp_path):
    svg = tmp_path / "x.png"
    svg.write_text('<svg xmlns="http://www.w3.org/2000/svg"><image href="file:///etc/passwd"/></svg>')
    assert helper.coder(str(svg)) == ""
    assert helper.save_picture(str(svg), 0, 0, 1) == {"ok": False, "why": "unreadable"}
    assert helper.coder(str(FACE)) == "png" and helper.coder(str(WALL)) == "jpeg"
    assert helper.save_picture(str(FACE), 0.5, 0, 2)["why"] == "invalid"
    assert helper.save_picture(str(tmp_path / "missing.png"), 0, 0, 1)["why"] == "unreadable"


def test_autologin_is_read_from_greetd_getty_and_the_display_managers(helper, tmp_path):
    etc = tmp_path / "etc"
    (etc / "greetd").mkdir(parents=True)
    helper.USER = "tester"
    (etc / "greetd/config.toml").write_text('[default_session]\nuser = "greeter"\n')
    assert helper.autologin({}) == {"on": False, "where": ""}
    (etc / "greetd/config.toml").write_text('[default_session]\nuser = "greeter"\n[initial_session]\ncommand = "Hyprland"\nuser = "tester"\n')
    assert helper.autologin({})["where"] == "greetd"
    (etc / "greetd/config.toml").write_text("")
    drop = etc / "systemd/system/getty@tty1.service.d"
    drop.mkdir(parents=True)
    (drop / "autologin.conf").write_text("[Service]\nExecStart=\nExecStart=-/sbin/agetty -o '-p -f -- \\\\u' --noclear --autologin tester %I $TERM\n")
    assert helper.autologin({})["where"] == "getty"
    assert helper.autologin({"AutomaticLogin": True})["where"] == "accounts"


def test_the_keyring_follows_pam_only_when_passwd_has_it(helper, tmp_path):
    pam = tmp_path / "etc/pam.d"
    pam.mkdir(parents=True)
    (pam / "passwd").write_text("password include system-auth\n")
    (pam / "system-auth").write_text("password required pam_unix.so\n")
    assert helper.keyring()["followsPam"] is False
    (pam / "system-auth").write_text("password required pam_unix.so\n-password optional pam_gnome_keyring.so use_authtok\n")
    assert helper.keyring()["followsPam"] is True


def test_recent_pictures_leave_out_screenshots_and_hidden_folders(helper, tmp_path):
    pics = tmp_path / "Pictures"
    for rel in ("me.jpg", "Screenshots/shot.png", ".cache/x.png", "2026-02-14_hyprshot.png", "trip/a/b/c/deep.png", "trip/beach.webp", "notes.txt"):
        (pics / rel).parent.mkdir(parents=True, exist_ok=True)
        (pics / rel).write_bytes(b"x")
    names = {p["name"] for p in helper.pictures()}
    assert names == {"me.jpg", "beach.webp"}


def has_gi():
    return subprocess.run([sys.executable, "-c", "from gi.repository import Gio"], capture_output=True).returncode == 0


needs_bus = pytest.mark.skipif(not shutil.which("dbus-run-session") or not has_gi() or not shutil.which("magick"),
                               reason="needs dbus-run-session, PyGObject and ImageMagick")

DRIVER = r'''
import importlib.machinery, importlib.util, json, os, subprocess, sys, time
fakes, binpath, log, reader, keyring, home = sys.argv[1:7]
steps = json.loads(sys.argv[7])
svc = subprocess.Popen([sys.executable, fakes, log, reader, keyring], stdout=subprocess.PIPE, text=True)
assert svc.stdout.readline().strip() == "ready"
wrap = ("import importlib.machinery,importlib.util,sys;"
        "l=importlib.machinery.SourceFileLoader('ka',%r);s=importlib.util.spec_from_loader('ka',l);m=importlib.util.module_from_spec(s);l.exec_module(m);"
        "m.BUS=m.SESSION;m.ETC=%r;m.SYNC=None;sys.exit(m.main(sys.argv[1:]))") % (binpath, home + "/etc")
out = []
for argv, stdin in steps:
    r = subprocess.run([sys.executable, "-c", wrap] + argv, input=stdin, capture_output=True, text=True, timeout=30)
    out.append({"code": r.returncode, "lines": [json.loads(x) for x in r.stdout.splitlines() if x.startswith(("{", "["))], "err": r.stderr[-400:]})
svc.kill()
print(json.dumps(out))
'''


def drive(tmp_path, steps, reader=True, keyring="old secret"):
    log = tmp_path / "calls.jsonl"
    log.write_text("")
    env = {k: v for k, v in os.environ.items() if k not in ("DBUS_SESSION_BUS_ADDRESS",)}
    env.update(HOME=str(tmp_path), USER="tester", XDG_RUNTIME_DIR=str(tmp_path / "run"), XDG_DATA_HOME=str(tmp_path / "data"))
    r = subprocess.run(["dbus-run-session", "--", sys.executable, "-c", DRIVER, str(FAKES), str(BIN), str(log),
                        "reader" if reader else "none", keyring, str(tmp_path), json.dumps(steps)],
                       env=env, capture_output=True, text=True, timeout=120)
    assert r.returncode == 0, r.stderr
    calls = [json.loads(l) for l in log.read_text().splitlines() if l]
    return json.loads(r.stdout.strip().splitlines()[-1]), calls


@needs_bus
def test_name_and_picture_go_through_accountsservice_and_face(tmp_path):
    out, calls = drive(tmp_path, [
        [["status"], ""],
        [["name", "  Ada Lovelace "], ""],
        [["picture", str(WALL), "0.25", "0", "0.5625"], ""],
        [["status"], ""],
        [["picture", "--remove"], ""],
    ])
    first, named, saved, after, removed = (o["lines"][-1] for o in out)
    assert first["accounts"] is True and first["realName"] == "Old Name" and first["fingerprint"]["reader"] is True
    assert named == {"ok": True, "name": "Ada Lovelace"}
    assert saved["ok"] and saved["accounts"] == "ok" and saved["face"] == str(tmp_path / ".face")
    assert after["realName"] == "Ada Lovelace" and after["face"] == str(tmp_path / ".face")
    assert removed["ok"] and not (tmp_path / ".face").exists()
    sets = [c for c in calls if c["call"].startswith("Set")]
    assert [c["call"] for c in sets] == ["SetRealName", "SetIconFile", "SetIconFile"]
    assert sets[0]["arg"] == "Ada Lovelace" and sets[1]["arg"] == str(tmp_path / ".face") and sets[2]["arg"] == ""
    assert all(c["interactive"] for c in sets), "polkit may ask: interactive authorisation is allowed"


@needs_bus
def test_the_face_is_a_square_crop_small_enough_for_accountsservice(tmp_path):
    drive(tmp_path, [[["picture", str(WALL), "0.25", "0", "0.5625"], ""]])
    face = tmp_path / ".face"
    dims = subprocess.run(["magick", "identify", "-format", "%w %h %m", str(face)], capture_output=True, text=True).stdout
    assert dims == "512 512 PNG"
    assert face.stat().st_size <= 1 << 20 and oct(face.stat().st_mode & 0o777) == "0o644"
    assert not list(tmp_path.glob(".face.kuwai-*")), "no temporary file left behind"


@needs_bus
def test_fingerprints_are_listed_enrolled_and_removed_with_the_device_claimed(tmp_path):
    out, calls = drive(tmp_path, [
        [["finger", "list"], ""],
        [["finger", "enroll", "left-index-finger"], ""],
        [["finger", "delete", "right-index-finger"], ""],
        [["finger", "enroll", "pinky"], ""],
    ])
    listed, enrolled, deleted, bad = (o["lines"] for o in out)
    assert listed[-1]["enrolled"] == ["right-index-finger"] and listed[-1]["stages"] == 2
    events = [e["event"] for e in enrolled]
    assert events == ["start", "stage", "retry", "stage", "end"]
    assert enrolled[2]["why"] == "enroll-finger-not-centered"
    assert enrolled[-1]["result"] == "done" and "left-index-finger" in enrolled[-1]["enrolled"]
    assert deleted[-1] == {"ok": True, "enrolled": ["left-index-finger"]}
    assert bad[-1] == {"ok": False, "why": "invalid"}
    names = [c["call"] for c in calls]
    assert names.count("Claim") == names.count("Release") == 2
    assert all(c["claimed"] for c in calls if c["call"] in ("EnrollStart", "DeleteEnrolledFinger"))


@needs_bus
def test_no_reader_says_so(tmp_path):
    out, _ = drive(tmp_path, [[["finger", "list"], ""], [["finger", "enroll", "left-thumb"], ""]], reader=False)
    assert out[0]["lines"][-1]["reader"] is False and out[0]["lines"][-1]["service"] is True
    assert out[1]["lines"][-1] == {"ok": False, "why": "no-reader"}


KEYRING = r'''
import importlib.machinery, importlib.util, json, subprocess, sys
fakes, binpath, log, passwd, home = sys.argv[1:6]
svc = subprocess.Popen([sys.executable, fakes, log, "none", "old secret"], stdout=subprocess.PIPE, text=True)
assert svc.stdout.readline().strip() == "ready"
l = importlib.machinery.SourceFileLoader("ka", binpath); s = importlib.util.spec_from_loader("ka", l)
m = importlib.util.module_from_spec(s); l.exec_module(m)
m.HOME = home; m.ETC = home + "/etc"; m.PASSWD = passwd
r = [m.change_keyring("old secret", "new secret words"), m.change_keyring("wrong one", "x y z"),
     m.password(__import__("io").BytesIO(b"old secret\nnew secret words two\n"))]
svc.kill()
print(json.dumps(r))
'''


@needs_bus
def test_the_keyring_changes_with_the_old_password_or_says_it_kept_it(tmp_path):
    (tmp_path / "data/keyrings").mkdir(parents=True)
    (tmp_path / "data/keyrings/login.keyring").write_bytes(b"x")
    script, _ = fake_passwd(tmp_path, "old secret")
    log = tmp_path / "calls.jsonl"
    log.write_text("")
    env = {k: v for k, v in os.environ.items() if k != "DBUS_SESSION_BUS_ADDRESS"}
    env.update(HOME=str(tmp_path), XDG_DATA_HOME=str(tmp_path / "data"), USER="tester")
    r = subprocess.run(["dbus-run-session", "--", sys.executable, "-c", KEYRING, str(FAKES), str(BIN), str(log), str(script), str(tmp_path)],
                       env=env, capture_output=True, text=True, timeout=60)
    assert r.returncode == 0, r.stderr
    changed, kept, full = json.loads(r.stdout.strip().splitlines()[-1])
    assert changed == "changed" and kept == "kept"
    assert full == {"result": "ok", "keyring": "kept"}, "the fake keyring moved to the first new password, so the old one no longer opens it"
    calls = [json.loads(l) for l in log.read_text().splitlines()]
    assert [c["matched"] for c in calls if c["call"] == "ChangeWithMasterPassword"] == [True, False, False]
    assert "new secret" not in log.read_text() and "old secret" not in log.read_text()


def test_the_shell_never_puts_a_password_in_a_command():
    src = (ROOT / "shell/services/Account.qml").read_text()
    assert 'command: [root.bin, "password"]' in src
    assert "pw.payload = current" in src and 'payload = "";' in src
    page = (ROOT / "shell/modules/island/AccountPassword.qml").read_text()
    assert page.count("secret: true") == 3
    field = (ROOT / "shell/components/ui/Field.qml").read_text()
    assert "TextInput.NoEcho" in field and "Accessible.passwordEdit: field.secret" in field


def test_streaming_helpers_die_with_the_shell():
    src = (ROOT / "shell/services/Account.qml").read_text()
    assert '["setpriv", "--pdeathsig", "TERM", "--", bin, "finger", "enroll", which]' in src
    assert '["setpriv", "--pdeathsig", "KILL", "--", root.bin, "camera"]' in src
