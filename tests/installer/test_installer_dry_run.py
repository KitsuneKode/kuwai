"""bin/kuwai-installer end to end, as a dry run: every phase speaks, nothing is written, nothing runs as root.
And the first-login unit it arms, with its helpers faked."""
import configparser
import os

import pytest

from installer_kit import BIN, INSTALL, ROOT, base_env, fakes, machine, run  # noqa: F401

INSTALLER = BIN / "kuwai-installer"


@pytest.fixture
def home(tmp_path):
    h = tmp_path / "home"
    h.mkdir()
    return h


@pytest.fixture
def laptop(machine):
    machine.cpu("GenuineIntel").gpu("0000:00:02.0", "8086", "a7a0").gpu("0000:01:00.0", "10de", "2860")
    machine.battery().wifi().timezone("Asia/Kolkata", "IN", alias="Asia/Calcutta").kernel("6.12", "linux-zen")
    return machine


def installer(fakes, home, machine, *args):
    env = base_env(fakes, home, **machine.env())
    return run([INSTALLER, *args], env, timeout=300)


def written(home):
    return sorted(str(p.relative_to(home)) for p in home.rglob("*"))


def test_dry_run_walks_every_phase_and_changes_nothing(fakes, home, laptop):
    r = installer(fakes, home, laptop, "--dry-run", "--yes", "--suite", "luciole,voxtype")
    out = r.stdout + r.stderr
    assert r.returncode == 0, out
    for header in ("Before anything changes", "Root's checked copy of kuwai", "Hardware", "Packages (one transaction)",
                   "System settings (system/tune)", "Boot splash", "Login screen", "Boot image (once, for everything above)",
                   "kuwai for you (install.sh)", "Companion apps", "Your choices", "First login", "Checks", "Summary", "Finished"):
        assert header in out, header
    assert "would: " + str(BIN / "kuwai-setup") + " --system" in out
    assert "profile laptop" in out
    assert "would: pacman -Syu --needed --noconfirm" in out
    assert "nvidia-open-dkms" in out and "linux-zen-headers" in out
    assert "would: write /etc/modprobe.d/kuwai-regdom.conf" in out
    assert "would: mkinitcpio -P" in out or "would: limine-update" in out
    assert "voxtype.service.d/kuwai-osd.conf" in out
    assert "Dry run: nothing was changed" in out
    assert written(home) == []
    assert fakes.calls("sudo") == []
    assert all("is-enabled" in c or c.startswith("--user show-environment") for c in fakes.calls("systemctl")), fakes.calls("systemctl")
    assert not any(c.startswith("-S") and "-Si" not in c for c in fakes.calls("pacman"))


def test_flags_choose_without_questions(fakes, home, laptop):
    r = installer(fakes, home, laptop, "--dry-run", "--yes", "--profile", "minimal", "--suite", "none",
                  "--no-greeter", "--no-plymouth", "--no-tune", "--clipboard")
    out = r.stdout + r.stderr
    assert r.returncode == 0, out
    assert "profile minimal; apps: none; login screen off, boot splash off, system settings off" in out
    assert "skipped (--no-greeter)" in out and "skipped (--no-plymouth)" in out
    assert "system settings: skipped (--no-tune)" in out
    assert "--clipboard" in out
    transaction = next(l for l in out.splitlines() if "pacman -Syu" in l).split()
    assert "greetd" not in transaction and "plymouth" not in transaction and "luciole" not in transaction


def test_without_a_terminal_the_defaults_are_used(fakes, home, laptop):
    r = installer(fakes, home, laptop, "--dry-run")
    assert r.returncode == 0, r.stdout + r.stderr
    assert "profile laptop; apps: luciole" in r.stdout
    assert fakes.calls("gum") == []


@pytest.mark.parametrize("args", [["--profile", "gaming"], ["--suite", "luciole;rm"], ["--suite", "nope"],
                                  ["--root", "/nonexistent/kuwai"], ["--sideways"]])
