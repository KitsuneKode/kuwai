"""Secrets stay where they are kept (the keyring, 0600 files under 0700 folders) and
reach nothing else: not git, not a process list, not the user manager's environment,
not a backup diff.

2026-12-05 audit: a one-time code copied from a notification sat in wl-copy's argv
(readable in /proc by any local user) for as long as it was the clipboard; edited
clipboard text went the same way; every variable in Hyprland's environment, keys
included, was pushed to systemd and D-Bus; `kuwai backup diff` printed old lines whole.
"""
import os
import re
import shutil
import subprocess
import sys
import tarfile
from pathlib import Path

import pytest

REPO = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(REPO / "bin"))
from kuwai_redact import SECRET_TOKEN  # noqa: E402

LINKS = re.compile(r"calendar/ical/[^/\s]+/private-[0-9a-f]{8,}"
                   r"|(hooks\.slack\.com/services/|discord(app)?\.com/api/webhooks/)[A-Za-z0-9/_-]{10,}"
                   r"|https?://[^/\s:@\"'<>]+:[^/\s@\"'<>]{6,}@")
FIXTURES = {"tests/ui/scenes.json", "tests/agent/test_secrets_out.py", "tests/test_kuwai_secrets.py"}
FAKE_GCAL = "https://calendar.google.com/calendar/ical/someone%40example.com/private-" + "0123456789abcdef0123" + "/basic.ics"
FAKE_KEY = "sk-proj-" + "Q7v" * 12


def stub(path, body):
    path.write_text("#!/bin/sh\n" + body + "\n")
    path.chmod(0o755)


def tracked():
    r = subprocess.run(["git", "-C", str(REPO), "ls-files", "-z"], capture_output=True, timeout=30)
    if r.returncode != 0:
        pytest.skip("not a git checkout")
    return [f for f in r.stdout.decode().split("\0") if f]


def test_no_tracked_file_holds_a_secret():
    found = []
    for name in tracked():
        if name in FIXTURES:
            continue
        path = REPO / name
        if path.is_symlink() or not path.is_file():
            continue
        try:
            text = path.read_text(encoding="utf-8")
        except (UnicodeDecodeError, OSError):
            continue
        for i, line in enumerate(text.split("\n"), 1):
            if SECRET_TOKEN.search(line) or LINKS.search(line):
                found.append(f"{name}:{i}")
    assert not found, "secret-shaped text in tracked files (move it to the keyring): " + ", ".join(found)


def test_fixture_secrets_are_allowed_only_where_gitleaks_allows_them():
    rules = (REPO / ".gitleaks.toml").read_text()
    for name in FIXTURES:
        assert "'''^" + name.replace(".", "\\.") + "$'''" in rules, name


def test_local_secret_files_are_ignored_by_the_repo_itself(tmp_path):
    repo = tmp_path / "r"
    repo.mkdir()
    shutil.copy(REPO / ".gitignore", repo / ".gitignore")
    env = {"PATH": "/usr/bin:/bin", "HOME": str(tmp_path), "GIT_CONFIG_NOSYSTEM": "1", "GIT_CONFIG_GLOBAL": "/dev/null"}
    subprocess.run(["git", "init", "-q", str(repo)], env=env, check=True, timeout=10)
    secret = [".claude/settings.local.json", ".devin/mcp_config.local.json", ".env", ".env.production", "secrets.env",
              "key.pem", "home/kuwai/calendars.txt", "t3-token", "t3-token.bak-20261124", ".netrc", "vault.kdbx"]
    kept = [".env.example", "shell/services/Calendar.qml", "bin/kuwai_t3token.mjs"]
    r = subprocess.run(["git", "-C", str(repo), "check-ignore", "--no-index", *secret, *kept],
                       env=env, capture_output=True, text=True, timeout=10)
    ignored = set(r.stdout.split())
    assert set(secret) <= ignored, set(secret) - ignored
    assert not ignored & set(kept)


def test_a_one_time_code_is_copied_through_stdin():
    notifs = (REPO / "shell/services/Notifs.qml").read_text()
    body = notifs[notifs.index("function copyCode("):notifs.index("function readInIsland(")]
    assert 'Clipboard.run(["copy-temporary"], c)' in body
    assert 'Clipboard.run(["copy-temporary"], t)' in notifs
    assert "wl-copy" not in body


def test_no_shell_code_puts_text_to_copy_on_a_command_line():
    bad = []
    for path in (REPO / "shell").rglob("*.qml"):
        for i, line in enumerate(path.read_text().split("\n"), 1):
            if re.search(r'"(copy|paste)-text",(?!\s*"-")', line):
                bad.append(f"{path.relative_to(REPO)}:{i}")
    assert not bad, bad
    clip = (REPO / "shell/services/Clipboard.qml").read_text()
    runner = clip[clip.index("function run(args, input)"):]
    assert "stdinEnabled: piped" in runner and "write(input); input = \"\"; stdinEnabled = false;" in runner
    assert 'run(["copy-text", "-"], t)' in clip and 'pasteTo(["paste-text", "-"], t)' in clip
    assert "pendingPaste = { args: args, input: input }" in clip and "root.pasteTo(p.args, p.input)" in clip


