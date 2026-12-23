import os
import sys
from pathlib import Path
from types import SimpleNamespace

import pytest

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "lib"))
import kuwai_in_use
import kuwai_leftovers
import kuwai_space as space


def test_quota_can_fill_while_df_has_room(monkeypatch):
    fs = SimpleNamespace(f_blocks=1000, f_bfree=200, f_bavail=200, f_frsize=1024, f_files=1000, f_favail=900)
    monkeypatch.setattr(os, "statvfs", lambda _: fs)
    monkeypatch.setattr(space, "quota", lambda _: (800 * 1024, 800 * 1024, 0, 0))
    assert space.usage(space.TMP)["kind"] == "personal space"
    assert space.usage(space.TMP)["free"] == 0
    monkeypatch.setattr(space, "quota", lambda _: (800 * 1024 + 512, 800 * 1024, 0, 0))
    assert space.usage(space.TMP)["free"] == 0
    monkeypatch.setattr(space, "quota", lambda _: (0, 0, 100, 92))
    assert space.usage(space.TMP)["kind"] == "personal files"
    monkeypatch.setattr(space, "quota", lambda _: None)
    assert space.usage(space.TMP)["pct"] == 80
    fs.f_bavail = 50
    assert space.usage(space.ROOT)["pct"] == 95


def test_doctor_gives_a_review_action_and_does_not_scan_when_healthy(monkeypatch):
    row = dict(kind="personal space", pct=90, free=1024)
    monkeypatch.setattr(space, "temporary", lambda: row)
    monkeypatch.setattr(space, "usage", lambda _: dict(kind="space", pct=55, free=10 ** 10))
    seen = []
    monkeypatch.setattr(space, "sources", lambda p, d: seen.append(p) or "other temporary folders 8.0 GiB")
    temp, disk = space.checks()
    assert temp[1] == "warn" and "8.0 GiB" in temp[2] and "--clean" in temp[3]
    assert disk[1] == "ok" and seen == [space.TMP]


@pytest.fixture
def abandoned(tmp_path, monkeypatch):
    monkeypatch.setattr(space, "TMP", tmp_path)
    monkeypatch.setattr(os, "geteuid", lambda: 1000)
    monkeypatch.setattr(kuwai_in_use, "busy_paths", lambda paths: set())
    folder = tmp_path / "kuwai-ui-abcd1234"
    folder.mkdir(mode=0o700)
    (folder / kuwai_leftovers.OWNER).write_text(f"99999999 1 {kuwai_leftovers.pid_space()}\n")
    os.utime(folder, (1, 1))
    return folder


def test_never_offer_unknown_active_recent_or_linked_runs(abandoned):
    assert space.candidate(abandoned)
    link = abandoned.parent / "kuwai-ui-efgh1234"
    link.symlink_to(abandoned)
    assert not space.candidate(link)
    os.utime(abandoned, None)
    assert not space.candidate(abandoned)
    kuwai_leftovers.claim(abandoned)
    os.utime(abandoned, (1, 1))
    assert not space.candidate(abandoned)
    marker = abandoned / kuwai_leftovers.OWNER
    marker.write_text("99999999 1 different-namespace")
    assert not space.candidate(abandoned)
    marker.unlink()
    assert not space.candidate(abandoned)


def test_review_requires_yes_and_rechecks_after_confirmation(abandoned, monkeypatch, capsys):
    monkeypatch.setattr("builtins.input", lambda _: "no")
    assert space.review() == 0 and abandoned.exists()
    assert abandoned.name in capsys.readouterr().out

    def change(_):
        (abandoned / "new").touch()
        return "yes"

    monkeypatch.setattr("builtins.input", change)
    assert space.review() == 0 and abandoned.exists()
    os.utime(abandoned, (1, 1))
    monkeypatch.setattr("builtins.input", lambda _: "yes")
    monkeypatch.setattr(kuwai_in_use, "busy_paths", lambda _: {str(abandoned)})
    assert space.review() == 0 and abandoned.exists()
    monkeypatch.setattr(kuwai_in_use, "busy_paths", lambda _: set())
    assert space.review() == 0 and not abandoned.exists()