def test_bad_arguments_stop_before_any_phase(fakes, home, machine, args):
    r = installer(fakes, home, machine, "--dry-run", "--yes", *args)
    assert r.returncode == 2
    assert "Before anything changes" not in r.stdout
    assert written(home) == []


def test_undo_as_a_dry_run(fakes, home, machine):
    r = installer(fakes, home, machine, "--undo", "--dry-run", "--yes")
    assert r.returncode == 0, r.stdout + r.stderr
    assert "Undo: root's part" in r.stdout and "Undo: yours" in r.stdout
    assert fakes.calls("sudo") == []
    assert not (home / ".local/state/kuwai/done").exists()


def test_the_installer_refuses_root(fakes, home, machine):
    if os.geteuid() == 0:
        r = installer(fakes, home, machine, "--dry-run")
        assert r.returncode == 1 and "run it as yourself" in r.stderr
    else:
        assert "run it as yourself" in INSTALLER.read_text()


def test_install_sh_is_still_the_user_half():
    text = (ROOT / "install.sh").read_text()
    for flag in ("--dry-run", "--deps", "--uninstall", "--from-release", "--print-missing", "--clipboard", "--feeds"):
        assert flag in text
    assert "install.sh" in (INSTALL / "phases/30-suite.sh").read_text()


def test_every_suite_app_has_a_script_and_a_manifest_entry():
    import json
    manifest = json.loads((INSTALL / "suite/manifest.json").read_text())
    assert set(manifest) == {"luciole", "voxtype", "reaper", "shiori", "kirx", "shuush"}
    for name, entry in manifest.items():
        assert os.access(INSTALL / f"suite/{name}.sh", os.X_OK)
        assert entry["upstream"].startswith("https://")
    assert manifest["reaper"]["package"] != "reaper"
    assert manifest["shiori"]["package"] == "shiori-finder"
    for name in ("shiori", "kirx", "shuush"):
        assert manifest[name]["upstream"] == f"https://github.com/KitsuneKode/{name}"


def test_installer_rejects_the_shiori_bookmark_manager(fakes, home):
    env = base_env(fakes, home, KUWAI_DRY="1")
    fakes.repo("shiori-finder", "https://github.com/KitsuneKode/shiori")
    command = [INSTALL / "suite/shiori.sh", "packages"]
    fakes.tool("shiori", '#!/bin/sh\necho "go-shiori 1.0"')
    assert run(command, env).stdout.strip() == "shiori-finder"
    if os.geteuid() != 0:
        fakes.tool("shiori", '#!/bin/sh\necho "shiori-finder 1.0"')
        assert run(command, env).stdout == ""


def test_first_run_unit_runs_once_per_user():
    unit = configparser.ConfigParser(interpolation=None, strict=False)
    unit.optionxform = str
    unit.read(ROOT / "systemd/kuwai-first-run.service")
    assert unit["Unit"]["ConditionPathExists"] == "!%S/kuwai/done/first-run-user"
    assert unit["Service"]["Type"] == "oneshot"
    assert unit["Service"]["ExecStart"] == "%h/.local/share/kuwai/install/user/first-run/all.sh"
    assert unit["Install"]["WantedBy"] == "graphical-session.target"
    assert os.access(INSTALL / "user/first-run/all.sh", os.X_OK)