def clip_env(tmp_path, wlcopy_body):
    fake = tmp_path / "bin"
    fake.mkdir()
    stub(fake / "wl-copy", wlcopy_body)
    stub(fake / "hyprctl", """[ "$1" = activewindow ] && printf '%s' '{"address": "0xaaa", "class": "firefox"}'\nexit 0""")
    stub(fake / "wtype", "exit 0")
    return {"PATH": f"{fake}:/usr/bin:/bin", "HOME": str(tmp_path / "home")}


def test_expiring_code_releases_its_own_selection_only(tmp_path):
    log = tmp_path / "args"
    env = clip_env(tmp_path, f'echo "$*" >> "{log}"; cat > "{tmp_path}/in"; exec sleep 5')
    stub(tmp_path / "bin/timeout", f'echo "$1 $2" > "{log}"; shift 2; exec /usr/bin/timeout --foreground 0.3s "$@"')
    r = subprocess.run([REPO / "bin/kuwai-clip", "copy-temporary"], input="123456", env=env,
                       capture_output=True, text=True, timeout=5)
    assert r.returncode == 124
    assert log.read_text().splitlines() == ["--foreground 60s", "--foreground --sensitive --type text/plain;charset=utf-8"]
    assert (tmp_path / "in").read_text() == "123456"


@pytest.mark.parametrize("cmd", [["copy-text", "-"], ["paste-text", "-", "firefox", "0xaaa"]])
def test_kuwai_clip_reads_the_text_from_stdin(tmp_path, cmd):
    seen_args, seen_in = tmp_path / "args", tmp_path / "in"
    env = clip_env(tmp_path, f'printf "%s\\n" "$@" >{seen_args}; cat >{seen_in}')
    r = subprocess.run([REPO / "bin/kuwai-clip", *cmd], input=FAKE_KEY, env=env, capture_output=True, text=True, timeout=20)
    assert r.returncode == 0, r.stderr
    assert seen_in.read_text() == FAKE_KEY
    assert FAKE_KEY not in seen_args.read_text()


def test_kuwai_clip_still_copies_text_given_as_an_argument(tmp_path):
    seen_in = tmp_path / "in"
    env = clip_env(tmp_path, f"cat >{seen_in}")
    r = subprocess.run([REPO / "bin/kuwai-clip", "copy-text", "plain words"], env=env, capture_output=True, text=True, timeout=20)
    assert r.returncode == 0, r.stderr
    assert seen_in.read_text() == "plain words"


def test_the_session_never_pushes_secrets_to_systemd(tmp_path):
    fake = tmp_path / "fakebin"
    fake.mkdir()
    out = tmp_path / "args"
    stub(fake / "dbus-update-activation-environment", f'printf "%s\\n" "$@" >{out}')
    stub(fake / "systemctl", "exit 0")
    secrets = ["OPENAI_API_KEY", "ANTHROPIC_API_KEY", "GITHUB_TOKEN", "HF_TOKEN", "KUWAI_T3_TOKEN",
               "AWS_SECRET_ACCESS_KEY", "SOME_PASSWORD", "deploy_key", "GOOGLE_APPLICATION_CREDENTIALS"]
    kept = ["WAYLAND_DISPLAY", "SSH_AUTH_SOCK", "PASSWORD_STORE_DIR", "GNOME_KEYRING_CONTROL", "XAUTHORITY"]
    env = {"PATH": f"{fake}:/usr/bin:/bin", "HOME": str(tmp_path), **{n: "x" for n in secrets + kept}}
    subprocess.run([REPO / "bin/kuwai-session-env", "7"], env=env, check=True, timeout=10)
    pushed = set(out.read_text().split())
    assert set(kept) <= pushed
    assert not pushed & set(secrets), pushed & set(secrets)


def test_backup_diff_hides_links_and_keys_and_the_folder_is_private(tmp_path):
    home = tmp_path / "home"
    cfg = home / ".config/kuwai"
    cfg.mkdir(parents=True)
    cal = cfg / "calendars.txt"
    cal.write_text(f"{FAKE_GCAL}\n")
    backups = home / ".local/state/kuwai/backups"
    backups.mkdir(parents=True)
    backups.chmod(0o755)
    env = {"PATH": "/usr/bin:/bin", "HOME": str(home), "XDG_CONFIG_HOME": str(home / ".config"),
           "XDG_DATA_HOME": str(home / ".local/share"), "XDG_STATE_HOME": str(home / ".local/state")}
    snap = subprocess.run([REPO / "bin/kuwai-backup", "now"], env=env, capture_output=True, text=True, timeout=20)
    assert snap.returncode == 0, snap.stderr
    archive = Path(snap.stdout.strip())
    assert backups.stat().st_mode & 0o777 == 0o700
    assert archive.stat().st_mode & 0o777 == 0o600
    with tarfile.open(archive) as t:
        assert t.extractfile(".config/kuwai/calendars.txt").read().decode().strip() == FAKE_GCAL
    cal.write_text(f"keyring:google\nTOKEN={FAKE_KEY}\n")
    d = subprocess.run([REPO / "bin/kuwai-backup", "diff"], env=env, capture_output=True, text=True, timeout=20)
    assert d.returncode == 0, d.stderr
    assert "keyring:google" in d.stdout
    assert "https://calendar.google.com/…" in d.stdout
    assert "private-0123456789abcdef" not in d.stdout and FAKE_KEY not in d.stdout
    assert os.stat(home / ".local/state/kuwai/backups").st_mode & 0o777 == 0o700
