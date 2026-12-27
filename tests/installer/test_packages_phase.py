"""install/phases/20-packages.sh: one transaction that can't be lost to a single name Arch doesn't have."""
import shutil
import subprocess

import pytest

from installer_kit import INSTALL, ROOT, base_env, fakes, run  # noqa: F401

PACMAN = r"""#!/bin/sh
printf '%s\n' "$*" >> "$FAKE_LOG/pacman"
case "$1" in
    -Qq) cat "$FAKE_LOG/installed" ;;
    -Ssq) cat "$FAKE_LOG/offered" ;;
    -Sy) exit "${FAKE_SY:-0}" ;;
    -Syu) [ ! -f "$FAKE_LOG/receipt" ] || cp "$FAKE_LOG/receipt" "$FAKE_LOG/at-transaction"; exit "${FAKE_SYU:-0}" ;;
esac
"""


def names(*files):
    script = '. "$1"; shift; for f in "$@"; do pkg_file_names "$f"; done'
    out = subprocess.run(["bash", "-c", script, "sh", INSTALL / "helpers/queue.sh", *files], capture_output=True, text=True, check=True)
    return out.stdout.split()


@pytest.fixture
def phase(tmp_path, fakes):  # noqa: F811
    fakes.tool("pacman", PACMAN)
    keep = tmp_path / "keep"
    (keep / "original").mkdir(parents=True)
    (keep / "original/receipt").write_text("")
    (fakes.log / "receipt").symlink_to(keep / "original/receipt")
    fakes.installed("base")
    everything = names(*(ROOT / "packages").glob("*.txt"), *(ROOT / "packages/profiles").glob("*.txt")) + ["greetd", "rsync", "plymouth"]

    def go(missing=(), **env):
        (fakes.log / "offered").write_text("".join(f"{p}\n" for p in everything if p not in missing))
        r = run([INSTALL / "phases/20-packages.sh"],
                base_env(fakes, tmp_path, KUWAI_KEEP=keep, KUWAI_YES="1", KUWAI_PROFILE="desktop", KUWAI_QUEUE_REPO_CONFLICTS="0",
                         KUWAI_SUMMARY_FILE=tmp_path / "summary", **env))
        return r, next((c.split() for c in fakes.calls("pacman") if c.startswith("-Syu")), None)
    go.keep, go.summary = keep, tmp_path / "summary"
    return go


def test_an_optional_package_the_repositories_dont_have_is_left_out_and_named(phase):
    r, transaction = phase(missing=["satty"])
    assert r.returncode == 0, r.stdout + r.stderr
    assert "satty" not in transaction and "hyprland" in transaction
    assert "satty isn't in your repositories" in r.stdout
    assert "skipped\tpackage satty: not in your repositories" in phase.summary.read_text()


def test_a_package_kuwai_needs_that_isnt_there_stops_before_the_transaction(phase):
    r, transaction = phase(missing=["hyprland"])
    assert r.returncode == 1 and transaction is None
    assert "don't have hyprland, which kuwai needs; nothing was installed" in r.stderr


def test_one_that_is_installed_from_elsewhere_is_not_asked_for(phase, fakes):  # noqa: F811
    fakes.installed("base", "satty")
    r, transaction = phase(missing=["satty"])
    assert r.returncode == 0 and "satty" not in transaction
    assert "satty isn't" not in r.stdout


def test_without_the_network_it_says_so_and_starts_no_transaction(phase):
    r, transaction = phase(FAKE_SY="1")
    assert r.returncode == 1 and transaction is None
    assert "Check the network, then: kuwai-installer --resume" in r.stderr


def test_what_it_adds_is_written_down_before_it_is_added(phase, fakes):  # noqa: F811
    r, _ = phase()
    assert r.returncode == 0
    assert "pkg\thyprland" in (fakes.log / "at-transaction").read_text()


def test_the_default_lists_name_only_packages_arch_has():
    listed = subprocess.run(["pacman", "-Sl", "core", "extra"], capture_output=True, text=True) if shutil.which("pacman") else None
    if not listed or listed.returncode or not listed.stdout:
        pytest.skip("no package lists of Arch's here")
    offered = {line.split()[1] for line in listed.stdout.splitlines()}
    lists = [ROOT / "packages/core.txt", ROOT / "packages/fonts.txt", *(ROOT / "packages/profiles").glob("*.txt")]
    assert not set(names(*lists)) - offered


def test_sync_package_payload_before_retiring_the_recovery_record(phase):
    record = phase.keep / "original/receipt"
    record.write_text("pacman\tstarted\tinterrupted\n")
    before = phase.keep / "queue/before"
    before.parent.mkdir()
    before.touch()
    script = r'''
set -eu
. "$1"
sync() {
    if [ "$1" = -f ]; then
        [ "$*" = "-f -- /usr /etc /var/lib/pacman" ] || exit 99
        [ "$(receipt_field pacman started 3)" = interrupted ] && [ -f "$KUWAI_KEEP/queue/before" ] || exit 98
        return "$FAIL"
    fi
}
finish_packages
'''
    for fail in ("1", "0"):
        result = subprocess.run(["bash", "-c", script, "sh", INSTALL / "helpers/receipt.sh"],
                                env={"PATH": "/usr/bin:/bin", "FAIL": fail, "KUWAI_KEEP": str(phase.keep)},
                                capture_output=True, text=True)
        assert result.returncode == int(fail), result.stderr
        assert before.exists() == (fail == "1")
        assert ("interrupted" in record.read_text()) == (fail == "1")