def test_first_run_marks_itself_done_and_retries_a_failed_step(fakes, home, tmp_path):
    state = tmp_path / "state"
    (state / "kuwai").mkdir(parents=True)
    (state / "kuwai/first-run-units").write_text("voxtype.service\n../../evil.service\n")
    fakes.tool("systemctl", '#!/bin/sh\nprintf "%s\\n" "$*" >> "$FAKE_LOG/systemctl"\nexit 0\n')
    fakes.tool("gsettings", '#!/bin/sh\nprintf "%s\\n" "$*" >> "$FAKE_LOG/gsettings"\n'
                            '[ "$1" = get ] && echo "\'default\'"\nexit 0\n')
    fakes.tool("notify-send", '#!/bin/sh\nexit 1\n')
    env = base_env(fakes, home, XDG_STATE_HOME=state)
    first = run([INSTALL / "user/first-run/all.sh"], env)
    assert first.returncode == 1
    assert not (state / "kuwai/done/first-run-user").exists()
    assert (state / "kuwai/done/first-run-enable-user-units").exists()
    assert "--user enable --now voxtype.service" in fakes.calls("systemctl")
    assert not any("evil" in c for c in fakes.calls("systemctl"))
    assert "set org.gnome.desktop.interface color-scheme prefer-dark" in fakes.calls("gsettings")

    fakes.tool("notify-send", '#!/bin/sh\nprintf "%s\\n" "$*" >> "$FAKE_LOG/notify-send"\nexit 0\n')
    calls_before = len(fakes.calls("systemctl"))
    second = run([INSTALL / "user/first-run/all.sh"], env)
    assert second.returncode == 0, second.stderr
    assert (state / "kuwai/done/first-run-user").exists()
    assert len(fakes.calls("systemctl")) == calls_before
    assert len(fakes.calls("notify-send")) == 1


@pytest.mark.parametrize("root_part", [0, 1])
def test_undo_that_failed_says_so_and_can_run_again(fakes, home, machine, tmp_path, root_part):
    import shutil
    repo = tmp_path / "kuwai"
    for part in ("bin", "install", "lib"):
        shutil.copytree(ROOT / part, repo / part, symlinks=True)
    for path, code in ((repo / "install/apply-system.sh", root_part), (repo / "install.sh", 0)):
        path.write_text(f"#!/bin/sh\nexit {code}\n")
        path.chmod(0o755)
    env = base_env(fakes, home, **machine.env())
    (home / "target").mkdir()
    marked = run([repo / "bin/kuwai-done", "mark", "installer-packages"], env)
    assert marked.returncode == 0, marked.stderr
    r = run([repo / "bin/kuwai-installer", "--undo", "--yes", "--trust-clone", "--root", home / "target"], env, timeout=60)
    out = r.stdout + r.stderr
    assert r.returncode == root_part, out
    assert ("undone; the log stays" in out) == (not root_part)
    assert ("not everything was undone" in out) == bool(root_part)
    assert run([repo / "bin/kuwai-done", "check", "installer-packages"], env).returncode == (0 if root_part else 1)


def test_verification_fails_without_a_session_entry_or_receipt(fakes, home, laptop):
    env = base_env(fakes, home, KUWAI_DRY="0", KUWAI_TARGET=str(laptop.base))
    r = run([INSTALL / "phases/60-verify.sh"], env)
    assert r.returncode != 0
    assert "no receipt" in r.stdout + r.stderr
    assert "Undo, all of it" not in r.stdout


def test_undo_preview_explains_what_stays(fakes, home, machine):
    r = installer(fakes, home, machine, "--undo", "--dry-run", "--yes")
    assert "packages" in r.stdout and "settings" in r.stdout and "notes" in r.stdout
    assert all(word in r.stdout for word in ("accounts", "services", "caches", "boot image"))
    assert "undone;" not in r.stdout


def test_failed_verification_never_reaches_finish(fakes, home, laptop, tmp_path):
    import shutil
    repo = tmp_path / "copy"
    for part in ("bin", "install", "lib", "packages"):
        shutil.copytree(ROOT / part, repo / part, symlinks=True)
    for name in ("install/apply-system.sh", "install/phases/30-suite.sh", "install/phases/50-config.sh"):
        (repo / name).write_text("#!/bin/sh\nexit 0\n")
    (repo / "install/phases/60-verify.sh").write_text("#!/bin/sh\nexit 1\n")
    (repo / "install/phases/70-finish.sh").write_text('#!/bin/sh\ntouch "$HOME/finished"\n')
    r = run([repo / "bin/kuwai-installer", "--dry-run", "--yes"], base_env(fakes, home, **laptop.env()))
    assert r.returncode and "checks failed" in r.stderr and "--resume" in r.stderr, r.stderr
    assert not (home / "finished").exists()
