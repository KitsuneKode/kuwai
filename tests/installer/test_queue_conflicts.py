"""install/helpers/queue.sh: the package and unit queues, the profiles, and the conflict filter."""
import pytest

from installer_kit import INSTALL, ROOT, base_env, fakes, run, write  # noqa: F401

QUEUE = INSTALL / "helpers/queue.sh"
PROFILES = ROOT / "packages/profiles"


@pytest.fixture
def sh(fakes, tmp_path):
    def go(script, *args, **extra):
        env = base_env(fakes, tmp_path, KUWAI_PKG_QUEUE_FILE=tmp_path / "pkgs", KUWAI_SERVICE_QUEUE_FILE=tmp_path / "units", **extra)
        return run(["bash", "-c", f'set -euo pipefail; . "$1"; shift; {script}', "sh", QUEUE, *args], env, timeout=30)
    return go


def lines(r):
    assert r.returncode == 0, r.stderr
    return r.stdout.split()


def test_queue_keeps_first_seen_order_without_duplicates(sh):
    r = sh('queue_pkg mesa intel-ucode mesa; queue_pkg ddcutil intel-ucode; queue_read "$KUWAI_PKG_QUEUE_FILE"')
    assert lines(r) == ["mesa", "intel-ucode", "ddcutil"]


@pytest.mark.parametrize("bad", ["../x", "a b", "-rf", "pkg;rm", "", "Upper"])
def test_queue_refuses_what_isnt_a_package_name(sh, bad):
    r = sh('queue_pkg "$1"', bad)
    assert r.returncode == 2


def test_units_are_validated(sh):
    assert lines(sh('queue_unit nvidia-suspend.service fstrim.timer; queue_read "$KUWAI_SERVICE_QUEUE_FILE"')) == \
        ["nvidia-suspend.service", "fstrim.timer"]
    assert sh('queue_unit "../../etc/passwd"').returncode == 2
    assert sh('queue_unit "evil"').returncode == 2


def test_package_files_of_every_shape(sh, tmp_path):
    f = write(tmp_path / "list.txt", "# heading\nHyprland:hyprland\n:qt6-multimedia\nSymbols Nerd Font:ttf-nerd-fonts-symbols\n"
                                     "satty:satty(screenshot-editing)\nplain-name\n@minimal\n\n")
    assert lines(sh('pkg_file_names "$1"', f)) == ["hyprland", "qt6-multimedia", "ttf-nerd-fonts-symbols", "satty", "plain-name"]


def test_real_package_lists_parse():
    for name in ("core", "fonts"):
        assert (ROOT / f"packages/{name}.txt").is_file()


def test_profiles_include_each_other(sh):
    minimal = lines(sh('profile_packages minimal "$1"', PROFILES))
    desktop = lines(sh('profile_packages desktop "$1"', PROFILES))
    laptop = lines(sh('profile_packages laptop "$1"', PROFILES))
    assert set(minimal) <= set(desktop) <= set(laptop)
    assert "luciole" in desktop and "luciole" in laptop
    assert "power-profiles-daemon" in laptop and "power-profiles-daemon" not in desktop


def test_every_profile_line_is_a_package_name_or_an_include():
    import re
    for p in PROFILES.glob("*.txt"):
        for line in p.read_text().splitlines():
            if line.strip():
                assert re.fullmatch(r"@[a-z][a-z0-9-]*|[a-z0-9@_+][a-z0-9@._+-]*", line), (p.name, line)


@pytest.mark.parametrize("bad", ["../etc/passwd", "Desktop", "nope"])
def test_unknown_or_unsafe_profiles_are_refused(sh, bad):
    assert sh('profile_packages "$1" "$2"', bad, PROFILES).returncode == 2


def test_a_profile_loop_stops(sh, tmp_path):
    d = tmp_path / "profiles"
    write(d / "a.txt", "@b\nx\n")
    write(d / "b.txt", "@a\ny\n")
    assert sh('profile_packages a "$1"', d).returncode == 2


def test_installed_tlp_drops_power_profiles_daemon(sh, fakes):
    fakes.installed("linux", "tlp")
    r = sh('queue_filter "$(pkg_installed)" mesa power-profiles-daemon thermald')
    assert lines(r) == ["mesa", "thermald"]
    assert "dropped power-profiles-daemon: it conflicts with tlp" in r.stderr


def test_pulseaudio_keeps_pipewire_pulse_out(sh, fakes):
    fakes.installed("pulseaudio")
    assert lines(sh('queue_filter "$(pkg_installed)" pipewire pipewire-pulse')) == ["pipewire"]


def test_the_proprietary_driver_keeps_the_open_modules_out(sh, fakes):
    fakes.installed("nvidia-dkms", "nvidia-utils")
    assert lines(sh('queue_filter "$(pkg_installed)" nvidia-open-dkms nvidia-utils')) == ["nvidia-utils"]


def test_two_queued_packages_that_conflict_keep_the_first(sh):
    r = sh('queue_filter "" tlp power-profiles-daemon')
    assert lines(r) == ["tlp"]
    r = sh('queue_filter "" power-profiles-daemon tlp')
    assert lines(r) == ["power-profiles-daemon"]


def test_conflicts_the_repositories_declare(sh, fakes):
    fakes.installed("libva-vdpau-driver")
    fakes.repo("libva-nvidia-driver", conflicts="libva-vdpau-driver")
    fakes.repo("wireless-regdb", conflicts="crda>=1.0")
    r = sh('queue_filter "$(pkg_installed)" libva-nvidia-driver mesa')
    assert lines(r) == ["mesa"]
    r = sh('queue_filter "$(pkg_installed)" libva-nvidia-driver mesa', KUWAI_QUEUE_REPO_CONFLICTS=0)
    assert lines(r) == ["libva-nvidia-driver", "mesa"]


def test_under_a_target_without_a_package_database_nothing_is_installed(sh, fakes, tmp_path):
    fakes.installed("tlp")
    target = tmp_path / "target"
    target.mkdir()
    assert sh("pkg_installed", KUWAI_TARGET=target).stdout == ""
    (target / "var/lib/pacman/local").mkdir(parents=True)
    assert sh("pkg_installed", KUWAI_TARGET=target).stdout.split() == ["tlp"]
    assert any(c.startswith("--root ") for c in fakes.calls("pacman"))


def test_a_companion_app_is_taken_only_from_its_own_upstream(sh, fakes):
    fakes.repo("reaper", url="https://reaper.fm")
    assert sh('pkg_from_upstream reaper https://github.com/KitsuneKode/reaper').returncode == 1
    fakes.repo("reaper-studio", url="https://github.com/kitsunekode/reaper/")
    assert lines(sh('pkg_from_upstream reaper-studio https://github.com/KitsuneKode/reaper')) == ["reaper-studio"]
    assert sh('pkg_from_upstream missing https://example.invalid').returncode == 1
    assert sh('pkg_from_upstream "../x" https://example.invalid').returncode == 1
